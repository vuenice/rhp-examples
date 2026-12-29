# RHP Benchmark Suite

Apples-to-apples HTTP & PostgreSQL benchmark suite comparing **PHP 8.3 (PHP-FPM + OPcache)**, **RHP (Cranelift JIT)**, **Node.js (Cluster)**, **Bun (`SO_REUSEPORT`)**, **Laravel (PHP-FPM + OPcache)**, **Laravel Octane (Swoole)**, and **Laravel Octane (FrankenPHP)** across identical workloads, CPU core budgets, and bounded session stores.

---

## Latest Measured Results (8 Workers / 8 Cores, `taskset -c 0-7`)

> **Run ID:** `20261228-163621` (RHP re-run: `20261228-223136`; Laravel runs: `20261229-135043`)  
> **Hardware & OS:** `13th Gen Intel(R) Core(TM) i7-13700H` (20 logical CPUs, 15.34 GiB RAM, `powersave` governor), Linux Mint 22.3 (kernel `7.0.0-44-generic`)  
> **Load Generator:** `oha 1.17.0` (`--no-tui --output-format json`), pinned to cores `8-15` (`5s` warmup @ `c=50`, `3 x 10s` measured @ `c=100`; Laravel run `20261229-135043` used `10s` warmup @ `c=50`, `3 x 30s` measured @ `c=100`)  
> **Database:** Local PostgreSQL `16.16` over TCP (`127.0.0.1:5432`, `max_connections=100`, `shared_buffers=128MB`)  
> **Runtimes:** RHP `0.2.3-alpha.1` (`[telemetry] mode = "metrics"` in `rhp.toml`), PHP-FPM `8.3.6` (behind Nginx `1.24.0`, OPcache enabled; PHP CLI `8.5.13`), Node.js `v22.24.0`, Bun `1.5.0`, Laravel `12.78.0` + Octane `v2.28.0` (PHP-FPM `8.3.6` + Nginx, Swoole `6.2.3` on PHP `8.3.6`, FrankenPHP `v1.14.3`)

### Summary (Median across runs)

| Runtime / Environment | HTTP Cold Start | `/json` Req/sec | DB QPS (`N=20`) | p95 (`/json`) | p99 (`/json`) | p99.9 (`/json`) | Error % | GC Pause Time | Memory (RSS) | Req/sec per MB | CPU % (`/json`) | CPU µs/req (`/json`) |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- | ---: | ---: | ---: | ---: |
| **RHP (Cranelift JIT)** | **12.07 ms** | 470,553.2 | **458,517.1** | 0.30ms | **0.37ms** | **0.50ms** | 0.00% | `0.0ms` (Zero-GC) | **40.1 MB** | **11,722.8** | 88.5% | 16.97 |
| **PHP (PHP-FPM + OPcache)** | 23.68 ms | 49,680.4 | 86,082.2 | 3.55ms | 4.06ms | 4.60ms | 0.00% | Cyclic GC | 496.2 MB | 100.1 | 76.5% | 127.00 |
| **Node.js (Cluster)** | 58.48 ms | 205,394.5 | 153,060.2 | 1.08ms | 1.53ms | 2.57ms | 0.00% | V8 Mark-Sweep | 629.7 MB | 326.2 | 94.0% | 38.74 |
| **Bun (reusePort)** | 18.22 ms | **686,185.6** | 96,429.7 | **0.14ms** | 3.11ms | 5.15ms | 0.00% | JSC GC | 330.8 MB | 2,074.3 | **68.9%** | **9.39** |
| **Laravel (PHP-FPM + OPcache)** | — | 1,755.7 | 21,364.5 | 59.74ms | 61.48ms | 64.25ms | 0.00% | Cyclic GC | 336.2 MB | 5.2 | 97.5% | 4,459.32 |
| **Laravel Octane (Swoole)** | — | 5,794.0 | 35,922.9 | 16.06ms | 129.57ms | 155.03ms | 0.00% | Cyclic GC | 1,239.3 MB | 4.7 | 2.9% | 40.12 |
| **Laravel Octane (FrankenPHP)** | — | 5,233.9 | 36,843.3 | 21.95ms | 23.81ms | 26.34ms | 0.00% | Cyclic GC | 290.0 MB | 18.0 | 98.3% | 1,509.76 |

