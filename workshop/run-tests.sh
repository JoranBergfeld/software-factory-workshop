#!/usr/bin/env bash
# Runs every test under workshop/: each *.sh file directly in a tests/ folder.
# Run from anywhere: bash workshop/run-tests.sh [bash|pwsh]
# Each test file runs once per shell: with WORKSHOP_SHELL=bash, which drives the
# bash scripts, and with WORKSHOP_SHELL=pwsh, which drives their PowerShell
# versions. Give one shell to run only that one. Test files run in parallel; set
# WORKSHOP_TEST_JOBS to change how many at once (default 8).
# Prints the failures of each run and one line per run. Exits 0 when every run
# passes and 1 otherwise.

set -u
cd "$(dirname "$0")/.." || exit 1

shells=${1:-"bash pwsh"}
jobs=${WORKSHOP_TEST_JOBS:-8}
logs=$(mktemp -d)
trap 'rm -rf "$logs"' EXIT

find workshop -path '*/tests/*.sh' -type f | awk -F/ '$(NF-1) == "tests"' | sort > "$logs/files"
if [ ! -s "$logs/files" ]; then
  echo "no tests found under workshop/"
  exit 1
fi

for shell in $shells; do
  while IFS= read -r test; do printf '%s %s\n' "$shell" "$test"; done < "$logs/files"
done > "$logs/runs"

run_one() {
  local shell=$1 test=$2 log
  log="$3/$(printf '%s_%s' "$shell" "$test" | tr '/' '_').log"
  if [ "$shell" = pwsh ] && ! command -v pwsh >/dev/null 2>&1; then
    echo "FAIL [$shell] $test"
    echo "  FAIL: pwsh (PowerShell 7) is not installed"
    return
  fi
  if WORKSHOP_SHELL=$shell bash "$test" > "$log" 2>&1; then
    echo "PASS [$shell] $test"
  else
    echo "FAIL [$shell] $test"
    sed 's/^/  /' "$log"
  fi
}
export -f run_one

xargs -P "$jobs" -L 1 bash -c 'run_one "$0" "$1" "'"$logs"'"' < "$logs/runs" > "$logs/result"

# Print in a stable order: by test file, then shell.
awk '/^(PASS|FAIL) /{key=$3" "$2} {print key"\t"$0}' "$logs/result" | sort -s -t$'\t' -k1,1 | cut -f2-

count=$(wc -l < "$logs/runs")
failed=$(grep -c '^FAIL ' "$logs/result")
if [ "$failed" -gt 0 ]; then
  echo "$failed of $count test runs failed"
  exit 1
fi
echo "all $count test runs passed"
