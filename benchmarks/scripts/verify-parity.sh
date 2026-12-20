#!/usr/bin/env bash
set -euo pipefail

RHP_URL="${1:-http://127.0.0.1:8080}"
PHP_URL="${2:-http://127.0.0.1:8081}"

ROUTES=(
  "/json"
  "/compute"
  "/db?queries=1"
  "/db?queries=20"
  "/io"
  "/app"
)

check_target() {
  local name="$1"
  local base_url="$2"
  echo "=== Verifying ${name} (${base_url}) ==="
  for route in "${ROUTES[@]}"; do
    local resp
    local code
    resp=$(curl -sS -w "\n%{http_code}" "${base_url}${route}")
    code=$(echo "${resp}" | tail -n1)
    body=$(echo "${resp}" | sed '$d')
    if [[ "${code}" != "200" ]]; then
      echo "FAIL: ${name} ${route} returned HTTP ${code}" >&2
      echo "${body}" >&2
      exit 1
    fi
    if ! echo "${body}" | python3 -c "import sys,json; d=json.load(sys.stdin); assert d.get('status')=='ok', d" 2>/dev/null; then
      echo "FAIL: ${name} ${route} did not return valid JSON with status=='ok'" >&2
      echo "${body}" >&2
      exit 1
    fi
    echo "  OK  ${route} (HTTP 200)"
  done
}

check_target "RHP" "${RHP_URL}"
check_target "PHP" "${PHP_URL}"

echo "=== Comparing /compute determinism between RHP and PHP ==="
RHP_COMPUTE=$(curl -sS "${RHP_URL}/compute")
PHP_COMPUTE=$(curl -sS "${PHP_URL}/compute")
python3 -c "
import sys, json
r = json.loads(sys.argv[1])
p = json.loads(sys.argv[2])
assert r['processed'] == p['processed'], (r, p)
assert r['matched'] == p['matched'], (r, p)
assert r['checksum'] == p['checksum'], (r, p)
assert r['top'] == p['top'], (r, p)
print('  OK  /compute outputs match identically:', r)
" "${RHP_COMPUTE}" "${PHP_COMPUTE}"

echo "All parity checks passed!"
