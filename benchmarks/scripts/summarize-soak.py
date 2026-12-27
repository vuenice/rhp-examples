#!/usr/bin/env python3
"""Summarize sustained soak test RSS CSV + oha JSON into Markdown tables and sparklines."""

import csv
import glob
import json
import os
import sys


SPARK_CHARS = "▁▂▃▄▅▆▇█"


def sparkline(values: list[float]) -> str:
    if not values:
        return ""
    lo = min(values)
    hi = max(values)
    if hi - lo < 0.01:
        return SPARK_CHARS[3] * min(len(values), 30)
    # Downsample to at most 30 points for readability
    step = max(1, len(values) // 30)
    sampled = values[::step][:30]
    out = []
    for v in sampled:
        idx = int((v - lo) / (hi - lo) * (len(SPARK_CHARS) - 1))
        out.append(SPARK_CHARS[max(0, min(len(SPARK_CHARS) - 1, idx))])
    return "".join(out)


def rss_at(samples: list[tuple[int, float]], target_sec: int) -> str:
    for elapsed, rss in samples:
        if elapsed >= target_sec:
            return f"{rss:.1f} MB"
    return "N/A"


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: summarize-soak.py <soak_results_dir>", file=sys.stderr)
        sys.exit(1)

    out_dir = sys.argv[1]
    csv_files = sorted(glob.glob(os.path.join(out_dir, "*_rss.csv")))
    if not csv_files:
        print(f"No *_rss.csv files found in {out_dir}", file=sys.stderr)
        sys.exit(1)

    print("# Sustained Soak & Memory-Stability Results")
    print("")
    print("| Runtime | Start RSS | 5m RSS | 15m RSS | 30m RSS | End RSS | Peak RSS | Net Growth | Achieved RPS | p99 (ms) | p99.9 (ms) | Error % | RSS Trend |")
    print("| :--- | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | ---: | :--- |")

    for cf in csv_files:
        target = os.path.basename(cf).replace("_rss.csv", "")
        samples: list[tuple[int, float]] = []
        with open(cf, "r", encoding="utf-8") as f:
            reader = csv.DictReader(f)
            for row in reader:
                samples.append((int(row["elapsed_s"]), float(row["total_rss_mb"])))

        if not samples:
            continue

        rss_vals = [r for _, r in samples]
        start_rss = rss_vals[0]
        end_rss = rss_vals[-1]
        peak_rss = max(rss_vals)
        growth_mb = end_rss - start_rss
        growth_pct = (growth_mb / start_rss * 100.0) if start_rss > 0 else 0.0

        oha_path = os.path.join(out_dir, f"{target}_oha.json")
        rps = p99 = p999 = err_pct = 0.0
        if os.path.isfile(oha_path):
            with open(oha_path, "r", encoding="utf-8") as f:
                od = json.load(f)
            m = od.get("metrics") or {}
            lat = m.get("latency_ms") or {}
            lp = od.get("latencyPercentiles") or {}
            rps = float(m.get("requests_per_sec") or 0.0)
            p99 = float(lat.get("p99") or 0.0)
            p999 = float(lp.get("p99.9") or 0.0) * 1000.0
            succ = float(m.get("success_rate") or 0.0) * 100.0
            err_pct = max(0.0, 100.0 - succ)

        print(
            f"| **{target}** | {start_rss:.1f} MB | {rss_at(samples, 300)} | "
            f"{rss_at(samples, 900)} | {rss_at(samples, 1800)} | {end_rss:.1f} MB | "
            f"{peak_rss:.1f} MB | {growth_mb:+.1f} MB ({growth_pct:+.1f}%) | "
            f"{rps:,.1f} | {p99:.2f} | {p999:.2f} | {err_pct:.2f}% | `{sparkline(rss_vals)}` |"
        )


if __name__ == "__main__":
    main()