### Per-Route Breakdown (Median across runs)

| Route | Runtime | Throughput (Req/sec) | p50 (ms) | p95 (ms) | p99 (ms) | p99.9 (ms) | Non-2xx | Error % | Memory RSS (MB) | Req/sec per MB | CPU % | CPU µs/req |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `/json` | RHP | 470,553.2 | 0.21 | 0.30 | 0.37 | 0.50 | 0 | 0.00% | 40.1 | 11,722.8 | 88.5% | 16.97 |
| `/json` | PHP-FPM | 49,680.4 | 1.78 | 3.55 | 4.06 | 4.60 | 0 | 0.00% | 496.2 | 100.1 | 76.5% | 127.00 |
| `/json` | Node.js | 205,394.5 | 0.43 | 1.08 | 1.53 | 2.57 | 0 | 0.00% | 629.7 | 326.2 | 94.0% | 38.74 |
| `/json` | Bun | 686,185.6 | 0.07 | 0.14 | 3.11 | 5.15 | 0 | 0.00% | 330.8 | 2,074.3 | 68.9% | 9.39 |
| `/json` | Laravel FPM | 1,755.7 | 57.00 | 59.74 | 61.48 | 64.25 | 0 | 0.00% | 336.2 | 5.2 | 97.5% | 4,459.32 |
| `/json` | Laravel Swoole | 5,794.0 | 14.90 | 16.06 | 129.57 | 155.03 | 0 | 0.00% | 1,239.3 | 4.7 | 2.9% | 40.12 |
| `/json` | Laravel FrankenPHP | 5,233.9 | 18.91 | 21.95 | 23.81 | 26.34 | 0 | 0.00% | 290.0 | 18.0 | 98.3% | 1,509.76 |
| `/compute` | RHP | 56,378.6 | 1.80 | 2.11 | 2.56 | 3.00 | 0 | 0.00% | 50.6 | 1,114.2 | 98.1% | 141.83 |
| `/compute` | PHP-FPM | 22,605.7 | 4.11 | 7.45 | 8.23 | 8.99 | 0 | 0.00% | 497.9 | 45.4 | 82.5% | 298.52 |
| `/compute` | Node.js | 77,515.7 | 1.21 | 2.21 | 2.62 | 3.39 | 0 | 0.00% | 692.5 | 111.9 | 97.6% | 103.19 |
| `/compute` | Bun | 137,869.7 | 0.63 | 1.26 | 2.04 | 2.97 | 0 | 0.00% | 337.9 | 408.1 | 95.5% | 57.83 |
| `/compute` | Laravel FPM | 1,633.8 | 61.26 | 63.78 | 66.05 | 70.98 | 0 | 0.00% | 337.2 | 4.8 | 97.5% | 4,795.59 |
| `/compute` | Laravel Swoole | 4,979.4 | 17.78 | 19.00 | 131.26 | 154.49 | 0 | 0.00% | 1,250.7 | 4.0 | 2.2% | 35.23 |
| `/compute` | Laravel FrankenPHP | 4,671.6 | 21.29 | 23.71 | 25.33 | 27.89 | 0 | 0.00% | 290.2 | 16.1 | 99.1% | 1,703.96 |
| `/db?queries=20` | RHP | 22,925.9 | 4.09 | 8.17 | 9.35 | 11.20 | 0 | 0.00% | 66.5 | 344.9 | 75.5% | 267.06 |
| `/db?queries=20` | PHP-FPM | 4,304.1 | 20.61 | 41.75 | 43.41 | 45.38 | 0 | 0.00% | 545.4 | 7.9 | 37.6% | 706.89 |
| `/db?queries=20` | Node.js | 7,653.0 | 13.86 | 18.73 | 20.19 | 25.96 | 0 | 0.00% | 811.1 | 9.4 | 69.0% | 726.70 |
| `/db?queries=20` | Bun | 4,821.5 | 19.23 | 38.28 | 44.26 | 49.19 | 0 | 0.00% | 453.9 | 10.6 | 98.0% | 1637.99 |
| `/db?queries=20` | Laravel FPM | 1,068.2 | 93.66 | 97.21 | 100.87 | 106.96 | 0 | 0.00% | 391.2 | 2.7 | 81.4% | 6,128.86 |
| `/db?queries=20` | Laravel Swoole | 1,796.1 | 53.35 | 58.43 | 176.40 | 181.91 | 0 | 0.00% | 1,298.0 | 1.4 | 1.1% | 50.20 |
| `/db?queries=20` | Laravel FrankenPHP | 1,842.2 | 54.19 | 57.13 | 59.93 | 62.94 | 0 | 0.00% | 308.2 | 6.0 | 68.7% | 2,993.28 |
| `/io` | RHP | 237,100.6 | 0.43 | 0.54 | 0.95 | 1.09 | 0 | 0.00% | 68.5 | 3,459.8 | 93.3% | 33.71 |
| `/io` | PHP-FPM | 19,828.2 | 4.47 | 8.52 | 9.33 | 156.07 | 0 | 0.00% | 546.9 | 36.3 | 77.8% | 318.20 |
| `/io` | Node.js | 54,854.3 | 1.59 | 3.62 | 4.96 | 6.77 | 0 | 0.00% | 961.2 | 57.1 | 77.5% | 115.03 |
| `/io` | Bun | 161,938.5 | 0.44 | 1.60 | 3.76 | 6.53 | 0 | 0.00% | 543.2 | 298.1 | 90.9% | 47.19 |
| `/io` | Laravel FPM | 682.6 | 133.63 | 251.36 | 460.70 | 568.50 | 0 | 0.00% | 399.3 | 1.7 | 99.3% | 11,715.41 |
| `/io` | Laravel Swoole | 381.7 | 23.23 | 1,023.82 | 1,977.00 | 2,026.01 | 0 | 0.00% | 1,267.5 | 0.3 | 3.8% | 944.71 |
| `/io` | Laravel FrankenPHP | 172.2 | 419.05 | 1,442.18 | 2,637.25 | 3,582.61 | 0 | 0.00% | 343.4 | 0.5 | 99.9% | 47,406.24 |
| `/app` | RHP | 138,192.3 | 0.65 | 1.24 | 1.92 | 4.29 | 0 | 0.00% | 71.8 | 1,925.2 | 88.6% | 53.56 |
| `/app` | PHP-FPM | 8,475.6 | 10.41 | 19.41 | 20.78 | 118.84 | 0 | 0.00% | 547.1 | 15.5 | 61.8% | 585.59 |
| `/app` | Node.js | 47,331.4 | 2.11 | 3.20 | 4.34 | 7.33 | 0 | 0.00% | 982.5 | 48.2 | 87.2% | 149.74 |
| `/app` | Bun | 22,620.4 | 4.10 | 7.43 | 9.27 | 12.39 | 0 | 0.00% | 543.9 | 41.6 | 98.3% | 351.18 |
| `/app` | Laravel FPM | 421.8 | 198.71 | 445.57 | 872.38 | 1,104.34 | 0 | 0.00% | 399.9 | 1.1 | 98.6% | 18,876.85 |
| `/app` | Laravel Swoole | 323.8 | 29.18 | 1,260.48 | 2,453.03 | 2,631.90 | 0 | 0.00% | 1,302.3 | 0.2 | 0.0% | 0.00 |
| `/app` | Laravel FrankenPHP | 159.8 | 267.48 | 1,774.85 | 2,702.81 | 4,156.14 | 0 | 0.00% | 344.7 | 0.5 | 99.7% | 51,054.54 |

