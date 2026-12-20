# RHP vs. PHP 8.x Benchmark Results

> **Environment:** i7-13700H, 15 GiB RAM, Ubuntu/Linux (`oha`, `taskset` pinned)

## Per-Route Breakdown (Median across runs)

| Route | Runtime | Throughput (Req/sec) | p50 (ms) | p95 (ms) | p99 (ms) | Memory RSS (MB) | Req/sec per MB | Success |
| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |
| `/json` | RHP | 1,057.8 | 95.27 | 103.64 | 111.82 | 16.9 | 62.7 | 100.0% |
| `/json` | PHP-FPM | 99,457.4 | 0.98 | 1.40 | 1.70 | 348.4 | 285.5 | 100.0% |
| `/compute` | RHP | 779.5 | 126.77 | 136.17 | 161.20 | 17.0 | 45.8 | 100.0% |
| `/compute` | PHP-FPM | 45,220.4 | 2.19 | 2.50 | 2.68 | 349.2 | 129.5 | 100.0% |
| `/db?queries=20` | RHP | 458.6 | 219.61 | 222.65 | 1191.68 | 17.4 | 26.3 | 100.0% |
| `/db?queries=20` | PHP-FPM | 7,314.3 | 13.69 | 14.70 | 15.23 | 379.1 | 19.3 | 100.0% |
| `/io` | RHP | 1,070.0 | 93.44 | 101.77 | 104.85 | 17.5 | 61.0 | 100.0% |
| `/io` | PHP-FPM | 40,925.1 | 2.42 | 2.78 | 3.19 | 379.9 | 107.7 | 100.0% |
| `/app` | RHP | 907.6 | 108.90 | 118.02 | 143.67 | 17.7 | 51.4 | 100.0% |
| `/app` | PHP-FPM | 16,122.0 | 6.17 | 6.67 | 7.16 | 379.9 | 42.4 | 100.0% |

## Summary Table (for `PerformanceBenchmarks.astro`)

| Runtime / Environment | Bootstrap Time | Throughput (`/json` Req/sec) | DB QPS (`N=20`) | p99 Latency (`/json`) | GC Pause Time | Memory (RSS) | Req/sec per MB |
| :--- | :--- | ---: | ---: | ---: | :--- | ---: | ---: |
| **RHP (Cranelift JIT)** | `0.0ms` (Persistent) | 1,057.8 | 9,172.0 | 111.82ms | `0.0ms` (Zero-GC) | 16.9 MB | 62.7 |
| **PHP (PHP-FPM + OPcache)** | 0.0ms (CLI) | 99,457.4 | 146,285.3 | 1.70ms | Cyclic GC | 348.4 MB | 285.5 |
