#!/usr/bin/env bash
# Browser smoke check for the deployed shop. It fails when checkout is blank or
# the page logs an error. See app/smoke.mjs and workshop/operate/README.md.
#
#   bash workshop/operate/mitigation/checks/visual-smoke.sh
#
# SHOP_URL is the deployed origin (default http://localhost:5045).
# Exit 0 when checkout rendered. Exit 1 when the panel is blank or the console
# has an error. Exit 2 when Playwright is not installed.

set -u
root=$(cd "$(dirname "$0")/../../../.." && pwd)
exec node "$root/app/smoke.mjs"
