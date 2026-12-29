#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BENCH_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

RHP_URL="${BENCH_RHP_URL:-http://127.0.0.1:8080}"
PHP_URL="${BENCH_PHP_URL:-http://127.0.0.1:8081}"
NODE_URL="${BENCH_NODE_URL:-http://127.0.0.1:8082}"
BUN_URL="${BENCH_BUN_URL:-http://127.0.0.1:8083}"
LARAVEL_FPM_URL="${BENCH_LARAVEL_FPM_URL:-http://127.0.0.1:8084}"
LARAVEL_SWOOLE_URL="${BENCH_LARAVEL_SWOOLE_URL:-http://127.0.0.1:8085}"
LARAVEL_FRANKENPHP_URL="${BENCH_LARAVEL_FRANKENPHP_URL:-http://127.0.0.1:8086}"

WARMUP_DURATION="${WARMUP_DURATION:-10s}"
MEASURE_DURATION="${MEASURE_DURATION:-30s}"
RUNS="${RUNS:-3}"
WARMUP_CONCURRENCY="${WARMUP_CONCURRENCY:-50}"
CONCURRENCY="${CONCURRENCY:-100}"
LOAD_CORES="${LOAD_CORES:-8-15}"

TARGETS="${BENCH_TARGETS:-rhp php node bun laravel-fpm laravel-swoole laravel-frankenphp}"
PROFILES="${BENCH_PROFILES:-8c}"
MANAGE_SERVERS="${BENCH_MANAGE_SERVERS:-1}"

for arg in "$@"; do
  case "${arg}" in
    --include-single-core)
      PROFILES="8c 1c"
      ;;
    --single-core-only)
      PROFILES="1c"
      ;;
    --help|-h)
      echo "Usage: $0 [--include-single-core | --single-core-only]"
      echo "Env: BENCH_TARGETS='rhp php node bun' BENCH_PROFILES='8c' BENCH_MANAGE_SERVERS=1"
      exit 0
      ;;
    *)
      echo "Unknown argument: ${arg}" >&2
      exit 1
      ;;
  esac
done

TIMESTAMP="$(date +%Y%m%d-%H%M%S)"
OUT_DIR="${BENCH_DIR}/results/${TIMESTAMP}"
mkdir -p "${OUT_DIR}"

ROUTES=(
  "json|/json"
  "compute|/compute"
  "db20|/db?queries=20"
  "io|/io"
  "app|/app"
)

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

measure_rss_mb() {
  local proc_pattern="$1"
  local rss_kb
  rss_kb=$(ps -eo comm=,rss= | awk -v pat="${proc_pattern}" '$1 ~ pat {sum+=$2} END {print sum+0}')
  awk -v kb="${rss_kb}" 'BEGIN {printf "%.2f", kb/1024}'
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
  local workers="$2"
  local cores="$3"
  local base_url="$4"
  local log_file="$5"

  local run_script="${BENCH_DIR}/${target}/run.sh"
  if [[ ! -x "${run_script}" ]]; then
    echo "Error: ${run_script} not found or not executable." >&2
    exit 1
  fi

  ACTIVE_TARGET="${target}"
  echo "  Starting ${target} (workers=${workers}, cores=${cores})..."
  set -m
  env BENCH_WORKERS="${workers}" BENCH_SERVER_CORES="${cores}" "${run_script}" > "${log_file}" 2>&1 &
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
    echo "Error: ${target} failed to become ready at ${base_url}/json. Log:" >&2
    cat "${log_file}" >&2 || true
    stop_active_server
    exit 1
  fi
}

