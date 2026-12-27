#!/usr/bin/env bash
set -euo pipefail

OUT_DIR="${1:-.}"
mkdir -p "${OUT_DIR}"
META_OUT="${OUT_DIR}/metadata.json"
export PATH="${HOME}/.local/bin:/usr/local/go/bin:${HOME}/go/bin:${PATH}"

python3 - "${META_OUT}" <<'PY'
import json
import os
import platform
import shutil
import subprocess
import sys
from datetime import datetime, timezone

out_path = sys.argv[1]


def run_cmd(cmd: list[str]) -> str:
    try:
        res = subprocess.run(cmd, capture_output=True, text=True, timeout=3)
        out = (res.stdout or res.stderr or "").strip()
        return out.splitlines()[0] if out else "N/A"
    except Exception:
        return "N/A"


def read_first(path: str, default: str = "N/A") -> str:
    try:
        with open(path, "r", encoding="utf-8") as f:
            return f.read().strip()
    except Exception:
        return default


def cpu_model() -> str:
    try:
        with open("/proc/cpuinfo", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("model name"):
                    return line.split(":", 1)[1].strip()
    except Exception:
        pass
    return platform.processor() or "unknown"


def mem_gib() -> float:
    try:
        with open("/proc/meminfo", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("MemTotal:"):
                    kb = int(line.split()[1])
                    return round(kb / (1024 * 1024), 2)
    except Exception:
        pass
    return 0.0


def os_pretty() -> str:
    try:
        with open("/etc/os-release", "r", encoding="utf-8") as f:
            for line in f:
                if line.startswith("PRETTY_NAME="):
                    return line.split("=", 1)[1].strip().strip('"')
    except Exception:
        pass
    return platform.platform()


db_host = os.environ.get("BENCH_DB_HOST", "127.0.0.1")
db_port = os.environ.get("BENCH_DB_PORT", "5432")
db_name = os.environ.get("BENCH_DB_NAME", "rhp_benchmark")
db_user = os.environ.get("BENCH_DB_USER", "rhp_bench")
db_pass = os.environ.get("BENCH_DB_PASS", "rhp_bench")
db_transport = "unix_socket" if db_host.startswith("/") else "tcp"


def query_pg(sql: str) -> str:
    if not shutil.which("psql"):
        return "N/A (psql not found)"
    env = os.environ.copy()
    env["PGPASSWORD"] = db_pass
    try:
        res = subprocess.run(
            ["psql", "-h", db_host, "-p", db_port, "-U", db_user, "-d", db_name, "-tAc", sql],
            capture_output=True,
            text=True,
            timeout=3,
            env=env,
        )
        if res.returncode == 0:
            return res.stdout.strip() or "N/A"
    except Exception:
        pass
    return "unreachable"


php_fpm_bin = shutil.which("php-fpm8.5") or shutil.which("php-fpm8.4") or shutil.which("php-fpm8.3") or shutil.which("php-fpm")

meta = {
    "generated_at_utc": datetime.now(timezone.utc).isoformat(),
    "hardware": {
        "cpu_model": cpu_model(),
        "logical_cpus": os.cpu_count(),
        "ram_gib": mem_gib(),
        "cpu_governor": read_first("/sys/devices/system/cpu/cpu0/cpufreq/scaling_governor"),
    },
    "os": {
        "pretty_name": os_pretty(),
        "kernel": platform.release(),
        "arch": platform.machine(),
    },
    "runtimes": {
        "rhp": run_cmd(["rhp", "--version"]) if shutil.which("rhp") else "N/A",
        "php": run_cmd(["php", "-v"]) if shutil.which("php") else "N/A",
        "php_fpm": run_cmd([php_fpm_bin, "-v"]) if php_fpm_bin else "N/A",
        "nginx": run_cmd(["nginx", "-v"]) if shutil.which("nginx") else "N/A",
        "node": run_cmd(["node", "-v"]) if shutil.which("node") else "N/A",
        "bun": run_cmd(["bun", "--version"]) if shutil.which("bun") else "N/A",
        "go": run_cmd(["go", "version"]) if shutil.which("go") else "N/A (prebuilt binary)",
        "oha": run_cmd(["oha", "--version"]) if shutil.which("oha") else "N/A",
    },
    "benchmark_config": {
        "profiles": os.environ.get("BENCH_PROFILES", "8c"),
        "targets": os.environ.get("BENCH_TARGETS", "rhp php node bun go"),
        "warmup_duration": os.environ.get("WARMUP_DURATION", "10s"),
        "measure_duration": os.environ.get("MEASURE_DURATION", "30s"),
        "runs": int(os.environ.get("RUNS", "3")),
        "warmup_concurrency": int(os.environ.get("WARMUP_CONCURRENCY", "50")),
        "concurrency": int(os.environ.get("CONCURRENCY", "100")),
        "load_cores": os.environ.get("LOAD_CORES", "8-15"),
        "oha_flags": "--no-tui --output-format json -z <duration> -c <concurrency>",
    },
    "database": {
        "transport": db_transport,
        "host": db_host,
        "port": db_port,
        "database": db_name,
        "server_version": query_pg("SHOW server_version;"),
        "max_connections": query_pg("SHOW max_connections;"),
        "shared_buffers": query_pg("SHOW shared_buffers;"),
        "pool_settings": {
            "php": "PDO::ATTR_PERSISTENT=true (1 conn/FPM worker)",
            "node": "pg.Pool max=min(32, max(4, floor(64/workers))) per worker",
            "bun": "postgres.js max=min(32, max(4, floor(64/workers))) per worker",
            "go": "pgxpool max_conns=32 (or BENCH_DB_POOL_MAX)",
            "rhp": "DB::select persistent worker pool",
        },
    },
}

with open(out_path, "w", encoding="utf-8") as f:
    json.dump(meta, f, indent=2)
print(f"Metadata written to {out_path}")
PY
