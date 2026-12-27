#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
WORKERS="${BENCH_WORKERS:-${BENCH_RHP_WORKERS:-8}}"
SERVER_CORES="${BENCH_SERVER_CORES:-0-7}"
NGINX_WORKERS="${BENCH_NGINX_WORKERS:-$(( WORKERS < 4 ? WORKERS : 4 ))}"
SOCK="/tmp/rhp-bench-rhp-fpm.sock"
NGINX_CONF="/tmp/rhp-bench-rhp-nginx.conf"

rm -f "${SOCK}"
sed -e "s|__RHP_DIR__|${SCRIPT_DIR}|g" -e "s|__NGINX_WORKERS__|${NGINX_WORKERS}|g" "${SCRIPT_DIR}/nginx-fpm.conf" > "${NGINX_CONF}"

echo "Starting rhp fpm (workers=${WORKERS}, cores=${SERVER_CORES}) + Nginx (workers=${NGINX_WORKERS}) on 127.0.0.1:8082..."
taskset -c "${SERVER_CORES}" rhp fpm --listen "unix:${SOCK}" --workers "${WORKERS}" &
RHP_FPM_PID=$!
trap 'kill "${RHP_FPM_PID}" 2>/dev/null || true; rm -f "${SOCK}"' EXIT

for _ in $(seq 1 20); do
  [[ -S "${SOCK}" ]] && break
  sleep 0.1
done
chmod 666 "${SOCK}" 2>/dev/null || true

exec taskset -c "${SERVER_CORES}" nginx -g "daemon off;" -c "${NGINX_CONF}"
