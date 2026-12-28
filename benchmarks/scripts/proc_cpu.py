#!/usr/bin/env python3
"""Measure aggregate CPU ticks and compute CPU utilization & CPU time per request."""

import json
import os
import re
import sys
import time


def read_proc_cpu_ticks(pattern: re.Pattern[str]) -> tuple[int, int]:
    """Return (total_utime_plus_stime_ticks, matching_process_count) across /proc."""
    total_ticks = 0
    proc_count = 0
    for entry in os.listdir("/proc"):
        if not entry.isdigit():
            continue
        stat_path = f"/proc/{entry}/stat"
        comm_path = f"/proc/{entry}/comm"
        try:
            with open(comm_path, "r", encoding="utf-8", errors="ignore") as cf:
                comm = cf.read().strip()
            if not pattern.search(comm):
                continue
            with open(stat_path, "r", encoding="utf-8", errors="ignore") as sf:
                stat_line = sf.read()
        except OSError:
            continue

        rparen = stat_line.rfind(")")
        if rparen == -1:
            continue
        fields = stat_line[rparen + 2 :].split()
        # Field 14 (utime) -> index 11 after ')', field 15 (stime) -> index 12
        if len(fields) <= 12:
            continue
        utime = int(fields[11])
        stime = int(fields[12])
        total_ticks += utime + stime
        proc_count += 1
    return total_ticks, proc_count


def main() -> None:
    if len(sys.argv) < 2:
        print("Usage: proc_cpu.py snapshot <regex> | compute <regex> <start_ticks> <start_ns> <cores> <oha_json> [out_json]", file=sys.stderr)
        sys.exit(1)

    cmd = sys.argv[1]
    pattern = re.compile(sys.argv[2])

    if cmd == "snapshot":
        ticks, procs = read_proc_cpu_ticks(pattern)
        now_ns = time.monotonic_ns()
        print(f"{ticks}|{now_ns}|{procs}")
        return

    if cmd == "compute":
        start_ticks = int(sys.argv[3])
        start_ns = int(sys.argv[4])
        cores = int(sys.argv[5])
        oha_json_path = sys.argv[6]
        out_json_path = sys.argv[7] if len(sys.argv) > 7 else None

        end_ticks, end_procs = read_proc_cpu_ticks(pattern)
        end_ns = time.monotonic_ns()

        clk_tck = os.sysconf("SC_CLK_TCK")
        wall_sec = max(1e-9, (end_ns - start_ns) / 1e9)
        cpu_ticks = max(0, end_ticks - start_ticks)
        cpu_sec = cpu_ticks / float(clk_tck)
        cpu_cores_used = cpu_sec / wall_sec
        cpu_util_pct = (cpu_cores_used / max(1, cores)) * 100.0

        total_reqs = 0
        try:
            with open(oha_json_path, "r", encoding="utf-8") as f:
                oha = json.load(f)
            sc = oha.get("statusCodeDistribution") or {}
            total_reqs = sum(int(v) for v in sc.values())
            if total_reqs <= 0:
                s = oha.get("summary") or {}
                total_reqs = int(float(s.get("requestsPerSec") or 0.0) * float(s.get("total") or 0.0))
        except Exception:
            total_reqs = 0

        cpu_us_per_req = (cpu_sec * 1_000_000.0 / total_reqs) if total_reqs > 0 else 0.0

        payload = {
            "cpu_seconds": round(cpu_sec, 6),
            "wall_seconds": round(wall_sec, 6),
            "allocated_cores": cores,
            "cpu_cores_used": round(cpu_cores_used, 4),
            "cpu_util_pct": round(cpu_util_pct, 2),
            "total_requests": total_reqs,
            "cpu_us_per_req": round(cpu_us_per_req, 3),
            "proc_count": end_procs,
        }
        if out_json_path:
            with open(out_json_path, "w", encoding="utf-8") as out:
                json.dump(payload, out, indent=2)
        print(f"{cpu_util_pct:.1f}|{cpu_us_per_req:.2f}|{cpu_sec:.2f}")
        return

    print(f"Unknown command: {cmd}", file=sys.stderr)
    sys.exit(1)


if __name__ == "__main__":
    main()
