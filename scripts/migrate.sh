#!/usr/bin/env bash
set -euo pipefail
if [[ $# -lt 2 || $# -gt 3 || ! $2 =~ ^(pending|up)$ ]] ||
   [[ $# == 3 && ( $2 != up || ! $3 =~ ^[1-9][0-9]*$ ) ]]; then
  echo "usage: $0 DATABASE pending|up [VERSION]" >&2
  exit 2
fi
db=$1
[[ $db = /* ]] || db="$PWD/$db"
cd "$(dirname "$0")/.."
sqlite=(sqlite3 -batch -bail -init /dev/null "$db")
history='[]'
if [[ $2 == up ]]; then
  "${sqlite[@]}" 'CREATE TABLE IF NOT EXISTS shazo_history(
    version INTEGER PRIMARY KEY, name TEXT NOT NULL, checksum TEXT NOT NULL,
    applied_at TEXT NOT NULL DEFAULT CURRENT_TIMESTAMP
  )'
fi
if [[ -f $db ]]; then
  has_history=$("${sqlite[@]}" "SELECT count(*) FROM sqlite_master WHERE type='table' AND name='shazo_history'")
  if [[ $has_history == 1 ]]; then
    history=$("${sqlite[@]}" -json 'SELECT version, name, checksum FROM shazo_history ORDER BY version')
  fi
fi
if [[ $2 == pending ]]; then
  shiki run examples/schema -- pending "${history:-[]}"
else
  sql=$(shiki run examples/schema -- up "${history:-[]}" "${@:3}")
  "${sqlite[@]}" <<< "$sql"
fi
