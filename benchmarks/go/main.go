// =========================================================================
// Go Benchmark App (5 Focused Routes)
// Mirrors benchmarks/rhp/app.rhp and benchmarks/php/public/index.php
// =========================================================================
package main

import (
	"container/list"
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"log"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"sync"
	"sync/atomic"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
)

type worldRow struct {
	ID           int `json:"id"`
	RandomNumber int `json:"randomnumber"`
}

type appConfig struct {
	Version string `json:"version"`
	Region  string `json:"region"`
}

type jsonResponse struct {
	Status  string `json:"status"`
	Message string `json:"message"`
}

type computeResponse struct {
	Status    string `json:"status"`
	Processed int    `json:"processed"`
	Matched   int    `json:"matched"`
	Checksum  int    `json:"checksum"`
	Top       []int  `json:"top"`
}

type dbResponse struct {
	Status  string     `json:"status"`
	Queries int        `json:"queries"`
	Rows    []worldRow `json:"rows"`
}

type ioResponse struct {
	Status     string `json:"status"`
	CacheHits  int64  `json:"cache_hits"`
	SessionVal string `json:"session_val"`
	FileBytes  int    `json:"file_bytes"`
}

type appResponse struct {
	Status  string     `json:"status"`
	User    string     `json:"user"`
	Config  appConfig  `json:"config"`
	Queries int        `json:"queries"`
	Rows    []worldRow `json:"rows"`
}

type errorResponse struct {
	Status  string `json:"status"`
	Message string `json:"message"`
	Path    string `json:"path,omitempty"`
}

var (
	poolOnce sync.Once
	dbPool   *pgxpool.Pool
	poolErr  error

	ioCounter atomic.Int64

	cacheMu  sync.RWMutex
	appCfg   = appConfig{Version: "1.0", Region: "local"}
	hasAppCfg = true

	sessMu       sync.Mutex
	sessions     = make(map[string]*list.Element)
	sessionOrder = list.New()
	maxSessions  = envInt("BENCH_MAX_SESSIONS", 10000, 100)
	sessionTTL   = time.Duration(envInt("BENCH_SESSION_TTL_MS", 300000, 1000)) * time.Millisecond

	samplePath string
)

type sessionEntry struct {
	sid       string
	data      map[string]string
	expiresAt time.Time
}

func envInt(key string, fallback, minVal int) int {
	if v := os.Getenv(key); v != "" {
		if n, err := strconv.Atoi(v); err == nil && n >= minVal {
			return n
		}
	}
	return fallback
}

func envOr(key, fallback string) string {
	if v := os.Getenv(key); v != "" {
		return v
	}
	return fallback
}

func getDBPool(ctx context.Context) (*pgxpool.Pool, error) {
	poolOnce.Do(func() {
		dsn := os.Getenv("DATABASE_URL")
		if dsn == "" {
			host := envOr("BENCH_DB_HOST", "127.0.0.1")
			port := envOr("BENCH_DB_PORT", "5432")
			name := envOr("BENCH_DB_NAME", "rhp_benchmark")
			user := envOr("BENCH_DB_USER", "rhp_bench")
			pass := envOr("BENCH_DB_PASS", "rhp_bench")
			poolMax := envOr("BENCH_DB_POOL_MAX", "32")
			dsn = fmt.Sprintf("postgres://%s:%s@%s:%s/%s?pool_max_conns=%s", user, pass, host, port, name, poolMax)
		}
		cfg, err := pgxpool.ParseConfig(dsn)
		if err != nil {
			poolErr = err
			return
		}
		dbPool, poolErr = pgxpool.NewWithConfig(ctx, cfg)
	})
	return dbPool, poolErr
}

func newSessionID() string {
	var b [16]byte
	if _, err := rand.Read(b[:]); err != nil {
		return strconv.FormatInt(time.Now().UnixNano(), 16)
	}
	return hex.EncodeToString(b[:])
}

