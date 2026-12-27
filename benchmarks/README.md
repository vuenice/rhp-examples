# RHP Benchmark Suite

Apples-to-apples HTTP & PostgreSQL benchmark suite comparing **PHP 8.3 (PHP-FPM + OPcache)**, **RHP (Cranelift JIT)**, **Node.js (Cluster)**, **Bun (`SO_REUSEPORT`)**, and **Go (`net/http` + `pgxpool`)** across identical workloads, CPU core budgets, and bounded session stores.

---

## Latest Measured Results (PHP-FPM, RHP, Node.js, Bun)

> **Hardware & OS:** `13th Gen Intel(R) Core(TM) i7-13700H` (20 logical CPUs, 15.34 GiB RAM, `powersave` governor), Linux Mint 22.3 (kernel `7.0.0-44-generic`)  
> **Load Generator:** `oha 1.17.0` (`--no-tui --output-format json`), pinned to cores `8-15` (`10s` warmup @ `c=50`, `3 x 30s` measured @ `c=100`)  
> **Database:** PostgreSQL `16.16` over TCP (`127.0.0.1:5432`, `max_connections=100`, `shared_buffers=128MB`)  
> **Runtimes:** PHP-FPM `8.3.6` (behind Nginx `1.24.0`, OPcache enabled), RHP `0.2.3-alpha.1` (`[telemetry] mode = "metrics"` in `rhp.toml`), Node.js `v22.24.0` (`pg.Pool` budgeted per worker), Bun `1.5.0` (`postgres.js` budgeted per worker)  
> *Note: Go results will be added once that run is completed.*

### 8 Workers / 8 Cores (`taskset -c 0-7`)

#### Summary

| Runtime / Environment | Bootstrap Time | `/json` Req/sec | DB QPS (`N=20`) | p95 (`/json`) | p99 (`/json`) | p99.9 (`/json`) | Error % | GC Pause Time | Memory (RSS) | Req/sec per MB |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- | ---: | ---: |
| **PHP (PHP-FPM + OPcache)** | Per-request | 88,949.1 | 154,529.6 | 1.26ms | 1.38ms | 1.76ms | 0.00% | Cyclic GC | 184.6 MB | 481.8 |
| **RHP (Cranelift JIT)** | `0.0ms` (Persistent) | 345,111.1 | **161,347.3** | 0.42ms | **0.45ms** | **0.63ms** | 0.00% | `0.0ms` (Zero-GC) | **41.1 MB** | **8,386.7** |
| **Node.js (Cluster)** | Persistent | 346,510.6 | 145,681.3 | 0.54ms | 0.71ms | 0.94ms | 0.00% | V8 Mark-Sweep | 690.0 MB | 502.2 |
| **Bun (reusePort)** | Persistent | **682,416.3** | 59,830.7 | **0.14ms** | 3.11ms | 5.23ms | 0.00% | JSC GC | 329.9 MB | 2,068.2 |

#### Per-Route Breakdown (Median of 3 x 30s runs)

