#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT
shiki --version
sqlite3 --version
for pkg in . examples/schema examples/booking; do
  shiki fmt --check "$pkg"
  shiki check "$pkg"
  shiki lint "$pkg"
done
shiki test
scripts/generate.sh "$tmp"
diff -u examples/booking/src/models.shiki "$tmp/src/models.shiki"
diff -u examples/booking/policy.json "$tmp/policy.json"

expect() {
  local expected=$1 actual
  shift
  actual=$("$@")
  if [[ $expected != "$actual" ]]; then
    printf 'expected <%s>, got <%s>\n' "$expected" "$actual" >&2
    exit 1
  fi
}

db=$tmp/app.sqlite3
expect 1 scripts/migrate.sh "$db" up 1
sqlite3 -bail "$db" "INSERT INTO equipment VALUES (1, 'scale'); INSERT INTO bookings VALUES (10, 1, 90);"
expect '2 add booking note' scripts/migrate.sh "$db" pending
expect 1 scripts/migrate.sh "$db" up
expect 0 scripts/migrate.sh "$db" up
expect 2 sqlite3 "$db" 'SELECT count(*) FROM shazo_history'
expect '10|1|90|1' sqlite3 "$db" 'SELECT id, equipment_id, starts_at, note IS NULL FROM bookings'

shiki check examples/booking --locked --policy "$tmp/policy.json"
shiki run examples/booking --locked --policy "$tmp/policy.json" | diff -u examples/booking/expected.txt -
expect '10,21,22,23,25' sqlite3 "$db" 'SELECT group_concat(id) FROM (SELECT id FROM bookings ORDER BY id)'

# A conflicting table fails the second DDL statement. The first table and
# the history entry must both be absent after SQLite closes the transaction.
bad=$tmp/conflict.sqlite3
sqlite3 "$bad" 'CREATE TABLE bookings(dummy TEXT)'
if scripts/migrate.sh "$bad" up >"$tmp/out" 2>"$tmp/error"; then
  echo "expected DDL failure" >&2
  exit 1
fi
grep -q 'already exists' "$tmp/error" || { cat "$tmp/error" >&2; exit 1; }
expect 0 sqlite3 "$bad" "SELECT count(*) FROM sqlite_master WHERE name='equipment'"
expect 0 sqlite3 "$bad" 'SELECT count(*) FROM shazo_history'
echo "SQLite integration OK"
