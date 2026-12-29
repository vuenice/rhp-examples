#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LARAVEL_DIR="$(cd "${SCRIPT_DIR}/../laravel" && pwd)"
PORT="${BENCH_LARAVEL_SWOOLE_PORT:-8085}"
HOST="${BENCH_LARAVEL_SWOOLE_HOST:-127.0.0.1}"
WORKERS="${BENCH_WORKERS:-${BENCH_LARAVEL_SWOOLE_WORKERS:-8}}"
SERVER_CORES="${BENCH_SERVER_CORES:-0-7}"

PHP_BIN="$(command -v php8.3 || command -v php || true)"
if [[ -z "${PHP_BIN}" ]]; then
  echo "Error: php8.3 not found." >&2
  exit 1
fi

export LD_LIBRARY_PATH="${LARAVEL_DIR}/ext/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"
export PHP_INI_SCAN_DIR="/etc/php/8.3/cli/conf.d:${LARAVEL_DIR}/ext/conf.d"

echo "Starting Laravel Octane (Swoole, workers=${WORKERS}, cores=${SERVER_CORES}) on ${HOST}:${PORT}..."
cd "${LARAVEL_DIR}"
exec taskset -c "${SERVER_CORES}" "${PHP_BIN}" \
  artisan octane:start \
  --server=swoole \
  --host="${HOST}" \
  --port="${PORT}" \
  --workers="${WORKERS}" \
  --task-workers=1 \
  --max-requests=10000000 \
  --no-interaction
