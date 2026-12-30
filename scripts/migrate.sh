#!/usr/bin/env bash
set -euo pipefail
if [[ $# -lt 2 || $# -gt 3 || ! $2 =~ ^(pending|up)$ ]] ||
   [[ $# == 3 && ( $2 != up || ! $3 =~ ^[1-9][0-9]*$ ) ]]; then
  echo "usage: $0 SQLITE_FILE|postgresql://... pending|up [VERSION]" >&2
  exit 2
fi
db=$1
if [[ $db =~ ^postgres(ql)?:// ]]; then
  dialect=postgres
  client=(psql -X -q -A -t -v ON_ERROR_STOP=1 -d "$db")
else
  dialect=sqlite
  [[ $db = /* ]] || db="$PWD/$db"
  client=(sqlite3 -batch -bail -init /dev/null "$db")
fi
cd "$(dirname "$0")/.."
run() { "${client[@]}" <<< "$1"; }

if [[ $2 == up ]]; then
  if [[ $dialect == postgres ]]; then
    run "SET client_min_messages = warning; CREATE TABLE IF NOT EXISTS shazo_history(
      version BIGINT PRIMARY KEY, name TEXT NOT NULL, checksum TEXT NOT NULL,
      applied_at TIMESTAMPTZ NOT NULL DEFAULT now()
    );"
  else
    run 'CREATE TABLE IF NOT EXISTS shazo_history(
      version INTEGER PRIMARY KEY, name TEXT NOT NULL, checksum TEXT NOT NULL,
      applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
    );'
  fi
fi

history='[]'
if [[ $dialect == postgres ]]; then
  if [[ $(run "SELECT to_regclass('shazo_history') IS NOT NULL;") == t ]]; then
    history=$(run "SELECT coalesce(json_agg(json_build_object(
      'version', version, 'name', name, 'checksum', checksum) ORDER BY version), '[]') FROM shazo_history;")
  fi
elif [[ -f $db ]]; then
  if [[ $(run "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='shazo_history';") == 1 ]]; then
    history=$("${client[@]}" -json 'SELECT version, name, checksum FROM shazo_history ORDER BY version')
  fi
fi

if [[ $2 == pending ]]; then
  shiki run examples/schema -- pending "$dialect" "${history:-[]}"
else
  sql=$(shiki run examples/schema -- up "$dialect" "${history:-[]}" "${@:3}")
  run "$sql"
fi
