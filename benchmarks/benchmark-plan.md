# RHP vs. PHP Benchmark Plan (Laptop & Roadmap)

## 1. Reference Sample Projects on GitHub

Rather than inventing an arbitrary benchmark, our test suite is modeled after two well-known open-source HTTP benchmark suites:

1. **[TechEmpower/FrameworkBenchmarks](https://github.com/TechEmpower/FrameworkBenchmarks)**
   - Industry-standard `wrk`-based suite that tests **JSON serialization**, **Single DB Query**, **Multiple DB Queries** (`?queries=N`), and **Fortunes/Templates**.
   - Already has reference implementations for raw PHP, Laravel, Swoole, and Workerman.
2. **[the-benchmarker/web-frameworks](https://github.com/the-benchmarker/web-frameworks)**
   - Lightweight `wrk` benchmark comparing routing, JSON payloads, and basic parameter/query handling across runtimes.

For our local suite, we will mirror this structure in a minimal, self-contained **5-route API** (similar in spirit to `examples/todo/`), implemented identically in each target runtime.

---

## 2. Benchmark App Design (5 Focused Routes)

Each route isolates a specific bottleneck instead of mixing everything into one endpoint:

| Route | Workload | What It Measures |
| :--- | :--- | :--- |
| `GET /json` | Returns `{"status":"ok","message":"Hello, World!"}` | Raw HTTP server + JSON serialization throughput |
| `GET /compute` | Loop + array/collection transform (e.g., 1,000-item filter/map/sort) | **Cranelift JIT vs. PHP Zend VM** CPU execution |
| `GET /db?queries=20` | Parameterized PostgreSQL read (`1`, `20`, or `100` queries) | Async/pooled DB I/O vs. blocking PDO; calculates **QPS** |
| `GET /io` | Cache read/write + session read/write + small file read | Persistent in-memory state & non-blocking I/O vs. PHP per-request I/O |
| `GET /app` | Session check + cache lookup + 2 DB queries + JSON response | Realistic end-to-end web request |

---

## 3. Laptop Environment & Setup

**Detected Hardware:**
- **CPU:** 13th Gen Intel Core i7-13700H (20 logical CPUs)
- **RAM:** 15 GiB
- **Already Installed:** `php` (8.5.13 with Zend OPcache 8.5.13), `psql`, `ab`, `cargo`

### Tools to Install
1. **Modern Load Generator (`oha` or `wrk`):**
   ```bash
   # Option A: Install oha via Cargo (gives accurate p50/p95/p99 latency + RPS)
   cargo install oha

   # Option B: Install wrk via apt (matches PerformanceBenchmarks.astro methodology)
   sudo apt update && sudo apt install -y wrk
   ```
2. **Production PHP Stack (Phase 1):**
   `php -S` is single-threaded and only for dev. For a fair production comparison, install `php-fpm` and `nginx` (or Caddy):
   ```bash
   sudo apt install -y php-fpm nginx
   ```
   Ensure OPcache is enabled in `php.ini` (`opcache.enable=1`, `opcache.validate_timestamps=0`).

### Laptop Benchmarking Rules (Minimize Noise)
- Plug into **AC power** and set CPU governor to `performance` if available.
- Close browsers, IDEs, and background updaters during measurement.
- **Pin CPU cores** with `taskset` so the load generator and server don't compete:
  - Server + DB: cores `0-7` (`taskset -c 0-7 ...`)
  - Load generator (`wrk`/`oha`): cores `8-15` (`taskset -c 8-15 ...`)
- Always run a **10-second warmup** before each **30-second measured run**.
- Run each test **3 times** and record the **median**.

---

## 4. Phase 1: PHP 8.5 (PHP-FPM) vs. RHP

### Step 1: Build RHP in Release Mode
```bash
cargo build --release
```
*(Never benchmark debug builds.)*

### Step 2: Create Identical Benchmark Apps
Create a `benchmarks/` directory with two minimal implementations of the 5 routes above:
- `benchmarks/php/` — PHP 8.5 behind Nginx + PHP-FPM (`pm = static`, `pm.max_children = 8` or `16`).
- `benchmarks/rhp/` — RHP release server (`./target/release/rhp build ...` / `serve`).

### Step 3: Run Load Tests & Collect Metrics
For each route (`/json`, `/compute`, `/db?queries=20`, `/io`, `/app`):

```bash
# 1. Warmup (10s, discard)
taskset -c 8-15 wrk -t4 -c50 -d10s http://127.0.0.1:8080/json

# 2. Measure (30s)
taskset -c 8-15 wrk -t8 -c100 -d30s --latency http://127.0.0.1:8080/json
```
*(Or with `oha`: `taskset -c 8-15 oha -z 30s -c 100 http://127.0.0.1:8080/json`)*

### Step 4: Calculate Website Metrics

1. **Throughput (Req/sec):**
   $$\text{RPS} = \frac{\text{Total Completed Requests}}{30\text{s}}$$
2. **Queries/sec (QPS)** (for `/db?queries=N`):
   $$\text{QPS} = \text{RPS} \times N$$
3. **p99 Latency:** Read directly from `wrk --latency` (`99%` line) or `oha` (`99.00%`).
4. **Memory Footprint (Total RSS under load):**
   ```bash
   # RHP
   ps -C rhp -o rss= | awk '{sum+=$1} END {printf "%.1f MB\n", sum/1024}'
   # PHP-FPM
   ps -C php-fpm -o rss= | awk '{sum+=$1} END {printf "%.1f MB\n", sum/1024}'
   ```
5. **Memory Efficiency:**
   $$\text{Req/sec per MB} = \frac{\text{RPS}}{\text{Total RSS (MB)}}$$
6. **Bootstrap / Cold-Start Time:**
   - RHP: Persistent worker (`0.0ms` per-request bootstrap).
   - PHP-FPM: Measure per-request bootstrap or CLI startup via `hyperfine`.

---

## 5. Phase 2 (Future): Laravel & Octane Comparison

Once Phase 1 is automated and verified, add three more directories under `benchmarks/` implementing the **exact same 5 routes**:

1. **`benchmarks/laravel-fpm/`** — Standard Laravel 11/12 + Nginx + PHP-FPM + OPcache
   - Demonstrates traditional per-request framework bootstrap overhead.
2. **`benchmarks/laravel-octane-swoole/`** — Laravel Octane with Swoole (`php artisan octane:start --server=swoole --workers=8`)
   - Demonstrates persistent PHP event-loop workers.
3. **`benchmarks/laravel-octane-frankenphp/`** — Laravel Octane with FrankenPHP (`php artisan octane:start --server=frankenphp --workers=8`)
   - Demonstrates Go/Caddy-embedded persistent PHP workers.

---

## 6. Target Output Table (for `PerformanceBenchmarks.astro`)

| Runtime / Environment | Bootstrap Time | Throughput (Req/sec) | DB QPS (`N=20`) | p99 Latency | GC Pause Time | Memory (RSS) | Req/sec per MB |
| :--- | :--- | :--- | :--- | :--- | :--- | :--- | :--- |
| **RHP (Cranelift JIT)** | `0.0ms` (Persistent) | *TBD* | *TBD* | *TBD* | `0.0ms` (Zero-GC) | *TBD* | *TBD* |
| **PHP 8.5 (PHP-FPM + OPcache)** | *TBD* | *TBD* | *TBD* | *TBD* | Cyclic GC | *TBD* | *TBD* |
| **Laravel (PHP-FPM)** *(Phase 2)* | *TBD* | *TBD* | *TBD* | *TBD* | Cyclic GC | *TBD* | *TBD* |
| **Laravel Octane (Swoole)** *(Phase 2)* | Persistent | *TBD* | *TBD* | *TBD* | Cyclic GC | *TBD* | *TBD* |
| **Laravel Octane (FrankenPHP)** *(Phase 2)* | Persistent | *TBD* | *TBD* | *TBD* | Cyclic GC | *TBD* | *TBD* |

> **Note:** Label laptop-run numbers clearly with your laptop specs (`i7-13700H, 15 GiB RAM, Ubuntu/Linux`) during development. Before final website launch, re-run the exact same scripts on a dedicated cloud VM (e.g., `c6i.2xlarge`) to match the footnote in [`PerformanceBenchmarks.astro`](file:///home/yogesh/code/rhp/website/src/components/landing/PerformanceBenchmarks.astro).
