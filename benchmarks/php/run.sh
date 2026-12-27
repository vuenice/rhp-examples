#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PORT="${BENCH_PHP_PORT:-8081}"
HOST="${BENCH_PHP_HOST:-127.0.0.1}"
WORKERS="${BENCH_WORKERS:-${BENCH_PHP_WORKERS:-8}}"
SERVER_CORES="${BENCH_SERVER_CORES:-0-7}"
NGINX_WORKERS="${BENCH_NGINX_WORKERS:-$(( WORKERS < 4 ? WORKERS : 4 ))}"

export BENCH_DB_HOST="${BENCH_DB_HOST:-127.0.0.1}"
export BENCH_DB_PORT="${BENCH_DB_PORT:-5432}"
export BENCH_DB_NAME="${BENCH_DB_NAME:-rhp_benchmark}"
export BENCH_DB_USER="${BENCH_DB_USER:-rhp_bench}"
export BENCH_DB_PASS="${BENCH_DB_PASS:-rhp_bench}"

PHP_FPM_BIN="$(command -v php-fpm8.5 || command -v php-fpm8.4 || command -v php-fpm8.3 || command -v php-fpm || true)"
NGINX_BIN="$(command -v nginx || true)"

if [[ -n "${PHP_FPM_BIN}" && -n "${NGINX_BIN}" ]]; then
  rm -f /tmp/rhp-bench-php-fpm.sock
  FPM_CONF="/tmp/rhp-bench-php-fpm.conf"
  NGINX_CONF="/tmp/rhp-bench-nginx.conf"
  sed "s|__PHP_WORKERS__|${WORKERS}|g" "${SCRIPT_DIR}/php-fpm.conf" > "${FPM_CONF}"
  sed -e "s|__PHP_PUBLIC_DIR__|${SCRIPT_DIR}/public|g" -e "s|__NGINX_WORKERS__|${NGINX_WORKERS}|g" -e "s|__PHP_PORT__|${PORT}|g" "${SCRIPT_DIR}/nginx.conf" > "${NGINX_CONF}"
  echo "Starting PHP-FPM (${PHP_FPM_BIN}, workers=${WORKERS}, cores=${SERVER_CORES}) + Nginx (workers=${NGINX_WORKERS}) on ${HOST}:${PORT}..."
  taskset -c "${SERVER_CORES}" "${PHP_FPM_BIN}" -y "${FPM_CONF}" &
  FPM_PID=$!
  trap 'kill "${FPM_PID}" 2>/dev/null || true' EXIT
  exec taskset -c "${SERVER_CORES}" "${NGINX_BIN}" -g "daemon off;" -c "${NGINX_CONF}"
else
  echo "WARNING: php-fpm and/or nginx not found. Falling back to single-threaded 'php -S' (not suitable for final benchmarks)." >&2
  exec taskset -c "${SERVER_CORES}" php -d opcache.enable=1 -d opcache.enable_cli=1 -S "${HOST}:${PORT}" "${SCRIPT_DIR}/public/index.php"
fi
