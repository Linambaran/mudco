#!/usr/bin/env bash
# Rebuilds a throwaway local Postgres database and runs the behaviour tests (roles, RLS, order flow, stock). Needs psql and a running Postgres.
# Usage: PGHOST=localhost PGUSER=postgres ./supabase/tests/run.sh      (the database "mudco_test" is dropped and recreated)
set -euo pipefail
cd "$(dirname "$0")/../.."
P="psql -q -v ON_ERROR_STOP=1"
$P -d postgres -c "drop database if exists mudco_test" -c "create database mudco_test" 2>&1 | grep -v NOTICE || true
$P -d mudco_test -f supabase/tests/local_stub.sql -f supabase/migrations/0001_schema.sql -f supabase/migrations/0002_security_and_rpc.sql -f supabase/seed.sql -f supabase/migrations/0005_owner_ingredient_stock.sql -f supabase/migrations/0006_table_hold_cancel.sql -f supabase/migrations/0007_resep_stok_otomatis.sql -f supabase/migrations/0008_jaga_ketersediaan.sql 2>&1 | grep -v "wal_level\|HINT" || true
$P -d mudco_test -f supabase/tests/behavior.sql 2>&1 | grep -v "INSERT\|UPDATE\|ALTER\|^DO$"
