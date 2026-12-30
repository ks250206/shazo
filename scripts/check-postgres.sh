#!/usr/bin/env bash
# Run the booking example against a disposable PostgreSQL database.
# The connection must match server() in examples/schema/src/main.shiki.
set -euo pipefail
cd "$(dirname "$0")/.."
: "${SHAZO_PG_PASSWORD:?set the password of the shazo role}"
export PGPASSWORD=$SHAZO_PG_PASSWORD
url=postgresql://shazo@127.0.0.1:5432/shazo
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
sql() { psql -X -q -A -t -v ON_ERROR_STOP=1 -d "$url" -c "$1"; }

expect() {
  local expected=$1 actual
  shift
  actual=$("$@")
  if [[ $expected != "$actual" ]]; then
    printf 'expected <%s>, got <%s>\n' "$expected" "$actual" >&2
    exit 1
  fi
}

# Never touch a database that already holds something.
if [[ $(sql "SELECT count(*) FROM pg_class c JOIN pg_namespace n ON n.oid = c.relnamespace
    WHERE n.nspname NOT LIKE 'pg\_%' AND n.nspname <> 'information_schema'") != 0 ]]; then
  echo "expected an empty database" >&2
  exit 1
fi

scripts/generate.sh "$tmp" postgres
diff -u examples/booking/src/models.shiki "$tmp/src/models.shiki"
diff -u examples/booking/policy.postgres.json "$tmp/policy.postgres.json"

expect $'1 create equipment and bookings\n2 add booking note' scripts/migrate.sh "$url" pending
expect 1 scripts/migrate.sh "$url" up 1
sql "INSERT INTO equipment VALUES (1, 'scale'); INSERT INTO bookings VALUES (10, 1, 90);"
expect '2 add booking note' scripts/migrate.sh "$url" pending
expect 1 scripts/migrate.sh "$url" up
expect 0 scripts/migrate.sh "$url" up
expect 2 sql 'SELECT count(*) FROM shazo_history'
expect '10|1|90|t' sql 'SELECT id, equipment_id, starts_at, note IS NULL FROM bookings'

shiki check examples/booking --locked --policy "$tmp/policy.postgres.json"
shiki run examples/booking --locked --policy "$tmp/policy.postgres.json" | diff -u examples/booking/expected.txt -
expect '10,21,22,23,25' sql "SELECT string_agg(id::text, ',' ORDER BY id) FROM bookings"

# The second DDL statement fails in this schema, so the first must roll back.
sql 'CREATE SCHEMA conflict; CREATE TABLE conflict.bookings(dummy TEXT)'
if PGOPTIONS='-c search_path=conflict' scripts/migrate.sh "$url" up >"$tmp/out" 2>"$tmp/error"; then
  echo "expected DDL failure" >&2
  exit 1
fi
grep -q 'already exists' "$tmp/error" || { cat "$tmp/error" >&2; exit 1; }
expect t sql "SELECT to_regclass('conflict.equipment') IS NULL"
expect 0 sql 'SELECT count(*) FROM conflict.shazo_history'
echo "PostgreSQL integration OK"
