#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${BENCH_RHP_PORT:-8080}"
HOST="${BENCH_RHP_HOST:-127.0.0.1}"

export BENCH_DB_HOST="${BENCH_DB_HOST:-127.0.0.1}"
export BENCH_DB_PORT="${BENCH_DB_PORT:-5432}"
export BENCH_DB_NAME="${BENCH_DB_NAME:-rhp_benchmark}"
export BENCH_DB_USER="${BENCH_DB_USER:-rhp_bench}"
export BENCH_DB_PASS="${BENCH_DB_PASS:-rhp_bench}"

cd "${SCRIPT_DIR}"
exec rhp build --server --file "${SCRIPT_DIR}/app.rhp" --host "${HOST}" --port "${PORT}"
