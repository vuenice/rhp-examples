#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export BENCH_BUN_PORT="${BENCH_BUN_PORT:-8083}"
export BENCH_BUN_HOST="${BENCH_BUN_HOST:-127.0.0.1}"
export BENCH_WORKERS="${BENCH_WORKERS:-8}"
SERVER_CORES="${BENCH_SERVER_CORES:-0-7}"

export BENCH_DB_HOST="${BENCH_DB_HOST:-127.0.0.1}"
export BENCH_DB_PORT="${BENCH_DB_PORT:-5432}"
export BENCH_DB_NAME="${BENCH_DB_NAME:-rhp_benchmark}"
export BENCH_DB_USER="${BENCH_DB_USER:-rhp_bench}"
export BENCH_DB_PASS="${BENCH_DB_PASS:-rhp_bench}"

cd "${SCRIPT_DIR}"

if ! command -v bun >/dev/null 2>&1; then
  echo "Error: bun is not installed." >&2
  exit 1
fi

if [[ ! -d "${SCRIPT_DIR}/node_modules" ]]; then
  echo "Installing Bun dependencies..."
  bun install
fi

exec taskset -c "${SERVER_CORES}" bun run "${SCRIPT_DIR}/server.ts"
