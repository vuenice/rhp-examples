#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DB_NAME="${BENCH_DB_NAME:-rhp_benchmark}"
DB_USER="${BENCH_DB_USER:-rhp_bench}"
DB_PASS="${BENCH_DB_PASS:-rhp_bench}"
DB_HOST="${BENCH_DB_HOST:-127.0.0.1}"
DB_PORT="${BENCH_DB_PORT:-5432}"

run_as_postgres() {
  if psql -U postgres -c '\q' >/dev/null 2>&1; then
    psql -U postgres "$@"
  elif command -v sudo >/dev/null 2>&1; then
    sudo -u postgres psql "$@"
  else
    echo "Error: cannot connect as postgres user. Run this script with sudo or configure PGUSER." >&2
    exit 1
  fi
}

echo "Creating role '${DB_USER}' (if not exists)..."
run_as_postgres -v ON_ERROR_STOP=1 -c "DO \$\$ BEGIN
  IF NOT EXISTS (SELECT FROM pg_catalog.pg_roles WHERE rolname = '${DB_USER}') THEN
    CREATE ROLE ${DB_USER} WITH LOGIN PASSWORD '${DB_PASS}';
  END IF;
END \$\$;"

echo "Creating database '${DB_NAME}' (if not exists)..."
if ! run_as_postgres -tAc "SELECT 1 FROM pg_database WHERE datname='${DB_NAME}'" | grep -q 1; then
  run_as_postgres -v ON_ERROR_STOP=1 -c "CREATE DATABASE ${DB_NAME} OWNER ${DB_USER};"
fi

echo "Applying schema and seed data..."
PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 -f "${SCRIPT_DIR}/schema.sql"
PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" -v ON_ERROR_STOP=1 -f "${SCRIPT_DIR}/seed.sql"

COUNT=$(PGPASSWORD="${DB_PASS}" psql -h "${DB_HOST}" -p "${DB_PORT}" -U "${DB_USER}" -d "${DB_NAME}" -tAc "SELECT count(*) FROM world;")
echo "Done. Database '${DB_NAME}' ready with ${COUNT} rows in 'world'."