| Route | Runtime | Throughput (Req/sec) | p50 (ms) | p95 (ms) | p99 (ms) | p99.9 (ms) | Non-2xx | Error % | Memory RSS (MB) | Req/sec per MB |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `/json` | PHP-FPM | 88,949.1 | 1.11 | 1.26 | 1.38 | 1.76 | 0 | 0.00% | 184.6 | 481.8 |
| `/json` | RHP | 345,111.1 | 0.28 | 0.42 | 0.45 | 0.63 | 0 | 0.00% | 41.1 | 8,386.7 |
| `/json` | Node.js | 346,510.6 | 0.27 | 0.54 | 0.71 | 0.94 | 0 | 0.00% | 690.0 | 502.2 |
| `/json` | Bun | 682,416.3 | 0.07 | 0.14 | 3.11 | 5.23 | 0 | 0.00% | 329.9 | 2,068.2 |
| `/compute` | PHP-FPM | 38,227.4 | 2.60 | 2.83 | 3.05 | 3.68 | 0 | 0.00% | 186.2 | 205.3 |
| `/compute` | RHP | 47,616.3 | 2.09 | 3.04 | 3.10 | 3.18 | 0 | 0.00% | 51.8 | 920.1 |
| `/compute` | Node.js | 73,407.1 | 1.30 | 2.28 | 2.71 | 3.03 | 0 | 0.00% | 701.0 | 104.7 |
| `/compute` | Bun | 137,669.0 | 0.67 | 1.33 | 1.81 | 2.83 | 0 | 0.00% | 337.1 | 408.4 |
| `/db?queries=20` | PHP-FPM | 7,726.5 | 12.82 | 14.29 | 16.01 | 22.00 | 0 | 0.00% | 234.3 | 33.0 |
| `/db?queries=20` | RHP | 8,067.4 | 12.59 | 17.92 | 18.62 | 21.17 | 0 | 0.00% | 53.2 | 151.5 |
| `/db?queries=20` | Node.js | 7,284.1 | 13.96 | 17.88 | 19.62 | 27.57 | 0 | 0.00% | 815.6 | 8.9 |
| `/db?queries=20` | Bun | 2,991.5 | 30.16 | 71.55 | 86.99 | 99.56 | 0 | 0.00% | 439.6 | 6.8 |
| `/io` | PHP-FPM | 36,307.2 | 2.57 | 3.20 | 3.87 | 13.42 | 0 | 0.00% | 236.1 | 153.8 |
| `/io` | RHP | 202,166.8 | 0.49 | 0.69 | 0.71 | 0.83 | 0 | 0.00% | 53.2 | 3,798.0 |
| `/io` | Node.js | 54,103.3 | 1.57 | 3.85 | 5.28 | 7.34 | 0 | 0.00% | 936.6 | 57.8 |
| `/io` | Bun | 153,088.4 | 0.44 | 1.89 | 4.05 | 7.03 | 0 | 0.00% | 481.7 | 317.8 |
| `/app` | PHP-FPM | 16,860.9 | 5.14 | 6.31 | 8.26 | 313.48 | 0 | 0.00% | 234.0 | 72.1 |
| `/app` | RHP | 53,255.4 | 1.81 | 2.64 | 2.78 | 3.33 | 0 | 0.00% | 53.2 | 1,000.9 |
| `/app` | Node.js | 45,098.2 | 2.23 | 3.34 | 4.57 | 7.58 | 0 | 0.00% | 959.7 | 47.0 |
| `/app` | Bun | 11,173.9 | 8.60 | 14.76 | 18.98 | 22.72 | 0 | 0.00% | 448.5 | 24.9 |

---

### 1 Worker / 1 Core (`taskset -c 0`)

#### Summary

| Runtime / Environment | Bootstrap Time | `/json` Req/sec | DB QPS (`N=20`) | p95 (`/json`) | p99 (`/json`) | p99.9 (`/json`) | Error % | GC Pause Time | Memory (RSS) | Req/sec per MB |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- | ---: | ---: |
| **PHP (PHP-FPM + OPcache)** | Per-request | 27,445.1 | 38,365.0 | 3.99ms | 4.66ms | 6.39ms | 0.00% | Cyclic GC | 258.5 MB | 106.2 |
| **RHP (Cranelift JIT)** | `0.0ms` (Persistent) | 100,808.1 | 61,775.7 | 1.03ms | 1.09ms | 1.52ms | 0.00% | `0.0ms` (Zero-GC) | **22.8 MB** | 4,417.5 |
| **Node.js (Cluster)** | Persistent | 94,183.3 | **75,285.2** | 1.28ms | 1.50ms | 2.14ms | 0.00% | V8 Mark-Sweep | 95.8 MB | 983.0 |
| **Bun (reusePort)** | Persistent | **239,802.9** | 8,005.8 | **0.49ms** | **0.83ms** | **1.25ms** | 0.00% | JSC GC | 36.2 MB | **6,622.6** |

#### Per-Route Breakdown (Median of 3 x 30s runs)

