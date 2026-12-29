#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
LARAVEL_DIR="$(cd "${SCRIPT_DIR}/../laravel" && pwd)"
PORT="${BENCH_LARAVEL_FPM_PORT:-8084}"
HOST="${BENCH_LARAVEL_FPM_HOST:-127.0.0.1}"
WORKERS="${BENCH_WORKERS:-${BENCH_LARAVEL_FPM_WORKERS:-8}}"
SERVER_CORES="${BENCH_SERVER_CORES:-0-7}"
NGINX_WORKERS="${BENCH_NGINX_WORKERS:-$(( WORKERS < 4 ? WORKERS : 4 ))}"

PHP_FPM_BIN="$(command -v php-fpm8.3 || command -v php-fpm || true)"
NGINX_BIN="$(command -v nginx || true)"

if [[ -z "${PHP_FPM_BIN}" || -z "${NGINX_BIN}" ]]; then
  echo "Error: php-fpm and nginx are required for laravel-fpm." >&2
  exit 1
fi

export LD_LIBRARY_PATH="${LARAVEL_DIR}/ext/lib${LD_LIBRARY_PATH:+:${LD_LIBRARY_PATH}}"

rm -f /tmp/rhp-bench-laravel-fpm.sock
FPM_CONF="/tmp/rhp-bench-laravel-fpm.conf"
NGINX_CONF="/tmp/rhp-bench-laravel-nginx.conf"
sed "s|__PHP_WORKERS__|${WORKERS}|g" "${SCRIPT_DIR}/php-fpm.conf" > "${FPM_CONF}"
sed -e "s|__LARAVEL_PUBLIC_DIR__|${LARAVEL_DIR}/public|g" \
    -e "s|__NGINX_WORKERS__|${NGINX_WORKERS}|g" \
    -e "s|__LARAVEL_FPM_PORT__|${PORT}|g" \
    "${SCRIPT_DIR}/nginx.conf" > "${NGINX_CONF}"

echo "Starting Laravel PHP-FPM (${PHP_FPM_BIN}, workers=${WORKERS}, cores=${SERVER_CORES}) + Nginx (workers=${NGINX_WORKERS}) on ${HOST}:${PORT}..."
taskset -c "${SERVER_CORES}" "${PHP_FPM_BIN}" \
  -d "extension=${LARAVEL_DIR}/ext/mbstring.so" \
  -d "extension=${LARAVEL_DIR}/ext/xml.so" \
  -d "extension=${LARAVEL_DIR}/ext/dom.so" \
  -d "extension=${LARAVEL_DIR}/ext/curl.so" \
  -y "${FPM_CONF}" &
FPM_PID=$!
trap 'kill "${FPM_PID}" 2>/dev/null || true' EXIT
exec taskset -c "${SERVER_CORES}" "${NGINX_BIN}" -g "daemon off;" -c "${NGINX_CONF}"
