#!/usr/bin/env bash
# Preflight: says whether this dev container is fit for the labs.
# Run from anywhere inside the dev container: bash workshop/preflight/preflight.sh
#
# Runs every script in checks/ in name order and prints one line per check:
#   PASS <check>: <message>
#   FAIL <check>: <message>
#   SKIP <check>: <message>
# Exits 0 when no check fails and 1 otherwise. README.md describes each check
# and how to add one.
#
# A check is a Bash script named <number>-<check>.sh. The last line it writes to
# standard output is its message. Its exit code is its result: 0 is PASS, 77 is
# SKIP (the check does not apply here), anything else is FAIL. What it writes to
# standard error goes to <details folder>/<check>.txt, where the details folder is
# $PREFLIGHT_DETAILS_DIR, or /tmp/workshop-preflight when that is not set.

set -u
here=$(cd "$(dirname "$0")" && pwd)
PREFLIGHT_REPO_ROOT=$(cd "$here/../.." && pwd)
export PREFLIGHT_REPO_ROOT

details_dir=${PREFLIGHT_DETAILS_DIR:-${TMPDIR:-/tmp}/workshop-preflight}
mkdir -p "$details_dir"

failed=0
for script in "$here"/checks/*.sh; do
  name=$(basename "$script" .sh)
  name=${name#*-}
  details="$details_dir/$name.txt"
  output=$(bash "$script" 2> "$details")
  status=$?
  message=$(printf '%s\n' "$output" | tail -n 1)
  case "$status" in
    0) echo "PASS $name: $message" ;;
    77) echo "SKIP $name: $message" ;;
    *)
      [ -s "$details" ] && message="$message. Details: $details"
      echo "FAIL $name: $message"
      failed=1
      ;;
  esac
done
exit "$failed"
