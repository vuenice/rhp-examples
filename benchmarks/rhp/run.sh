#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${BENCH_RHP_PORT:-8080}"
HOST="${BENCH_RHP_HOST:-127.0.0.1}"
MODE="${BENCH_RHP_MODE:-start}"
WORKERS="${BENCH_WORKERS:-${BENCH_RHP_WORKERS:-8}}"
SERVER_CORES="${BENCH_SERVER_CORES:-0-7}"

export BENCH_WORKERS="${WORKERS}"
export BENCH_RHP_WORKERS="${WORKERS}"
export TOKIO_WORKER_THREADS="${WORKERS}"

export BENCH_DB_HOST="${BENCH_DB_HOST:-127.0.0.1}"
export BENCH_DB_PORT="${BENCH_DB_PORT:-5432}"
export BENCH_DB_NAME="${BENCH_DB_NAME:-rhp_benchmark}"
export BENCH_DB_USER="${BENCH_DB_USER:-rhp_bench}"
export BENCH_DB_PASS="${BENCH_DB_PASS:-rhp_bench}"

cd "${SCRIPT_DIR}"

case "${MODE}" in
  start)
    rhp delete rhp-bench >/dev/null 2>&1 || true
    exec taskset -c "${SERVER_CORES}" rhp start rhp-bench --file "${SCRIPT_DIR}/app.rhp" --host "${HOST}" --port "${PORT}"
    ;;
  fpm)
    exec "${SCRIPT_DIR}/run-fpm.sh"
    ;;
  build)
    exec taskset -c "${SERVER_CORES}" rhp build --server --file "${SCRIPT_DIR}/app.rhp" --host "${HOST}" --port "${PORT}"
    ;;
  *)
    echo "Unknown BENCH_RHP_MODE='${MODE}' (expected: start | fpm | build)" >&2
    exit 1
    ;;
esac
