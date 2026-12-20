#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BENCH_DIR="$(cd "${SCRIPT_DIR}/.." && pwd)"

RHP_URL="${BENCH_RHP_URL:-http://127.0.0.1:8080}"
PHP_URL="${BENCH_PHP_URL:-http://127.0.0.1:8081}"

WARMUP_DURATION="${WARMUP_DURATION:-10s}"
MEASURE_DURATION="${MEASURE_DURATION:-30s}"
RUNS="${RUNS:-3}"
WARMUP_CONCURRENCY="${WARMUP_CONCURRENCY:-50}"
CONCURRENCY="${CONCURRENCY:-100}"
LOAD_CORES="${LOAD_CORES:-8-15}"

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

measure_rss_mb() {
  local proc_pattern="$1"
  local rss_kb
  rss_kb=$(ps -eo comm=,rss= | awk -v pat="${proc_pattern}" '$1 ~ pat {sum+=$2} END {print sum+0}')
  awk -v kb="${rss_kb}" 'BEGIN {printf "%.2f", kb/1024}'
}

run_target() {
  local target="$1"
  local base_url="$2"
  local proc_pattern="$3"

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
      local json_out="${OUT_DIR}/${target}_${slug}_run${run_idx}.json"
      local rss_out="${OUT_DIR}/${target}_${slug}_run${run_idx}.rss"

      # Run oha and sample RSS midway through the run
      taskset -c "${LOAD_CORES}" oha --no-tui --output-format json -z "${MEASURE_DURATION}" -c "${CONCURRENCY}" "${url}" > "${json_out}" &
      local oha_pid=$!
      sleep 1
      measure_rss_mb "${proc_pattern}" > "${rss_out}"
      wait "${oha_pid}"

      local rps p99
      rps=$(python3 -c "import json; d=json.load(open('${json_out}')); print(f\"{d['metrics']['requests_per_sec']:.1f}\")")
      p99=$(python3 -c "import json; d=json.load(open('${json_out}')); print(f\"{d['metrics']['latency_ms']['p99']:.2f}\")")
      echo "  Run ${run_idx}/${RUNS}: ${rps} req/s | p99=${p99}ms | RSS=$(cat "${rss_out}") MB"
    done
  done
}

# Verify both servers are reachable before benchmarking
for check in "RHP|${RHP_URL}/json" "PHP|${PHP_URL}/json"; do
  name="${check%%|*}"
  url="${check#*|}"
  if ! curl --noproxy '*' -sf "${url}" >/dev/null; then
    echo "Error: ${name} server is not reachable at ${url}. Start it first." >&2
    exit 1
  fi
done

run_target "rhp" "${RHP_URL}" "^rhp$"
run_target "php" "${PHP_URL}" "^php-fpm"

if command -v hyperfine >/dev/null 2>&1; then
  echo "--- Measuring PHP CLI cold-start/bootstrap via hyperfine ---"
  hyperfine --warmup 3 --runs 20 --export-json "${OUT_DIR}/php_bootstrap.json" "php -r 'echo \"ok\";'" >/dev/null 2>&1 || true
fi

python3 "${SCRIPT_DIR}/summarize-results.py" "${OUT_DIR}" | tee "${OUT_DIR}/summary.md"
echo ""
echo "Results saved to: ${OUT_DIR}"
