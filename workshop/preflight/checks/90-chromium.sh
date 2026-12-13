#!/usr/bin/env bash
# The Playwright MCP lane: Playwright's Chromium is in the browsers folder, which is
# $PLAYWRIGHT_BROWSERS_PATH, or ~/.cache/ms-playwright when that is not set.
# Skips when the playwright-mcp lane is off in workshop/config.yml.
if ! bash "$PREFLIGHT_REPO_ROOT/workshop/preflight/lane-on.sh" playwright-mcp; then
  echo "the playwright-mcp lane is off in workshop/config.yml"
  exit 77
fi
browsers=${PLAYWRIGHT_BROWSERS_PATH:-$HOME/.cache/ms-playwright}
found=$(ls -d "$browsers"/chromium-* 2> /dev/null | head -n 1)
if [ -z "$found" ]; then
  echo "no Chromium in $browsers: install Chromium with npx playwright install chromium"
  exit 1
fi
echo "Chromium is in $found"
