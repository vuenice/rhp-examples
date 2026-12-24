#!/usr/bin/env python3
"""Summarize oha JSON + RSS + hyperfine benchmark results into Markdown tables."""

import glob
import json
import os
import statistics
import sys


import utils.transport
import utils.session
ROUTES = [
    ("json", "/json"),
    ("compute", "/compute"),
    ("db20", "/db?queries=20"),
    ("io", "/io"),
    ("app", "/app"),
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
        rss_vals = []
        succ_vals = []
        for jf in files:
            with open(jf, "r", encoding="utf-8") as f:
                data = json.load(f)
            m = data.get("metrics", {})
            lat = m.get("latency_ms", {})
            rps_vals.append(float(m.get("requests_per_sec", 0.0)))
            succ_vals.append(float(m.get("success_rate", 0.0)) * 100.0)
            p50_vals.append(float(lat.get("p50", 0.0)))
            p95_vals.append(float(lat.get("p95", 0.0)))
            p99_vals.append(float(lat.get("p99", 0.0)))

            rf = jf[:-5] + ".rss"
            if os.path.isfile(rf):
                with open(rf, "r", encoding="utf-8") as rfh:
                    rss_vals.append(float(rfh.read().strip() or 0.0))

        med_rps = statistics.median(rps_vals)
        med_rss = statistics.median(rss_vals) if rss_vals else 0.0
        rps_per_mb = (med_rps / med_rss) if med_rss > 0 else 0.0
        per_route[slug] = {
            "path": path,
            "rps": med_rps,
            "p50_ms": statistics.median(p50_vals),
            "p95_ms": statistics.median(p95_vals),
            "p99_ms": statistics.median(p99_vals),
            "success_pct": statistics.median(succ_vals),
            "rss_mb": med_rss,
            "rps_per_mb": rps_per_mb,
        }
    return per_route


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: summarize-results.py <results_dir>", file=sys.stderr)
        sys.exit(1)

    out_dir = sys.argv[1]
    rhp = load_target_metrics(out_dir, "rhp")
    php = load_target_metrics(out_dir, "php")

    php_bootstrap = "N/A"
    hf_path = os.path.join(out_dir, "php_bootstrap.json")
    if os.path.isfile(hf_path):
        with open(hf_path, "r", encoding="utf-8") as f:
            hf = json.load(f)
        res = hf.get("results", [])
        if res:
            mean_ms = float(res[0].get("mean", 0.0)) * 1000.0
            php_bootstrap = f"{mean_ms:.1f}ms (CLI)"

    print("# RHP vs. PHP 8.x Benchmark Results")
    print("")
    print("> **Environment:** i7-13700H, 15 GiB RAM, Ubuntu/Linux (`oha`, `taskset` pinned)")
    print("")
    print("## Per-Route Breakdown (Median across runs)")
    print("")
    print("| Route | Runtime | Throughput (Req/sec) | p50 (ms) | p95 (ms) | p99 (ms) | Memory RSS (MB) | Req/sec per MB | Success |")
    print("| :--- | :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: |")

    for slug, path in ROUTES:
        for label, data in [("RHP", rhp), ("PHP-FPM", php)]:
            if slug not in data:
                continue
            r = data[slug]
            print(
                f"| `{path}` | {label} | {r['rps']:,.1f} | {r['p50_ms']:.2f} | "
                f"{r['p95_ms']:.2f} | {r['p99_ms']:.2f} | {r['rss_mb']:.1f} | "
                f"{r['rps_per_mb']:,.1f} | {r['success_pct']:.1f}% |"
            )

    print("")
    print("## Summary Table (for `PerformanceBenchmarks.astro`)")
    print("")
    print("| Runtime / Environment | Bootstrap Time | Throughput (`/json` Req/sec) | DB QPS (`N=20`) | p99 Latency (`/json`) | GC Pause Time | Memory (RSS) | Req/sec per MB |")
    print("| :--- | :--- | ---: | ---: | ---: | :--- | ---: | ---: |")

    for label, boot, gc, data in [
        ("**RHP (Cranelift JIT)**", "`0.0ms` (Persistent)", "`0.0ms` (Zero-GC)", rhp),
        ("**PHP (PHP-FPM + OPcache)**", php_bootstrap, "Cyclic GC", php),
    ]:
        j = data.get("json", {})
        d = data.get("db20", {})
        rps_str = f"{j['rps']:,.1f}" if j else "N/A"
        qps_str = f"{d['rps'] * 20:,.1f}" if d else "N/A"
        p99_str = f"{j['p99_ms']:.2f}ms" if j else "N/A"
        rss_str = f"{j['rss_mb']:.1f} MB" if j else "N/A"
        eff_str = f"{j['rps_per_mb']:,.1f}" if j else "N/A"
        print(f"| {label} | {boot} | {rps_str} | {qps_str} | {p99_str} | {gc} | {rss_str} | {eff_str} |")


if __name__ == "__main__":
    main()
