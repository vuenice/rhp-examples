#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BENCH_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

TARGETS="${BENCH_TARGETS:-rhp php node bun laravel-fpm laravel-swoole laravel-frankenphp}"
SOAK_ROUTE="${SOAK_ROUTE:-/io}"
SOAK_DURATION="${SOAK_DURATION:-30m}"
SOAK_RPS="${SOAK_RPS:-0}"
SOAK_CONCURRENCY="${SOAK_CONCURRENCY:-100}"
SAMPLE_INTERVAL_SEC="${SAMPLE_INTERVAL_SEC:-5}"
CALIBRATE_DURATION="${CALIBRATE_DURATION:-5s}"
CALIBRATE_PCT="${CALIBRATE_PCT:-70}"

WORKERS="${BENCH_WORKERS:-8}"
SERVER_CORES="${BENCH_SERVER_CORES:-0-7}"
LOAD_CORES="${LOAD_CORES:-8-15}"
MANAGE_SERVERS="${BENCH_MANAGE_SERVERS:-1}"

RHP_URL="${BENCH_RHP_URL:-http://127.0.0.1:8080}"
PHP_URL="${BENCH_PHP_URL:-http://127.0.0.1:8081}"
NODE_URL="${BENCH_NODE_URL:-http://127.0.0.1:8082}"
BUN_URL="${BENCH_BUN_URL:-http://127.0.0.1:8083}"
LARAVEL_FPM_URL="${BENCH_LARAVEL_FPM_URL:-http://127.0.0.1:8084}"
LARAVEL_SWOOLE_URL="${BENCH_LARAVEL_SWOOLE_URL:-http://127.0.0.1:8085}"
LARAVEL_FRANKENPHP_URL="${BENCH_LARAVEL_FRANKENPHP_URL:-http://127.0.0.1:8086}"

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR="${BENCH_DIR}/results/soak-${TIMESTAMP}"
mkdir -p "${OUT_DIR}"

target_url() {
  case "$1" in
    rhp) echo "${RHP_URL}" ;;
    php) echo "${PHP_URL}" ;;
    node) echo "${NODE_URL}" ;;
    bun) echo "${BUN_URL}" ;;
    laravel-fpm) echo "${LARAVEL_FPM_URL}" ;;
    laravel-swoole) echo "${LARAVEL_SWOOLE_URL}" ;;
    laravel-frankenphp) echo "${LARAVEL_FRANKENPHP_URL}" ;;
    *) echo "Unknown target: $1" >&2; exit 1 ;;
  esac
}

target_proc_pattern() {
  case "$1" in
    rhp)
      if [[ "${BENCH_RHP_MODE:-start}" == "fpm" ]]; then
        echo "^rhp$|^nginx$"
      else
        echo "^rhp$"
      fi
      ;;
    php) echo "^php-fpm|^nginx$" ;;
    node) echo "^node$" ;;
    bun) echo "^bun$" ;;
    laravel-fpm) echo "^php-fpm|^nginx$" ;;
    laravel-swoole) echo "^php8\.3$|^php$" ;;
    laravel-frankenphp) echo "^frankenphp$" ;;
    *) echo "Unknown target: $1" >&2; exit 1 ;;
  esac
}

sample_proc_vmrss_mb() {
  local proc_pattern="$1"
  local total_kb=0
  local count=0
  local pid comm rss_kb
  for pid_dir in /proc/[0-9]*; do
    pid="${pid_dir##*/}"
    [[ -r "${pid_dir}/comm" && -r "${pid_dir}/status" ]] || continue
    read -r comm < "${pid_dir}/comm" 2>/dev/null || continue
    if [[ "${comm}" =~ ${proc_pattern} ]]; then
      rss_kb=$(awk '/^VmRSS:/ {print $2; exit}' "${pid_dir}/status" 2>/dev/null || echo 0)
      if [[ -n "${rss_kb}" && "${rss_kb}" -gt 0 ]]; then
        total_kb=$(( total_kb + rss_kb ))
        count=$(( count + 1 ))
      fi
    fi
  done
  awk -v kb="${total_kb}" -v c="${count}" 'BEGIN {printf "%.2f,%d", kb/1024, c}'
}

ACTIVE_SERVER_PID=""
ACTIVE_TARGET=""

stop_active_server() {
  if [[ -n "${ACTIVE_SERVER_PID}" ]]; then
    local pgrp="${ACTIVE_SERVER_PID}"
    kill -TERM -"${pgrp}" 2>/dev/null || kill -TERM "${pgrp}" 2>/dev/null || true
    for _ in $(seq 1 20); do
      if ! kill -0 "${pgrp}" 2>/dev/null; then
        break
      fi
      sleep 0.1
    done
    kill -KILL -"${pgrp}" 2>/dev/null || kill -KILL "${pgrp}" 2>/dev/null || true
    wait "${pgrp}" 2>/dev/null || true
    ACTIVE_SERVER_PID=""
  fi
  if [[ -n "${ACTIVE_TARGET}" ]]; then
    pkill -KILL -f "${BENCH_DIR}/${ACTIVE_TARGET}/" 2>/dev/null || true
  fi
  if [[ "${ACTIVE_TARGET}" == "rhp" ]]; then
    rhp stop rhp-bench >/dev/null 2>&1 || true
    rhp delete rhp-bench >/dev/null 2>&1 || true
  fi
  ACTIVE_TARGET=""
  sleep 0.5
}