func getOrCreateSession(r *http.Request) (string, map[string]string, bool) {
	now := time.Now()
	sessMu.Lock()
	defer sessMu.Unlock()

	if c, err := r.Cookie("BENCH_SID"); err == nil && c.Value != "" {
		if elem, ok := sessions[c.Value]; ok {
			entry := elem.Value.(*sessionEntry)
			if entry.expiresAt.After(now) {
				sessionOrder.MoveToFront(elem)
				entry.expiresAt = now.Add(sessionTTL)
				return c.Value, entry.data, false
			}
			sessionOrder.Remove(elem)
			delete(sessions, c.Value)
		}
	}

	for len(sessions) >= maxSessions {
		back := sessionOrder.Back()
		if back == nil {
			break
		}
		evicted := back.Value.(*sessionEntry)
		sessionOrder.Remove(back)
		delete(sessions, evicted.sid)
	}

	sid := newSessionID()
	data := make(map[string]string)
	elem := sessionOrder.PushFront(&sessionEntry{
		sid:       sid,
		data:      data,
		expiresAt: now.Add(sessionTTL),
	})
	sessions[sid] = elem
	return sid, data, true
}

func writeJSON(w http.ResponseWriter, status int, payload any) {
	w.Header().Set("Content-Type", "application/json; charset=utf-8")
	w.WriteHeader(status)
	_ = json.NewEncoder(w).Encode(payload)
}

func clampQueries(raw string) int {
	if raw == "" {
		return 1
	}
	n, err := strconv.Atoi(raw)
	if err != nil || n < 1 {
		return 1
	}
	if n > 100 {
		return 100
	}
	return n
}

func queryWorldRows(ctx context.Context, queries int) ([]worldRow, error) {
	pool, err := getDBPool(ctx)
	if err != nil {
		return nil, err
	}

	rows := make([]worldRow, queries)
	for i := 0; i < queries; i++ {
		id := ((i * 73) % 10000) + 1
		var row worldRow
		err := pool.QueryRow(ctx, "SELECT id, randomnumber FROM world WHERE id = $1", id).Scan(&row.ID, &row.RandomNumber)
		if err != nil {
			rows[i] = worldRow{ID: id, RandomNumber: 0}
		} else {
			rows[i] = row
		}
	}
	return rows, nil
}

func handleJSON(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, http.StatusOK, jsonResponse{
		Status:  "ok",
		Message: "Hello, World!",
	})
}

func handleCompute(w http.ResponseWriter, _ *http.Request) {
	const n = 1000
	filtered := make([]int, 0, n/2)
	for i := 1; i <= n; i++ {
		score := ((i * 37) % 997) + 1
		if score%2 == 0 {
			filtered = append(filtered, score*3)
		}
	}

	sort.Ints(filtered)
	count := len(filtered)
	checksum := 0
	for _, v := range filtered {
		checksum += v
	}

	top5 := filtered
	if count > 5 {
		top5 = filtered[count-5:]
	}

	writeJSON(w, http.StatusOK, computeResponse{
		Status:    "ok",
		Processed: n,
		Matched:   count,
		Checksum:  checksum,
		Top:       top5,
	})
}

func handleDB(w http.ResponseWriter, r *http.Request) {
	n := clampQueries(r.URL.Query().Get("queries"))
	rows, err := queryWorldRows(r.Context(), n)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, errorResponse{
			Status:  "error",
			Message: err.Error(),
		})
		return
	}

	writeJSON(w, http.StatusOK, dbResponse{
		Status:  "ok",
		Queries: n,
		Rows:    rows,
	})
}

func handleIO(w http.ResponseWriter, r *http.Request) {
	next := ioCounter.Add(1)

	sid, data, isNew := getOrCreateSession(r)
	sessMu.Lock()
	data["bench_last_io"] = strconv.FormatInt(next, 10)
	sessionVal := data["bench_last_io"]
	sessMu.Unlock()

	if isNew {
		http.SetCookie(w, &http.Cookie{
			Name:     "BENCH_SID",
			Value:    sid,
			Path:     "/",
			HttpOnly: true,
		})
	}

	fileBytes := 0
	if raw, err := os.ReadFile(samplePath); err == nil {
		fileBytes = len(raw)
	}

	writeJSON(w, http.StatusOK, ioResponse{
		Status:     "ok",
		CacheHits:  next,
		SessionVal: sessionVal,
		FileBytes:  fileBytes,
	})
}