---

## Cold-Start Measurements

Measured via [measure-cold-start.py](file:///home/yogesh/code/rhp-examples/benchmarks/scripts/measure-cold-start.py) rather than reporting `0.0ms (Persistent)`:

- **CLI One-Shot Cold-Start** (`hyperfine --warmup 3 --runs 15`): executes a minimal print-and-exit script from a cold process.
- **HTTP Server Cold-Start** (5 runs per runtime, 1 worker pinned to core `0`): wall-clock time from spawning the server process (`<runtime>/run.sh`) until the first `200 OK` response from `GET /json` (for RHP, this includes Cranelift JIT compilation of `app.rhp`).

| Runtime | CLI Cold-Start (Median) | CLI Mean | HTTP Server Cold-Start (Median) | HTTP Mean | HTTP Min / Max |
| :--- | ---: | ---: | ---: | ---: | ---: |
| **RHP** (`rhp build` / `rhp start`) | **2.09 ms** | 1.97 ms | **12.07 ms** | 12.31 ms | 10.89 / 13.90 ms |
| **Bun** (`bun -e` / `server.ts`) | 2.59 ms | 2.55 ms | 18.22 ms | 22.16 ms | 18.05 / 37.75 ms |
| **PHP** (`php 8.5` CLI / `php-fpm8.3` + Nginx) | 25.20 ms | 28.43 ms | 23.68 ms | 23.73 ms | 21.89 / 25.32 ms |
| **Node.js** (`node -e` / `server.mjs`) | 16.51 ms | 16.47 ms | 58.48 ms | 63.05 ms | 58.14 / 81.55 ms |

---

## Sustained Memory Soak Results

> **Run ID:** `soak-20261228-165406` (RHP re-run: `soak-20261228-223620`)  
> **Configuration:** `SOAK_ROUTE=/io`, `SOAK_DURATION=3m`, `CALIBRATE_PCT=70` (70% of each runtime's calibrated `/io` capacity), `SAMPLE_INTERVAL_SEC=5`, 8 workers (`taskset -c 0-7`), load generator on cores `8-15`.

| Runtime | Start RSS | End RSS | Peak RSS | Net Growth | Achieved RPS | p99 (ms) | p99.9 (ms) | Error % | RSS Trend |
| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |
| **RHP** | **42.5 MB** | **44.9 MB** | **45.0 MB** | +2.5 MB (+5.8%) | **200,007.9** | 2.94 | **3.92** | 0.00% | `▁▅▅█████████████████████████▇▇` |
| **Bun** | 384.7 MB | 373.1 MB | 429.8 MB | -11.6 MB (-3.0%) | 133,090.8 | **2.16** | 4.34 | 0.00% | `▂▇▆▆▆▆▇▇▇▇▆▆▇▇▆▆▇▇▇▇▇█▇▇▇▇▆▇▇▇` |
| **PHP-FPM** | 667.9 MB | 666.9 MB | 667.9 MB | -1.0 MB (-0.1%) | 26,260.4 | 4.41 | 42.39 | 0.00% | `█▇▇▇▇▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁▁` |
| **Node.js** | 895.5 MB | 1,005.5 MB | 1,006.3 MB | +110.0 MB (+12.3%) | 40,733.5 | 2.69 | 4.78 | 0.00% | `▁▅▆▆▆▆▆▆▆▇▇▇▇▇▇▇▇▇▇▇▇▇▇▇▇▇▇▇█▇` |

---

## Request-Isolation & Leak-Verification Results

Executed via [verify-isolation.py](file:///home/yogesh/code/rhp-examples/benchmarks/scripts/verify-isolation.py) against each 8-worker server (`c=100` concurrent clients, `n=500` requests to `GET /isolation`, 20% triggering simulated `500` errors via `?fail=1`, verifying per-request `X-Tenant-Id`, `X-Request-Nonce`, and key isolation):

| Runtime | Concurrency / Requests | Simulated 500s | Result |
| :--- | :---: | :---: | :--- |
| **RHP** | `c=100, n=500` | 100 | `PASS (500/500 isolated, 0 leaks, 100 simulated 500s clean)` |
| **PHP-FPM** | `c=100, n=500` | 100 | `PASS (500/500 isolated, 0 leaks, 100 simulated 500s clean)` |
| **Node.js** | `c=100, n=500` | 100 | `PASS (500/500 isolated, 0 leaks, 100 simulated 500s clean)` |
| **Bun** | `c=100, n=500` | 100 | `PASS (500/500 isolated, 0 leaks, 100 simulated 500s clean)` |

---

## RHP Comparison Summary (Pros & Cons)

### 1. RHP vs. PHP 8.3 (PHP-FPM + OPcache)

**Pros (RHP leads across every metric):**
- **`/json` throughput:** **+847.2%** (`470,553` vs `49,680` req/s)
- **`/compute` throughput:** **+149.4%** (`56,379` vs `22,606` req/s)
- **`/db?queries=20` throughput & QPS:** **+432.7%** (`458,517` vs `86,082` QPS)
- **`/io` throughput:** **+1,095.8%** (`237,101` vs `19,828` req/s)
- **`/app` throughput:** **+1,530.5%** (`138,192` vs `8,476` req/s)
- **Tail latency (`/json`):** **-90.9%** p99 (`0.37ms` vs `4.06ms`), **-89.1%** p99.9 (`0.50ms` vs `4.60ms`)
- **Memory RSS (`/json`):** **-91.9%** (`40.1 MB` vs `496.2 MB`), **+11,611.1%** req/sec per MB
- **CPU efficiency (`/json`):** **-86.6%** CPU µs/req (`16.97` vs `127.00` µs/req)
- **3m Soak (`/io`):** **+661.6%** achieved RPS (`200,008` vs `26,260`), **-93.3%** peak RSS (`45.0 MB` vs `667.9 MB`)
- **Cold start:** **-49.0%** HTTP (`12.07ms` vs `23.68ms`), **-91.7%** CLI (`2.09ms` vs `25.20ms`)

**Cons:**
- None in these benchmark metrics.

### 2. RHP vs. Node.js (Cluster)

**Pros (RHP leads):**
- **`/json` throughput:** **+129.1%** (`470,553` vs `205,395` req/s)
- **`/db?queries=20` throughput & QPS:** **+199.6%** (`458,517` vs `153,060` QPS)
- **`/io` throughput:** **+332.2%** (`237,101` vs `54,854` req/s)
- **`/app` throughput:** **+192.0%** (`138,192` vs `47,331` req/s)
- **Tail latency (`/json`):** **-75.8%** p99 (`0.37ms` vs `1.53ms`), **-80.5%** p99.9 (`0.50ms` vs `2.57ms`)
- **Memory RSS (`/json`):** **-93.6%** (`40.1 MB` vs `629.7 MB`), **+3,493.7%** req/sec per MB
- **CPU efficiency (`/json`):** **-56.2%** CPU µs/req (`16.97` vs `38.74` µs/req)
- **3m Soak (`/io`):** **+391.0%** achieved RPS (`200,008` vs `40,734`), **-95.5%** peak RSS (`45.0 MB` vs `1,006.3 MB`)
- **Cold start:** **-79.4%** HTTP (`12.07ms` vs `58.48ms`), **-87.3%** CLI (`2.09ms` vs `16.51ms`)

**Cons (Node.js leads):**
- **`/compute` (CPU-bound) throughput:** **-27.3%** (`56,379` vs `77,516` req/s)
- **Soak p99 latency:** **+9.3%** higher (`2.94ms` vs `2.69ms`, though RHP has lower p99.9 at `3.92ms` vs `4.78ms`)

### 3. RHP vs. Bun

**Pros (RHP leads):**
- **`/app` (end-to-end) throughput:** **+510.9%** (`138,192` vs `22,620` req/s)
- **`/db?queries=20` throughput & QPS:** **+375.5%** (`458,517` vs `96,430` QPS)
- **`/io` throughput:** **+46.4%** (`237,101` vs `161,939` req/s)
- **Tail latency (`/json`):** **-88.1%** p99 (`0.37ms` vs `3.11ms`), **-90.3%** p99.9 (`0.50ms` vs `5.15ms`)
- **Memory RSS (`/json`):** **-87.9%** (`40.1 MB` vs `330.8 MB`), **+465.1%** req/sec per MB
- **3m Soak (`/io`):** **+50.3%** achieved RPS (`200,008` vs `133,091`), **-89.5%** peak RSS (`45.0 MB` vs `429.8 MB`)
- **Cold start:** **-33.8%** HTTP (`12.07ms` vs `18.22ms`), **-19.3%** CLI (`2.09ms` vs `2.59ms`)

**Cons (Bun leads):**
- **`/json` raw throughput:** **-31.4%** (`470,553` vs `686,186` req/s)
- **`/compute` (CPU-bound) throughput:** **-59.1%** (`56,379` vs `137,870` req/s)
- **CPU efficiency (`/json`):** **+80.7%** more CPU µs/req (`16.97` vs `9.39` µs/req)
- **Soak p99 latency:** **+36.1%** higher (`2.94ms` vs `2.16ms`, though RHP has lower p99.9 at `3.92ms` vs `4.34ms`)

---

## Methodology & Metric Definitions

### 1. How RSS Is Aggregated Across Worker Processes

Both [run-benchmarks.sh](file:///home/yogesh/code/rhp-examples/benchmarks/scripts/run-benchmarks.sh#L67-L89) (`ps -eo comm=,rss=`) and [run-soak.sh](file:///home/yogesh/code/rhp-examples/benchmarks/scripts/run-soak.sh#L42-L77) (`/proc/<pid>/status` `VmRSS:`) **sum Resident Set Size across every matching process in the runtime's process tree** (master + all workers + reverse proxy where applicable):

| Runtime | Process Match Pattern (`comm`) | Process Model Aggregated |
| :--- | :--- | :--- |
| **RHP** (`start` mode) | `^rhp$` | Single OS process hosting `N` thread-per-core `LocalSet` worker threads (or `^rhp$\|^nginx$` in `fpm` mode) |
| **PHP-FPM** | `^php-fpm\|^nginx$` | `php-fpm` master + `N` static `php-fpm` worker processes (`pm = static`) + `nginx` master & worker processes |
| **Node.js** | `^node$` | Cluster primary process + `N` forked worker processes |
| **Bun** | `^bun$` | `N` independent `SO_REUSEPORT` worker processes |
| **Laravel (PHP-FPM)** | `^php-fpm\|^nginx$` | `php-fpm` master + `N` static `php-fpm` worker processes (`pm = static`) + `nginx` master & worker processes |
| **Laravel Octane (Swoole)** | `^php8\.3$\|^php$` | Swoole master + manager + `N` worker processes |
| **Laravel Octane (FrankenPHP)** | `^frankenphp$` | Single FrankenPHP / Caddy process hosting `N` persistent PHP worker threads |

*(Note: When `[telemetry] mode = "metrics"` is set in [rhp.toml](file:///home/yogesh/code/rhp-examples/benchmarks/rhp/rhp.toml), RHP also exposes `/metrics` with `rss_bytes`, `active_fibers`, `arena` resets/allocations, `requests`, and `latency_ms`.)*

### 2. CPU Utilization & CPU Time per Request

[proc_cpu.py](file:///home/yogesh/code/rhp-examples/benchmarks/scripts/proc_cpu.py) snapshots `/proc/<pid>/stat` (`utime + stime` ticks) across all processes matching the runtime's `comm` pattern immediately before and after each `oha` measurement window:

- **CPU %**: `(cpu_seconds / (wall_seconds * allocated_cores)) * 100` — percentage of the `taskset`-allocated server cores (`8` cores in `8c`, `1` core in `1c`) consumed by the entire server process tree.
- **CPU µs/req**: `(cpu_seconds * 1,000,000) / total_requests` — total user + kernel CPU microseconds spent per completed HTTP request.

### 3. PostgreSQL Connection Configuration

All database routes (`/db?queries=20`, `/app`) connect over TCP (`127.0.0.1:5432`, database `rhp_benchmark`, user `rhp_bench`, overridable via `DATABASE_URL` or `BENCH_DB_*`):

| Environment | `max_connections` | `shared_buffers` | Usage |
| :--- | ---: | ---: | :--- |
| **Local PostgreSQL 16.16** (`./benchmarks/db/setup.sh`) | `100` | `128MB` | Used for all published benchmark & soak runs |
| **Docker Compose** ([docker-compose.yml](file:///home/yogesh/code/rhp-examples/benchmarks/docker-compose.yml)) | `200` | `256MB` | Optional containerized setup with extra connection headroom |

**Per-runtime connection pooling** (budgeted to stay within `max_connections=100` in 8-worker mode):

| Runtime | Driver / Pool Configuration | Max Connections (8 Workers) | Max Connections (1 Worker) |
| :--- | :--- | ---: | ---: |
| **RHP** | `DB::select` persistent per-worker pool | Managed per worker | Managed per worker |
| **PHP-FPM** | `PDO::ATTR_PERSISTENT => true` (1 conn / FPM worker) | `8` | `1` |
| **Node.js** | `pg.Pool` `max = min(32, max(4, floor(64 / workers)))` / worker | `64` (`8 × 8`) | `32` |
| **Bun** | `postgres.js` `max = min(32, max(4, floor(64 / workers)))` / worker | `64` (`8 × 8`) | `32` |
| **Laravel (PHP-FPM / Swoole / FrankenPHP)** | `PDO::ATTR_PERSISTENT => true` (1 conn / worker) | `8` | `1` |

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
# Option A: Docker PostgreSQL 16 (pre-seeded, max_connections=200, shared_buffers=256MB)
docker compose -f benchmarks/docker-compose.yml up -d

# Option B: Local PostgreSQL (used for the published runs above)
./benchmarks/db/setup.sh
```

### 2. Run Benchmarks (Throughput, Latency, RSS, CPU % & CPU µs/req)
```bash
./benchmarks/scripts/run-benchmarks.sh --include-single-core
# Or target specific runtimes / profiles:
BENCH_PROFILES=8c BENCH_TARGETS="rhp php node bun laravel-fpm laravel-swoole laravel-frankenphp" ./benchmarks/scripts/run-benchmarks.sh
```

### 3. Cold-Start Measurements
```bash
python3 benchmarks/scripts/measure-cold-start.py 5
```

### 4. Sustained Soak & Memory-Stability Test
```bash
SOAK_DURATION=3m SOAK_ROUTE=/io ./benchmarks/scripts/run-soak.sh
```

### 5. Request-Isolation & Leak-Verification Test
```bash
python3 benchmarks/scripts/verify-isolation.py \
  rhp=http://127.0.0.1:8080 \
  php=http://127.0.0.1:8081 \
  node=http://127.0.0.1:8082 \
  bun=http://127.0.0.1:8083 \
  laravel-fpm=http://127.0.0.1:8084 \
  laravel-swoole=http://127.0.0.1:8085 \
  laravel-frankenphp=http://127.0.0.1:8086
```

---

## Planned Additions

- **Additional framework workloads**: Add a representative Symfony application benchmark alongside the existing Laravel (PHP-FPM, Octane Swoole, Octane FrankenPHP) benchmarks.
