#!/usr/bin/env bash
# Prints a lane's retry or round limit from limits.yml.
# See workshop/escalation/README.md.
#
#   bash workshop/escalation/limit.sh <lane>
#
# Exit 0 with the limit on stdout. Exit 2 when the lane has no entry or its entry
# is not a whole number. LIMITS_FILE overrides the limits file.

set -u
here=$(cd "$(dirname "$0")" && pwd)
limits="${LIMITS_FILE:-$here/limits.yml}"

[ $# -eq 1 ] || { echo "usage: limit.sh <lane>" >&2; exit 2; }
lane=$1
[ -f "$limits" ] || { echo "limit.sh: no limits file at $limits" >&2; exit 2; }

# The entry is "<lane>: <number>", and may end in a comment.
value=$(tr -d '\r' < "$limits" | awk -v lane="$lane" '
  index($0, lane ":") == 1 {
    value = substr($0, length(lane) + 2)
    sub(/#.*/, "", value)
    gsub(/[[:space:]]/, "", value)
    print value
    exit
  }')

[ -n "$value" ] || { echo "limit.sh: no limit for the lane '$lane' in $limits" >&2; exit 2; }
case "$value" in
  *[!0-9]*) echo "limit.sh: the limit for '$lane' is '$value', not a whole number" >&2; exit 2 ;;
esac
echo "$value"
