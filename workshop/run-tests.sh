#!/usr/bin/env bash
# Runs every test under workshop/: each *.sh file directly in a tests/ folder.
# Run from anywhere: bash workshop/run-tests.sh [bash|pwsh]
# Each test file runs once per shell: with WORKSHOP_SHELL=bash, which drives the
# bash scripts, and with WORKSHOP_SHELL=pwsh, which drives their PowerShell
# versions. Give one shell to run only that one. Test files run in parallel; set
# WORKSHOP_TEST_JOBS to change how many at once (default 8).
#
# Runs in parallel must not see each other's files. Each run gets its own temporary
# folder through TMPDIR, TMP and TEMP, so mktemp and a script's default path under
# the temporary folder are its own. XDG_CACHE_HOME points into that folder too: on
# Linux and macOS, pwsh rewrites ~/.cache/powershell/StartupProfileData-NonInteractive
# each time it exits, and pwsh processes of parallel runs that share the file can
# corrupt it. A pwsh start that reads a corrupted copy aborts with "Stack overflow."
# (exit 134) or fails to load an assembly (PowerShell/PowerShell#26528). Windows keeps that cache
# under LOCALAPPDATA, which the runs still share. A test writes only under its temporary folder:
# when the runs leave a file in the repository changed, added or removed, the
# script names it and fails.
#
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

# One line per run, numbered in the order the results are printed: by test file, then shell.
while IFS= read -r test; do
  for shell in $shells; do printf '%s %s\n' "$shell" "$test"; done
done < "$logs/files" | awk '{ printf "%04d %s\n", NR, $0 }' > "$logs/runs"

# Writes the result of one run to its own file, so that parallel runs never share output.
run_one() {
  local number=$1 shell=$2 test=$3 logs=$4
  local result="$logs/$number.result" log="$logs/$number.log" tmp="$logs/$number.tmp"
  if [ "$shell" = pwsh ] && ! command -v pwsh > /dev/null 2>&1; then
    printf 'FAIL [%s] %s\n  FAIL: pwsh (PowerShell 7) is not installed\n' "$shell" "$test" > "$result"
    return
  fi
  mkdir -p "$tmp/cache"
  if WORKSHOP_SHELL=$shell TMPDIR=$tmp TMP=$tmp TEMP=$tmp XDG_CACHE_HOME=$tmp/cache bash "$test" > "$log" 2>&1; then
    echo "PASS [$shell] $test" > "$result"
  else
    { echo "FAIL [$shell] $test"; sed 's/^/  /' "$log"; } > "$result"
  fi
}
export -f run_one

# The state of the working tree, to tell whether a test wrote into the repository.
tree_state() { git status --porcelain --untracked-files=all --ignored 2> /dev/null; }
in_git=false
git rev-parse --is-inside-work-tree > /dev/null 2>&1 && in_git=true
$in_git && tree_state > "$logs/tree-before"

xargs -P "$jobs" -L 1 bash -c 'run_one "$0" "$1" "$2" "'"$logs"'"' < "$logs/runs"

count=0
failed=0
while read -r number shell test; do
  cat "$logs/$number.result"
  count=$((count + 1))
  grep -q '^FAIL ' "$logs/$number.result" && failed=$((failed + 1))
done < "$logs/runs"

changed=false
if $in_git; then
  tree_state > "$logs/tree-after"
  if ! diff -q "$logs/tree-before" "$logs/tree-after" > /dev/null; then
    changed=true
    echo "FAIL: the test runs changed these files in the repository; a test writes only under its temporary folder"
    diff "$logs/tree-before" "$logs/tree-after" | sed -n 's/^[<>] /  /p'
  fi
fi

[ "$failed" -gt 0 ] && echo "$failed of $count test runs failed"
if [ "$failed" -gt 0 ] || $changed; then
  exit 1
fi
echo "all $count test runs passed"