| Route | Runtime | Throughput (Req/sec) | p50 (ms) | p95 (ms) | p99 (ms) | p99.9 (ms) | Non-2xx | Error % | Memory RSS (MB) | Req/sec per MB |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `/json` | PHP-FPM | 27,445.1 | 3.64 | 3.99 | 4.66 | 6.39 | 0 | 0.00% | 258.5 | 106.2 |
| `/json` | RHP | 100,808.1 | 0.99 | 1.03 | 1.09 | 1.52 | 0 | 0.00% | 22.8 | 4,417.5 |
| `/json` | Node.js | 94,183.3 | 1.03 | 1.28 | 1.50 | 2.14 | 0 | 0.00% | 95.8 | 983.0 |
| `/json` | Bun | 239,802.9 | 0.40 | 0.49 | 0.83 | 1.25 | 0 | 0.00% | 36.2 | 6,622.6 |
| `/compute` | PHP-FPM | 9,883.0 | 10.04 | 10.80 | 11.60 | 17.08 | 0 | 0.00% | 258.6 | 38.2 |
| `/compute` | RHP | 12,885.3 | 7.67 | 8.35 | 10.69 | 13.56 | 0 | 0.00% | 26.1 | 494.4 |
| `/compute` | Node.js | 21,544.8 | 4.59 | 4.99 | 5.24 | 8.96 | 0 | 0.00% | 100.8 | 213.7 |
| `/compute` | Bun | 39,553.4 | 2.50 | 2.68 | 2.90 | 5.01 | 0 | 0.00% | 37.1 | 1,067.0 |
| `/db?queries=20` | PHP-FPM | 1,918.2 | 43.06 | 79.84 | 308.17 | 498.76 | 0 | 0.00% | 233.7 | 8.2 |
| `/db?queries=20` | RHP | 3,088.8 | 32.18 | 33.38 | 35.17 | 78.14 | 0 | 0.00% | 28.1 | 109.8 |
| `/db?queries=20` | Node.js | 3,764.3 | 26.47 | 30.41 | 35.84 | 40.03 | 0 | 0.00% | 109.2 | 34.5 |
| `/db?queries=20` | Bun | 400.3 | 249.56 | 298.56 | 317.63 | 340.78 | 0 | 0.00% | 60.7 | 6.6 |
| `/io` | PHP-FPM | 8,506.9 | 9.78 | 11.27 | 16.12 | 601.80 | 0 | 0.00% | 213.8 | 39.8 |
| `/io` | RHP | 63,408.6 | 1.57 | 1.64 | 1.70 | 2.50 | 0 | 0.00% | 28.1 | 2,258.9 |
| `/io` | Node.js | 19,852.4 | 4.84 | 6.79 | 7.84 | 17.42 | 0 | 0.00% | 133.4 | 148.9 |
| `/io` | Bun | 51,580.2 | 1.86 | 2.94 | 4.44 | 6.01 | 0 | 0.00% | 79.5 | 648.9 |
| `/app` | PHP-FPM | 5,207.2 | 16.88 | 18.90 | 23.63 | 643.34 | 0 | 0.00% | 213.8 | 24.4 |
| `/app` | RHP | 20,661.2 | 4.82 | 5.09 | 5.40 | 8.41 | 0 | 0.00% | 28.1 | 734.5 |
| `/app` | Node.js | 20,685.6 | 4.68 | 6.21 | 7.02 | 18.90 | 0 | 0.00% | 133.3 | 155.1 |
| `/app` | Bun | 2,315.9 | 40.20 | 57.49 | 66.88 | 71.47 | 0 | 0.00% | 83.1 | 27.9 |

---

## Routes & Workloads

| Route | Workload | What It Measures |
| :--- | :--- | :--- |
| `GET /json` | Returns `{"status":"ok","message":"Hello, World!"}` | Raw HTTP server + JSON serialization |
| `GET /compute` | 1,000-item filter, map, sort, checksum | JIT / VM CPU execution |
| `GET /db?queries=20` | 20 parameterized PostgreSQL `SELECT` queries | Pooled DB I/O & QPS |
| `GET /io` | In-memory cache + bounded LRU/TTL session + file read | Persistent state & I/O |
| `GET /app` | Session + cache + 2 DB queries + JSON | Realistic end-to-end web request |
| `GET /isolation` | `X-Tenant-Id` / `X-Request-Nonce` + `?fail=1` | Request-scoped isolation & exception safety |

---

## Running the Benchmarks

### 1. Database Setup
```bash
# Option A: Docker PostgreSQL 16 (pre-seeded, max_connections=200)
docker compose -f benchmarks/docker-compose.yml up -d

# Option B: Local PostgreSQL
./benchmarks/db/setup.sh
```

### 2. Run Benchmarks (8-Core + 1-Core Profiles)
```bash
./benchmarks/scripts/run-benchmarks.sh --include-single-core
# Or target specific runtimes:
BENCH_TARGETS="rhp php node bun go" ./benchmarks/scripts/run-benchmarks.sh --include-single-core
```

### 3. Sustained Soak & Memory-Stability Test
```bash
SOAK_DURATION=30m SOAK_ROUTE=/io ./benchmarks/scripts/run-soak.sh
```

### 4. Request-Isolation & Leak-Verification Test
```bash
python3 benchmarks/scripts/verify-isolation.py \
  rhp=http://127.0.0.1:8080 \
  php=http://127.0.0.1:8081 \
  node=http://127.0.0.1:8082 \
  bun=http://127.0.0.1:8083 \
  go=http://127.0.0.1:8084
```
