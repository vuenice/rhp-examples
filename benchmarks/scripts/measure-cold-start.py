#!/usr/bin/env python3
"""Measure CLI one-shot cold-start (hyperfine) and HTTP server cold-start (spawn to first 200 OK)."""

import json
import os
import shutil
import signal
import statistics
import subprocess
import sys
import tempfile
import time
import urllib.error
import urllib.request


OPENER = urllib.request.build_opener(urllib.request.ProxyHandler({}))
BENCH_DIR = os.path.abspath(os.path.join(os.path.dirname(__file__), ".."))

TARGETS = [
    ("rhp", "RHP", 8180, "BENCH_RHP_PORT"),
    ("php", "PHP-FPM + Nginx", 8181, "BENCH_PHP_PORT"),
    ("node", "Node.js", 8182, "BENCH_NODE_PORT"),
    ("bun", "Bun", 8183, "BENCH_BUN_PORT"),
    ("laravel-fpm", "Laravel (PHP-FPM + Nginx)", 8184, "BENCH_LARAVEL_FPM_PORT"),
    ("laravel-swoole", "Laravel Octane (Swoole)", 8185, "BENCH_LARAVEL_SWOOLE_PORT"),
    ("laravel-frankenphp", "Laravel Octane (FrankenPHP)", 8186, "BENCH_LARAVEL_FRANKENPHP_PORT"),
]


def measure_cli_hyperfine() -> dict:
    if not shutil.which("hyperfine"):
        return {}

    with tempfile.NamedTemporaryFile("w", suffix=".rhp", delete=False) as tf:
        tf.write('print("ok");\n')
        rhp_script = tf.name

    cmds = {
        "rhp": f"rhp build --file {rhp_script}",
        "php": "php -r 'echo \"ok\";'",
        "node": "node -e 'console.log(\"ok\")'",
        "bun": "bun -e 'console.log(\"ok\")'",
    }

    results = {}
    try:
        for key, cmd in cmds.items():
            with tempfile.NamedTemporaryFile("r", suffix=".json", delete=False) as jf:
                json_path = jf.name
            try:
                subprocess.run(
                    [
                        "hyperfine",
                        "--warmup",
                        "3",
                        "--runs",
                        "15",
                        "--export-json",
                        json_path,
                        cmd,
                    ],
                    stdout=subprocess.DEVNULL,
                    stderr=subprocess.DEVNULL,
                    check=True,
                )
                with open(json_path, "r", encoding="utf-8") as f:
                    data = json.load(f)
                r = (data.get("results") or [{}])[0]
                # hyperfine v2 schema uses measurements[].time_wall_clock.value; v1 uses mean/median
                if "measurements" in r:
                    vals = [
                        float(m["time_wall_clock"]["value"]) * 1000.0
                        for m in r["measurements"]
                        if "time_wall_clock" in m
                    ]
                    results[key] = {
                        "median_ms": round(statistics.median(vals), 2),
                        "mean_ms": round(statistics.mean(vals), 2),
                        "min_ms": round(min(vals), 2),
                        "max_ms": round(max(vals), 2),
                    }
                elif "mean" in r:
                    results[key] = {
                        "median_ms": round(float(r.get("median", r["mean"])) * 1000.0, 2),
                        "mean_ms": round(float(r["mean"]) * 1000.0, 2),
                        "min_ms": round(float(r.get("min", r["mean"])) * 1000.0, 2),
                        "max_ms": round(float(r.get("max", r["mean"])) * 1000.0, 2),
                    }
            except Exception as exc:
                results[key] = {"error": str(exc)}
            finally:
                if os.path.exists(json_path):
                    os.unlink(json_path)
    finally:
        if os.path.exists(rhp_script):
            os.unlink(rhp_script)

    return results


def stop_proc_group(proc: subprocess.Popen, target: str) -> None:
    try:
        os.killpg(proc.pid, signal.SIGTERM)
    except ProcessLookupError:
        pass
    try:
        proc.wait(timeout=3)
    except subprocess.TimeoutExpired:
        try:
            os.killpg(proc.pid, signal.SIGKILL)
        except ProcessLookupError:
            pass
        proc.wait(timeout=2)

    subprocess.run(
        ["pkill", "-KILL", "-f", os.path.join(BENCH_DIR, target)],
        stdout=subprocess.DEVNULL,
        stderr=subprocess.DEVNULL,
    )
    if target == "rhp":
        subprocess.run(["rhp", "stop", "rhp-bench"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["rhp", "delete", "rhp-bench"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
    time.sleep(0.3)


def measure_http_cold_start(target: str, port: int, port_env: str, runs: int = 5) -> dict:
    run_sh = os.path.join(BENCH_DIR, target, "run.sh")
    url = f"http://127.0.0.1:{port}/json"

    if target == "rhp":
        subprocess.run(["rhp", "stop", "rhp-bench"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        subprocess.run(["rhp", "delete", "rhp-bench"], stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

    samples_ms = []
    for _ in range(runs):
        env = os.environ.copy()
        env["BENCH_WORKERS"] = "1"
        env["BENCH_SERVER_CORES"] = "0"
        env[port_env] = str(port)

        t0 = time.monotonic_ns()
        proc = subprocess.Popen(
            [run_sh],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.DEVNULL,
            env=env,
            preexec_fn=os.setsid,
        )
        ready_ms = None
        deadline = time.monotonic() + 15.0
        try:
            while time.monotonic() < deadline:
                if proc.poll() is not None:
                    break
                try:
                    with OPENER.open(url, timeout=0.5) as resp:
                        if resp.status == 200:
                            ready_ms = (time.monotonic_ns() - t0) / 1e6
                            break
                except (urllib.error.URLError, OSError):
                    time.sleep(0.002)
        finally:
            stop_proc_group(proc, target)

        if ready_ms is not None:
            samples_ms.append(ready_ms)

    if not samples_ms:
        return {"error": "server failed to respond"}

    return {
        "runs": len(samples_ms),
        "median_ms": round(statistics.median(samples_ms), 2),
        "mean_ms": round(statistics.mean(samples_ms), 2),
        "min_ms": round(min(samples_ms), 2),
        "max_ms": round(max(samples_ms), 2),
    }


def main() -> None:
    runs = int(sys.argv[1]) if len(sys.argv) > 1 else 5
    print("Measuring CLI cold-start (hyperfine)...")
    cli = measure_cli_hyperfine()

    print(f"Measuring HTTP server cold-start (spawn -> first 200 OK on /json, {runs} runs each)...")
    http = {}
    for key, label, port, port_env in TARGETS:
        print(f"  -> {label}...")
        http[key] = measure_http_cold_start(key, port, port_env, runs=runs)

    out = {"cli_cold_start_ms": cli, "http_cold_start_ms": http}
    print(json.dumps(out, indent=2))


if __name__ == "__main__":
    main()