trap stop_active_server EXIT

start_target_server() {
  local target="$1"
  local base_url="$2"
  local log_file="$3"
  local run_script="${BENCH_DIR}/${target}/run.sh"

  ACTIVE_TARGET="${target}"
  echo "  Starting ${target} (workers=${WORKERS}, cores=${SERVER_CORES})..."
  set -m
  env BENCH_WORKERS="${WORKERS}" BENCH_SERVER_CORES="${SERVER_CORES}" "${run_script}" > "${log_file}" 2>&1 &
  ACTIVE_SERVER_PID=$!
  set +m

  local ready=0
  for _ in $(seq 1 60); do
    if curl --noproxy '*' -sf "${base_url}/json" >/dev/null 2>&1; then
      ready=1
      break
    fi
    if ! kill -0 "${ACTIVE_SERVER_PID}" 2>/dev/null; then
      break
    fi
    sleep 0.25
  done

  if [[ "${ready}" -ne 1 ]]; then
    echo "Error: ${target} failed to become ready at ${base_url}/json" >&2
    cat "${log_file}" >&2 || true
    stop_active_server
    exit 1
  fi
}

for target in ${TARGETS}; do
  base_url="$(target_url "${target}")"
  proc_pattern="$(target_proc_pattern "${target}")"

  if [[ "${MANAGE_SERVERS}" == "1" ]]; then
    start_target_server "${target}" "${base_url}" "${OUT_DIR}/${target}_server.log"
  elif ! curl --noproxy '*' -sf "${base_url}/json" >/dev/null; then
    echo "Error: ${target} is not reachable at ${base_url}/json" >&2
    exit 1
  fi

  url="${base_url}${SOAK_ROUTE}"
  target_rps="${SOAK_RPS}"
  if [[ "${target_rps}" -le 0 ]]; then
    echo "  [${target}] Calibrating ${CALIBRATE_PCT}% capacity on ${SOAK_ROUTE} (${CALIBRATE_DURATION})..."
    cal_json="${OUT_DIR}/${target}_calibrate.json"
    taskset -c "${LOAD_CORES}" oha --no-tui --output-format json -z "${CALIBRATE_DURATION}" -c "${SOAK_CONCURRENCY}" "${url}" > "${cal_json}"
    target_rps=$(python3 -c "
import json
d = json.load(open('${cal_json}'))
rps = float((d.get('metrics') or {}).get('requests_per_sec') or 100.0)
print(max(1, int(rps * ${CALIBRATE_PCT} / 100.0)))
")
  fi

  csv_out="${OUT_DIR}/${target}_rss.csv"
  oha_out="${OUT_DIR}/${target}_oha.json"
  echo "elapsed_s,total_rss_mb,worker_count" > "${csv_out}"

  echo "============================================================"
  echo "Soak test: ${target} | ${url} | duration=${SOAK_DURATION} | rate=${target_rps} req/s | sample=${SAMPLE_INTERVAL_SEC}s"
  echo "============================================================"

  start_ts=$(date +%s)
  echo "0,$(sample_proc_vmrss_mb "${proc_pattern}")" >> "${csv_out}"

  taskset -c "${LOAD_CORES}" oha --no-tui --output-format json -z "${SOAK_DURATION}" -c "${SOAK_CONCURRENCY}" -q "${target_rps}" "${url}" > "${oha_out}" &
  oha_pid=$!

  while kill -0 "${oha_pid}" 2>/dev/null; do
    sleep "${SAMPLE_INTERVAL_SEC}"
    if ! kill -0 "${oha_pid}" 2>/dev/null; then
      break
    fi
    now_ts=$(date +%s)
    elapsed=$(( now_ts - start_ts ))
    sample=$(sample_proc_vmrss_mb "${proc_pattern}")
    echo "${elapsed},${sample}" >> "${csv_out}"
  done
  wait "${oha_pid}"

  end_ts=$(date +%s)
  echo "$(( end_ts - start_ts )),$(sample_proc_vmrss_mb "${proc_pattern}")" >> "${csv_out}"

  if [[ "${MANAGE_SERVERS}" == "1" ]]; then
    stop_active_server
  fi
done

if [[ -x "${SCRIPT_DIR}/collect-metadata.sh" ]]; then
  BENCH_TARGETS="${TARGETS}" LOAD_CORES="${LOAD_CORES}" "${SCRIPT_DIR}/collect-metadata.sh" "${OUT_DIR}" >/dev/null || true
fi

python3 "${SCRIPT_DIR}/summarize-soak.py" "${OUT_DIR}" | tee "${OUT_DIR}/soak-summary.md"
echo ""
echo "Soak results saved to: ${OUT_DIR}"
