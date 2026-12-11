#!/usr/bin/env bash
# Runs every test under workshop/: each *.sh file directly in a tests/ folder.
# Run from anywhere: bash workshop/run-tests.sh
# Prints the failures of each test file and one line per file. Exits 0 when every
# test file passes and 1 otherwise.

set -u
cd "$(dirname "$0")/.." || exit 1

failed=0
count=0
for test in $(find workshop -path '*/tests/*.sh' -type f | awk -F/ '$(NF-1) == "tests"' | sort); do
  count=$((count + 1))
  if output=$(bash "$test" 2>&1); then
    echo "PASS $test"
  else
    echo "FAIL $test"
    printf '%s\n' "$output" | sed 's/^/  /'
    failed=$((failed + 1))
  fi
done

if [ "$count" -eq 0 ]; then
  echo "no tests found under workshop/"
  exit 1
fi
if [ "$failed" -gt 0 ]; then
  echo "$failed of $count test files failed"
  exit 1
fi
echo "all $count test files passed"