run_target() {
  local profile_dir="$1"
  local target="$2"
  local base_url="$3"
  local proc_pattern="$4"
  local workers="$5"

  echo "============================================================"
  echo "Benchmarking ${target} (${base_url})"
  echo "Warmup: ${WARMUP_DURATION} @ c=${WARMUP_CONCURRENCY} | Measure: ${RUNS} x ${MEASURE_DURATION} @ c=${CONCURRENCY}"
  echo "============================================================"

  for entry in "${ROUTES[@]}"; do
    local slug="${entry%%|*}"
    local path="${entry#*|}"
    local url="${base_url}${path}"

    echo "--- [${target}] ${path} ---"
    echo "  Warmup (${WARMUP_DURATION})..."
    taskset -c "${LOAD_CORES}" oha --no-tui --output-format quiet -z "${WARMUP_DURATION}" -c "${WARMUP_CONCURRENCY}" "${url}" >/dev/null

    for run_idx in $(seq 1 "${RUNS}"); do
      local json_out="${profile_dir}/${target}_${slug}_run${run_idx}.json"
      local rss_out="${profile_dir}/${target}_${slug}_run${run_idx}.rss"
      local cpu_out="${profile_dir}/${target}_${slug}_run${run_idx}.cpu"

      local cpu_snap
      cpu_snap=$(python3 "${SCRIPT_DIR}/proc_cpu.py" snapshot "${proc_pattern}")
      IFS='|' read -r cpu_ticks0 cpu_ns0 _ <<< "${cpu_snap}"

      taskset -c "${LOAD_CORES}" oha --no-tui --output-format json -z "${MEASURE_DURATION}" -c "${CONCURRENCY}" "${url}" > "${json_out}" &
      local oha_pid=$!
      sleep 1
      measure_rss_mb "${proc_pattern}" > "${rss_out}"
      wait "${oha_pid}"

      local cpu_stats
      cpu_stats=$(python3 "${SCRIPT_DIR}/proc_cpu.py" compute "${proc_pattern}" "${cpu_ticks0}" "${cpu_ns0}" "${workers}" "${json_out}" "${cpu_out}")
      IFS='|' read -r cpu_pct cpu_us_req _ <<< "${cpu_stats}"

      local stats
      stats=$(python3 -c "
import json
d = json.load(open('${json_out}'))
m = d.get('metrics') or {}
lat = m.get('latency_ms') or {}
lp = d.get('latencyPercentiles') or {}
rps = float(m.get('requests_per_sec') or 0.0)
p99 = float(lat.get('p99') or 0.0)
p999 = float(lp.get('p99.9') or 0.0) * 1000.0
sc = d.get('statusCodeDistribution') or {}
non2xx = sum(int(v) for k, v in sc.items() if not str(k).startswith('2'))
errs = sum(int(v) for v in (d.get('errorDistribution') or {}).values())
print(f'{rps:.1f}|{p99:.2f}|{p999:.2f}|{non2xx}|{errs}')
")
      IFS='|' read -r rps p99 p999 non2xx errs <<< "${stats}"
      echo "  Run ${run_idx}/${RUNS}: ${rps} req/s | p99=${p99}ms | p99.9=${p999}ms | non2xx=${non2xx} | err=${errs} | RSS=$(cat "${rss_out}") MB | CPU=${cpu_pct}% (${cpu_us_req} us/req)"
    done
  done
}

for profile in ${PROFILES}; do
  case "${profile}" in
    8c)
      PROFILE_WORKERS="${BENCH_WORKERS_8C:-8}"
      PROFILE_CORES="${BENCH_SERVER_CORES_8C:-0-7}"
      PORT_OFFSET=0
      ;;
    1c)
      PROFILE_WORKERS="${BENCH_WORKERS_1C:-1}"
      PROFILE_CORES="${BENCH_SERVER_CORES_1C:-0}"
      PORT_OFFSET=10
      ;;
    *)
      echo "Unknown profile '${profile}' (expected: 8c | 1c)" >&2
      exit 1
      ;;
  esac

  PROFILE_DIR="${OUT_DIR}/${profile}"
  mkdir -p "${PROFILE_DIR}"
  echo ""
  echo "############################################################"
  echo "# Profile: ${profile} (workers=${PROFILE_WORKERS}, server_cores=${PROFILE_CORES}, load_cores=${LOAD_CORES})"
  echo "############################################################"

  for target in ${TARGETS}; do
    case "${target}" in
      rhp) target_port=$(( 8080 + PORT_OFFSET )); port_env="BENCH_RHP_PORT" ;;
      php) target_port=$(( 8081 + PORT_OFFSET )); port_env="BENCH_PHP_PORT" ;;
      node) target_port=$(( 8082 + PORT_OFFSET )); port_env="BENCH_NODE_PORT" ;;
      bun) target_port=$(( 8083 + PORT_OFFSET )); port_env="BENCH_BUN_PORT" ;;
      laravel-fpm) target_port=$(( 8084 + PORT_OFFSET )); port_env="BENCH_LARAVEL_FPM_PORT" ;;
      laravel-swoole) target_port=$(( 8085 + PORT_OFFSET )); port_env="BENCH_LARAVEL_SWOOLE_PORT" ;;
      laravel-frankenphp) target_port=$(( 8086 + PORT_OFFSET )); port_env="BENCH_LARAVEL_FRANKENPHP_PORT" ;;
      *) echo "Unknown target: ${target}" >&2; exit 1 ;;
    esac
    if [[ "${MANAGE_SERVERS}" == "1" ]]; then
      base_url="http://127.0.0.1:${target_port}"
      export "${port_env}=${target_port}"
    else
      base_url="$(target_url "${target}")"
    fi
    proc_pattern="$(target_proc_pattern "${target}")"

    if [[ "${MANAGE_SERVERS}" == "1" ]]; then
      start_target_server "${target}" "${PROFILE_WORKERS}" "${PROFILE_CORES}" "${base_url}" "${PROFILE_DIR}/${target}_server.log"
    else
      if ! curl --noproxy '*' -sf "${base_url}/json" >/dev/null; then
        echo "Error: ${target} server is not reachable at ${base_url}/json (BENCH_MANAGE_SERVERS=0)." >&2
        exit 1
      fi
    fi

    run_target "${PROFILE_DIR}" "${target}" "${base_url}" "${proc_pattern}" "${PROFILE_WORKERS}"

    if [[ "${MANAGE_SERVERS}" == "1" ]]; then
      stop_active_server
    fi
  done
done

if command -v hyperfine >/dev/null 2>&1; then
  echo "--- Measuring PHP CLI cold-start/bootstrap via hyperfine ---"
  hyperfine --warmup 3 --runs 20 --export-json "${OUT_DIR}/php_bootstrap.json" "php -r 'echo \"ok\";'" >/dev/null 2>&1 || true
fi

if [[ -x "${SCRIPT_DIR}/collect-metadata.sh" ]]; then
  BENCH_PROFILES="${PROFILES}" BENCH_TARGETS="${TARGETS}" WARMUP_DURATION="${WARMUP_DURATION}" MEASURE_DURATION="${MEASURE_DURATION}" RUNS="${RUNS}" WARMUP_CONCURRENCY="${WARMUP_CONCURRENCY}" CONCURRENCY="${CONCURRENCY}" LOAD_CORES="${LOAD_CORES}" "${SCRIPT_DIR}/collect-metadata.sh" "${OUT_DIR}" >/dev/null || true
fi

python3 "${SCRIPT_DIR}/summarize-results.py" "${OUT_DIR}" | tee "${OUT_DIR}/summary.md"
echo ""
echo "Results saved to: ${OUT_DIR}"
