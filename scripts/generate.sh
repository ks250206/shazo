#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/.."
out=${1:-examples/booking}
mkdir -p "$out/src"
generated=$(shiki run examples/schema -- generate)
printf '%s\n' "${generated%%$'\n'*}" > "$out/policy.json"
printf '%s\n' "${generated#*$'\n'}" > "$out/src/models.shiki"
shiki fmt "$out/src/models.shiki"
