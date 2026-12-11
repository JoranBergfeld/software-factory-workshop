#!/usr/bin/env bash
# Says whether every tool the workshop uses is on the PATH of this container.
# CI runs it inside the image before it publishes it. Run it by hand from anywhere:
#   bash .devcontainer/check-tools.sh
#
# Runs each line of tools.txt, a command and the arguments that print its version,
# and checks that Playwright's Chromium is in $PLAYWRIGHT_BROWSERS_PATH (or
# ~/.cache/ms-playwright). Prints one PASS or FAIL line per tool. Exits 0 when every
# tool is present and 1 otherwise. It calls no model: copilot --version only prints
# the version of Copilot CLI.

set -u
here=$(cd "$(dirname "$0")" && pwd)

failed=0
while read -r tool arguments; do
  case "$tool" in '' | '#'*) continue ;; esac
  # shellcheck disable=SC2086
  if version=$("$tool" $arguments 2> /dev/null | head -n 1) && [ -n "$version" ]; then
    echo "PASS $tool: $version"
  else
    echo "FAIL $tool: not on the PATH, or $tool $arguments failed"
    failed=1
  fi
done < "$here/tools.txt"

browsers=${PLAYWRIGHT_BROWSERS_PATH:-$HOME/.cache/ms-playwright}
found=$(ls -d "$browsers"/chromium-* 2> /dev/null | head -n 1)
if [ -n "$found" ]; then
  echo "PASS chromium: $found"
else
  echo "FAIL chromium: no Chromium in $browsers"
  failed=1
fi
exit "$failed"
