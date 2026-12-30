#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-examples/booking}
dialect=${2:-sqlite}
policy=policy.json
[[ $dialect == sqlite ]] || policy=policy.$dialect.json
mkdir -p "$out/src"
generated=$(shiki run examples/schema -- generate "$dialect")
printf '%s\n' "${generated%%$'\n'*}" > "$out/$policy"
printf '%s\n' "${generated#*$'\n'}" > "$out/src/models.shiki"
shiki fmt "$out/src/models.shiki"
