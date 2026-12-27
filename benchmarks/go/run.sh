#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
export BENCH_GO_PORT="${BENCH_GO_PORT:-8084}"
export BENCH_GO_HOST="${BENCH_GO_HOST:-127.0.0.1}"
WORKERS="${BENCH_WORKERS:-8}"
SERVER_CORES="${BENCH_SERVER_CORES:-0-7}"
export GOMAXPROCS="${WORKERS}"

export BENCH_DB_HOST="${BENCH_DB_HOST:-127.0.0.1}"
export BENCH_DB_PORT="${BENCH_DB_PORT:-5432}"
export BENCH_DB_NAME="${BENCH_DB_NAME:-rhp_benchmark}"
export BENCH_DB_USER="${BENCH_DB_USER:-rhp_bench}"
export BENCH_DB_PASS="${BENCH_DB_PASS:-rhp_bench}"

cd "${SCRIPT_DIR}"
export PATH="${HOME}/.local/bin:/usr/local/go/bin:${HOME}/go/bin:${PATH}"

BIN_PATH="${SCRIPT_DIR}/bin/bench-go"
mkdir -p "${SCRIPT_DIR}/bin"

if [[ ! -x "${BIN_PATH}" || "${SCRIPT_DIR}/main.go" -nt "${BIN_PATH}" || "${SCRIPT_DIR}/go.mod" -nt "${BIN_PATH}" ]]; then
  if ! command -v go >/dev/null 2>&1; then
    echo "Error: go is not installed and ${BIN_PATH} is missing or stale." >&2
    exit 1
  fi
  echo "Building Go benchmark binary..."
  go build -o "${BIN_PATH}" .
fi

exec taskset -c "${SERVER_CORES}" "${BIN_PATH}"
