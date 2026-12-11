#!/usr/bin/env bash
# Says whether an optional lane is on in workshop/config.yml, or in the file WORKSHOP_CONFIG
# names. The lane checks in checks/ run it first and skip when their lane is off.
#
#   bash workshop/preflight/lane-on.sh <azure|playwright-mcp|hosted-review>
#
# Exits 0 when the lane is on, and 1 when it is off or the file does not exist.

set -u
lane=${1:?usage: lane-on.sh <lane>}
config=${WORKSHOP_CONFIG:-$(cd "$(dirname "$0")/.." && pwd)/config.yml}
[ -f "$config" ] || exit 1
tr -d '\r' < "$config" | awk -v lane="$lane" '
  /^[^ #]/ { inside = ($0 ~ /^lanes:/); next }
  inside && $1 == lane ":" && $2 == "true" { on = 1 }
  END { exit !on }'
