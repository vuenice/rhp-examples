#!/usr/bin/env python3
"""Summarize oha JSON + RSS + hyperfine benchmark results into Markdown tables."""

import glob
import json
import os
import statistics
import sys


ROUTES = [
    ("json", "/json"),
    ("compute", "/compute"),
    ("db20", "/db?queries=20"),
    ("io", "/io"),
    ("app", "/app"),
]

TARGETS = [
    ("rhp", "RHP", "**RHP (Cranelift JIT)**", "`0.0ms` (Persistent)", "`0.0ms` (Zero-GC)"),
    ("php", "PHP-FPM", "**PHP (PHP-FPM + OPcache)**", None, "Cyclic GC"),
    ("node", "Node.js", "**Node.js (Cluster)**", "Persistent", "V8 Mark-Sweep"),
    ("bun", "Bun", "**Bun (reusePort)**", "Persistent", "JSC GC"),
    ("laravel-fpm", "Laravel FPM", "**Laravel (PHP-FPM + OPcache)**", None, "Cyclic GC"),
    ("laravel-swoole", "Laravel Swoole", "**Laravel Octane (Swoole)**", "Persistent", "Cyclic GC"),
    ("laravel-frankenphp", "Laravel FrankenPHP", "**Laravel Octane (FrankenPHP)**", "Persistent", "Cyclic GC"),
]


def load_target_metrics(out_dir: str, target: str) -> dict:
    per_route = {}
    for slug, path in ROUTES:
        files = sorted(glob.glob(os.path.join(out_dir, f"{target}_{slug}_run*.json")))
        if not files:
            continue
        rps_vals = []
        p50_vals = []
        p95_vals = []
        p99_vals = []
        p999_vals = []
        rss_vals = []
        cpu_pct_vals = []
        cpu_us_vals = []
        succ_vals = []
        non2xx_vals = []
        err_vals = []
        for jf in files:
            with open(jf, "r", encoding="utf-8") as f:
                data = json.load(f)
            m = data.get("metrics") or {}
            lat = m.get("latency_ms") or {}
            lp = data.get("latencyPercentiles") or {}
            sc = data.get("statusCodeDistribution") or {}
            ed = data.get("errorDistribution") or {}

            rps_vals.append(float(m.get("requests_per_sec") or 0.0))
            succ_vals.append(float(m.get("success_rate") or 0.0) * 100.0)
            p50_vals.append(float(lat.get("p50") or 0.0))
            p95_vals.append(float(lat.get("p95") or 0.0))
            p99_vals.append(float(lat.get("p99") or 0.0))
            p999_vals.append(float(lp.get("p99.9") or 0.0) * 1000.0)
            non2xx_vals.append(sum(int(v) for k, v in sc.items() if not str(k).startswith("2")))
            err_vals.append(sum(int(v) for v in ed.values()))

            rf = jf[:-5] + ".rss"
            if os.path.isfile(rf):
                with open(rf, "r", encoding="utf-8") as rfh:
                    rss_vals.append(float(rfh.read().strip() or 0.0))

            cf = jf[:-5] + ".cpu"
            if os.path.isfile(cf):
                with open(cf, "r", encoding="utf-8") as cfh:
                    cdata = json.load(cfh)
                cpu_pct_vals.append(float(cdata.get("cpu_util_pct") or 0.0))
                cpu_us_vals.append(float(cdata.get("cpu_us_per_req") or 0.0))

        med_rps = statistics.median(rps_vals)
        med_rss = statistics.median(rss_vals) if rss_vals else 0.0
        med_cpu_pct = statistics.median(cpu_pct_vals) if cpu_pct_vals else None
        med_cpu_us = statistics.median(cpu_us_vals) if cpu_us_vals else None
        med_succ = statistics.median(succ_vals)
        rps_per_mb = (med_rps / med_rss) if med_rss > 0 else 0.0
        per_route[slug] = {
            "path": path,
            "rps": med_rps,
            "p50_ms": statistics.median(p50_vals),
            "p95_ms": statistics.median(p95_vals),
            "p99_ms": statistics.median(p99_vals),
            "p999_ms": statistics.median(p999_vals),
            "success_pct": med_succ,
            "error_pct": max(0.0, 100.0 - med_succ),
            "non2xx": int(statistics.median(non2xx_vals)),
            "errors": int(statistics.median(err_vals)),
            "rss_mb": med_rss,
            "rps_per_mb": rps_per_mb,
            "cpu_pct": med_cpu_pct,
            "cpu_us_per_req": med_cpu_us,
        }
    return per_route