func handleApp(w http.ResponseWriter, r *http.Request) {
	sid, data, isNew := getOrCreateSession(r)
	sessMu.Lock()
	if _, ok := data["bench_user"]; !ok {
		data["bench_user"] = "bench_guest"
	}
	user := data["bench_user"]
	sessMu.Unlock()

	if isNew {
		http.SetCookie(w, &http.Cookie{
			Name:     "BENCH_SID",
			Value:    sid,
			Path:     "/",
			HttpOnly: true,
		})
	}

	cacheMu.RLock()
	cfg := appCfg
	ok := hasAppCfg
	cacheMu.RUnlock()
	if !ok {
		cacheMu.Lock()
		appCfg = appConfig{Version: "1.0", Region: "local"}
		hasAppCfg = true
		cfg = appCfg
		cacheMu.Unlock()
	}

	rows, err := queryWorldRows(r.Context(), 2)
	if err != nil {
		writeJSON(w, http.StatusInternalServerError, errorResponse{
			Status:  "error",
			Message: err.Error(),
		})
		return
	}

	writeJSON(w, http.StatusOK, appResponse{
		Status:  "ok",
		User:    user,
		Config:  cfg,
		Queries: 2,
		Rows:    rows,
	})
}

func resolveSamplePath() string {
	candidates := []string{
		filepath.Join("data", "sample.txt"),
		filepath.Join("benchmarks", "go", "data", "sample.txt"),
	}
	if exe, err := os.Executable(); err == nil {
		dir := filepath.Dir(exe)
		candidates = append(candidates,
			filepath.Join(dir, "data", "sample.txt"),
			filepath.Join(dir, "..", "data", "sample.txt"),
		)
	}
	for _, p := range candidates {
		if _, err := os.Stat(p); err == nil {
			return p
		}
	}
	return filepath.Join("data", "sample.txt")
}

type isolationResponse struct {
	Status   string   `json:"status"`
	TenantID string   `json:"tenant_id"`
	Nonce    string   `json:"nonce"`
	Keys     []string `json:"keys"`
}

func handleIsolation(w http.ResponseWriter, r *http.Request) {
	defer func() {
		if rec := recover(); rec != nil {
			writeJSON(w, http.StatusInternalServerError, errorResponse{
				Status:  "error",
				Message: fmt.Sprint(rec),
			})
		}
	}()

	tenantID := r.Header.Get("X-Tenant-Id")
	if tenantID == "" {
		tenantID = "anon"
	}
	nonce := r.Header.Get("X-Request-Nonce")
	ctx := map[string]string{
		"tenant_id": tenantID,
		"nonce":     nonce,
		"tag":       tenantID + ":" + nonce,
	}

	if r.URL.Query().Get("fail") == "1" {
		panic("Simulated isolation failure")
	}

	writeJSON(w, http.StatusOK, isolationResponse{
		Status:   "ok",
		TenantID: ctx["tenant_id"],
		Nonce:    ctx["nonce"],
		Keys:     []string{"tenant_id", "nonce", "tag"},
	})
}

func main() {
	samplePath = resolveSamplePath()
	host := envOr("BENCH_GO_HOST", "127.0.0.1")
	port := envOr("BENCH_GO_PORT", "8084")
	addr := host + ":" + port

	mux := http.NewServeMux()
	mux.HandleFunc("/json", handleJSON)
	mux.HandleFunc("/compute", handleCompute)
	mux.HandleFunc("/db", handleDB)
	mux.HandleFunc("/io", handleIO)
	mux.HandleFunc("/app", handleApp)
	mux.HandleFunc("/isolation", handleIsolation)
	mux.HandleFunc("/", func(w http.ResponseWriter, r *http.Request) {
		writeJSON(w, http.StatusNotFound, errorResponse{
			Status:  "error",
			Message: "Not Found",
			Path:    r.URL.Path,
		})
	})

	log.Printf("Go benchmark server listening on http://%s", addr)
	if err := http.ListenAndServe(addr, mux); err != nil {
		log.Fatal(err)
	}
}
