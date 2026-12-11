#!/usr/bin/env bash
# Tests that every script under workshop/ and .devcontainer/ has a PowerShell version:
# a <name>.ps1 beside each <name>.sh. Scripts in a tests/ folder and the scripts in the
# table of exempt scripts in workshop/MAINTAINERS.md have none. Also tests that no
# PowerShell version runs jq.
# Run from anywhere: bash workshop/preflight/tests/powershell-versions-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# It reads the files in the working tree and runs no script, so both shells of
# workshop/run-tests.sh run the same checks.

set -u
cd "$(dirname "$0")/../../.." || exit 1

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

maintainers=workshop/MAINTAINERS.md

# The exempt scripts: the first cell of each row of the table under "These scripts have
# no PowerShell version:", when it names one file.
exempt=$(tr -d '\r' < "$maintainers" | awk '
  $0 == "These scripts have no PowerShell version:" { table = 1; next }
  table && /^\|/ { print; rows = 1; next }
  rows { exit }' | sed -n -E 's/^\| `([^`*]+\.sh)` \|.*/\1/p')
[ -n "$exempt" ] || fail "$maintainers lists no exempt script under 'These scripts have no PowerShell version:'"

# An exempt script that does not exist is a stale row.
while IFS= read -r script; do
  [ -n "$script" ] || continue
  [ -f "$script" ] || fail "$maintainers lists $script as exempt, but there is no such file"
done <<< "$exempt"

count=0
while IFS= read -r script; do
  count=$((count + 1))
  printf '%s\n' "$exempt" | grep -q -x -F -- "$script" && continue
  [ -f "${script%.sh}.ps1" ] ||
    fail "$script has no PowerShell version: add ${script%.sh}.ps1, or list $script in the exempt table in $maintainers with the reason"
done < <(find workshop .devcontainer -name '*.sh' -type f -not -path '*/tests/*' | sort)
[ "$count" -gt 0 ] || fail "found no script under workshop/ or .devcontainer/"

# No PowerShell version runs jq: a line that is not a comment does not name it.
while IFS= read -r hit; do
  [ -n "$hit" ] && fail "a PowerShell version names jq outside a comment: $hit"
done < <(find workshop .devcontainer -name '*.ps1' -type f -not -path '*/tests/*' -print0 |
  xargs -0 grep -n -E '(^|[^A-Za-z0-9_.-])jq([^A-Za-z0-9_-]|$)' 2> /dev/null |
  grep -v -E '^[^:]+:[0-9]+:[[:space:]]*#')

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "PowerShell version tests passed"