def render_profile(profile_label: str, profile_dir: str, php_bootstrap: str) -> None:
    loaded = {}
    for key, short_label, _, _, _ in TARGETS:
        data = load_target_metrics(profile_dir, key)
        if data:
            loaded[key] = data

    if not loaded:
        return

    print(f"## Profile: {profile_label}")
    print("")
    print("### Per-Route Breakdown (Median across runs)")
    print("")
    print("| Route | Runtime | Throughput (Req/sec) | p50 (ms) | p95 (ms) | p99 (ms) | p99.9 (ms) | Non-2xx | Errors | Error % | Memory RSS (MB) | Req/sec per MB | CPU % | CPU us/req |")
    print("| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")

    for slug, path in ROUTES:
        for key, short_label, _, _, _ in TARGETS:
            data = loaded.get(key, {})
            if slug not in data:
                continue
            r = data[slug]
            cpu_pct_str = f"{r['cpu_pct']:.1f}%" if r.get("cpu_pct") is not None else "N/A"
            cpu_us_str = f"{r['cpu_us_per_req']:.2f}" if r.get("cpu_us_per_req") is not None else "N/A"
            print(
                f"| `{path}` | {short_label} | {r['rps']:,.1f} | {r['p50_ms']:.2f} | "
                f"{r['p95_ms']:.2f} | {r['p99_ms']:.2f} | {r['p999_ms']:.2f} | "
                f"{r['non2xx']:,} | {r['errors']:,} | {r['error_pct']:.2f}% | "
                f"{r['rss_mb']:.1f} | {r['rps_per_mb']:,.1f} | {cpu_pct_str} | {cpu_us_str} |"
            )

    print("")
    print("### Summary Table (for `PerformanceBenchmarks.astro`)")
    print("")
    print("| Runtime / Environment | Bootstrap Time | Throughput (`/json` Req/sec) | DB QPS (`N=20`) | p95 (`/json`) | p99 (`/json`) | p99.9 (`/json`) | Error % (`/json`) | GC Pause Time | Memory (RSS) | Req/sec per MB | CPU % (`/json`) | CPU us/req (`/json`) |")
    print("| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | :--- | ---: | ---: | ---: | ---: |")

    for key, _, full_label, boot, gc in TARGETS:
        if key not in loaded:
            continue
        data = loaded[key]
        boot_str = php_bootstrap if key == "php" else boot
        j = data.get("json", {})
        d = data.get("db20", {})
        rps_str = f"{j['rps']:,.1f}" if j else "N/A"
        qps_str = f"{d['rps'] * 20:,.1f}" if d else "N/A"
        p95_str = f"{j['p95_ms']:.2f}ms" if j else "N/A"
        p99_str = f"{j['p99_ms']:.2f}ms" if j else "N/A"
        p999_str = f"{j['p999_ms']:.2f}ms" if j else "N/A"
        err_str = f"{j['error_pct']:.2f}%" if j else "N/A"
        rss_str = f"{j['rss_mb']:.1f} MB" if j else "N/A"
        eff_str = f"{j['rps_per_mb']:,.1f}" if j else "N/A"
        cpu_pct_str = f"{j['cpu_pct']:.1f}%" if j.get("cpu_pct") is not None else "N/A"
        cpu_us_str = f"{j['cpu_us_per_req']:.2f}" if j.get("cpu_us_per_req") is not None else "N/A"
        print(f"| {full_label} | {boot_str} | {rps_str} | {qps_str} | {p95_str} | {p99_str} | {p999_str} | {err_str} | {gc} | {rss_str} | {eff_str} | {cpu_pct_str} | {cpu_us_str} |")
    print("")


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: summarize-results.py <results_dir>", file=sys.stderr)
        sys.exit(1)

    out_dir = sys.argv[1]

    php_bootstrap = "N/A"
    hf_path = os.path.join(out_dir, "php_bootstrap.json")
    if os.path.isfile(hf_path):
        with open(hf_path, "r", encoding="utf-8") as f:
            hf = json.load(f)
        res = hf.get("results", [])
        if res:
            r0 = res[0]
            if "measurements" in r0:
                vals = [
                    float(m["time_wall_clock"]["value"]) * 1000.0
                    for m in r0["measurements"]
                    if "time_wall_clock" in m
                ]
                mean_ms = statistics.mean(vals) if vals else 0.0
            else:
                mean_ms = float(r0.get("mean", 0.0)) * 1000.0
            php_bootstrap = f"{mean_ms:.1f}ms (CLI)"

    print("# Benchmark Results")
    print("")
    print("> **Environment:** `oha`, `taskset`-pinned CPU cores")
    print("")

    profile_dirs = []
    for p, label in [("8c", "8 Workers / 8 Cores (`taskset -c 0-7`)"), ("1c", "1 Worker / 1 Core (`taskset -c 0`)")]:
        cand = os.path.join(out_dir, p)
        if os.path.isdir(cand):
            profile_dirs.append((label, cand))

    if profile_dirs:
        for label, pdir in profile_dirs:
            render_profile(label, pdir, php_bootstrap)
    else:
        render_profile("Default", out_dir, php_bootstrap)

    meta_path = os.path.join(out_dir, "metadata.json")
    if os.path.isfile(meta_path):
        with open(meta_path, "r", encoding="utf-8") as f:
            meta = json.load(f)
        hw = meta.get("hardware") or {}
        os_info = meta.get("os") or {}
        rt = meta.get("runtimes") or {}
        cfg = meta.get("benchmark_config") or {}
        db = meta.get("database") or {}
        pools = db.get("pool_settings") or {}
        print("## Reproducibility & Environment Metadata")
        print("")
        print(f"- **Timestamp (UTC):** `{meta.get('generated_at_utc', 'N/A')}`")
        print(f"- **Hardware:** `{hw.get('cpu_model', 'N/A')}` ({hw.get('logical_cpus', 'N/A')} logical CPUs, {hw.get('ram_gib', 'N/A')} GiB RAM, governor=`{hw.get('cpu_governor', 'N/A')}`)")
        print(f"- **OS / Kernel:** `{os_info.get('pretty_name', 'N/A')}` (kernel `{os_info.get('kernel', 'N/A')}`, `{os_info.get('arch', 'N/A')}`)")
        print(f"- **Load Generator (`oha`):** `{rt.get('oha', 'N/A')}` | flags: `{cfg.get('oha_flags', 'N/A')}` | warmup=`{cfg.get('warmup_duration', 'N/A')}` @ c={cfg.get('warmup_concurrency', 'N/A')} | measure=`{cfg.get('runs', 'N/A')}x {cfg.get('measure_duration', 'N/A')}` @ c={cfg.get('concurrency', 'N/A')} | load_cores=`{cfg.get('load_cores', 'N/A')}`")
        print(f"- **Runtimes:** RHP=`{rt.get('rhp', 'N/A')}`, PHP=`{rt.get('php', 'N/A')}`, Nginx=`{rt.get('nginx', 'N/A')}`, Node=`{rt.get('node', 'N/A')}`, Bun=`{rt.get('bun', 'N/A')}`")
        print(f"- **PostgreSQL:** version=`{db.get('server_version', 'N/A')}`, transport=`{db.get('transport', 'N/A')}` (`{db.get('host', 'N/A')}:{db.get('port', 'N/A')}`), `max_connections={db.get('max_connections', 'N/A')}`, `shared_buffers={db.get('shared_buffers', 'N/A')}`")
        print(f"- **DB Pools:** PHP=`{pools.get('php', 'N/A')}` | Node=`{pools.get('node', 'N/A')}` | Bun=`{pools.get('bun', 'N/A')}` | RHP=`{pools.get('rhp', 'N/A')}`")
        print("")


if __name__ == "__main__":
    main()
