#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LARAVEL_DIR="$(cd "${SCRIPT_DIR}/../laravel" && pwd)"
PORT="${BENCH_LARAVEL_FRANKENPHP_PORT:-8086}"
HOST="${BENCH_LARAVEL_FRANKENPHP_HOST:-127.0.0.1}"
WORKERS="${BENCH_WORKERS:-${BENCH_LARAVEL_FRANKENPHP_WORKERS:-8}}"
SERVER_CORES="${BENCH_SERVER_CORES:-0-7}"
ADMIN_PORT="${BENCH_LARAVEL_FRANKENPHP_ADMIN_PORT:-2019}"

if [[ ! -x "${LARAVEL_DIR}/frankenphp" ]]; then
  echo "Error: ${LARAVEL_DIR}/frankenphp binary not found." >&2
  exit 1
fi

export PHP_INI_SCAN_DIR="${LARAVEL_DIR}/ext/frankenphp-conf.d"
export OCTANE_FRANKENPHP_BIN="${LARAVEL_DIR}/frankenphp"

echo "Starting Laravel Octane (FrankenPHP, workers=${WORKERS}, cores=${SERVER_CORES}) on ${HOST}:${PORT}..."
cd "${LARAVEL_DIR}"
exec taskset -c "${SERVER_CORES}" "${LARAVEL_DIR}/frankenphp" php-cli \
  artisan octane:start \
  --server=frankenphp \
  --host="${HOST}" \
  --port="${PORT}" \
  --admin-port="${ADMIN_PORT}" \
  --workers="${WORKERS}" \
  --max-requests=10000000 \
  --no-interaction
