#!/usr/bin/env bash
# Tests preflight through its command line: the lines it prints and its exit code.
# Run from anywhere: bash workshop/preflight/tests/preflight-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
# With WORKSHOP_SHELL=pwsh it runs the PowerShell versions of the scripts.
#
# The tests need no browser. They put stand-ins for node, shop-serve, curl and
# copilot first on the PATH, and each test sets what the stand-ins report.

set -u
cd "$(dirname "$0")/../../.." || exit 1
. workshop/test-helpers.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stubs="$work/bin"
mkdir -p "$stubs"

# A script for preflight to run in place of a real one, written for the shell under
# test: <path>.sh for bash and <path>.ps1 for PowerShell. Its arguments are the lines
# of the script, which both shells read the same way.
write_both() {
  local path=$1
  shift
  printf '%s\n' "$@" > "$path.sh"
  printf '%s\n' "$@" > "$path.ps1"
}

cat > "$stubs/node" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  --version) echo "${STUB_NODE_VERSION:-v24.24.0}" ;;
  *) exit 1 ;;
esac
STUB

cat > "$stubs/shop-serve" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  start)
    [ -z "${STUB_SERVE_FAILS:-}" ] || exit 1
    [ -n "${STUB_SERVE_BROKEN:-}" ] || touch "$STUB_STATE/server-running"
    ;;
  wait) [ -e "$STUB_STATE/server-running" ] ;;
  stop) rm -f "$STUB_STATE/server-running" ;;
esac
STUB

cat > "$stubs/curl" <<'STUB'
#!/usr/bin/env bash
for argument in "$@"; do
  case "$argument" in http*) echo "$argument" >> "$STUB_STATE/curl-urls" ;; esac
done
if [ -e "$STUB_STATE/server-running" ]; then printf 200; else printf 000; exit 7; fi
STUB

cat > "$stubs/copilot" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$STUB_STATE/copilot-calls"
STUB

cat > "$stubs/az" <<'STUB'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "account show")
    [ -n "${STUB_AZ_SIGNED_IN:-}" ] || { echo "ERROR: Please run 'az login' to setup account." >&2; exit 1; }
    echo "Workshop subscription" ;;
esac
STUB

cat > "$stubs/codeql" <<'STUB'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "version "*) echo "CodeQL command-line toolchain release 2.27.6." ;;
  "resolve qlpacks") printf '%s\n' "${STUB_CODEQL_PACKS-codeql/javascript-queries (/opt/codeql/qlpacks/codeql/javascript-queries/1.6.0)}" ;;
esac
STUB
chmod +x "$stubs"/*
ws_shim "$stubs"

# Runs preflight in a fresh stand-in environment. Arguments are VAR=value pairs
# that change it. Leaves the output in $output and the exit code in $code.
run_preflight() {
  state="$work/state"
  rm -rf "$state"
  mkdir -p "$state"
  [ -n "${server_already_running:-}" ] && touch "$state/server-running"
  output=$(
    export PATH="$stubs:$PATH" STUB_STATE="$state" PREFLIGHT_DETAILS_DIR="$work/details"
    [ "$#" -eq 0 ] || export "$@"
    ws_run workshop/preflight/preflight.sh 2> /dev/null
  )
  code=$?
}

# A fit environment passes: one line per check, exit code 0.
run_preflight
[ "$code" -eq 0 ] || fail "healthy environment: exit code $code, expected 0. Output: $output"
for check in node web-app; do
  echo "$output" | grep -q "^PASS $check: " || fail "healthy environment: no PASS line for $check. Output: $output"
done
[ "$(echo "$output" | wc -l)" -eq 6 ] || fail "healthy environment: expected 6 lines, one per check, got: $output"
echo "$output" | grep -q -x "SKIP tracker: the Markdown tracker needs no token" ||
  fail "healthy environment: the tracker check does not skip the Markdown tracker, got: $output"

# A shop that does not answer fails the run. The line names the check.
run_preflight STUB_SERVE_BROKEN=1
[ "$code" -ne 0 ] || fail "shop down: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL web-app: " || fail "shop down: no FAIL line for web-app, got: $output"
[ "$(echo "$output" | grep -c "^PASS ")" -eq 1 ] || fail "shop down: the node check should pass, got: $output"

# A server that does not start fails the run. The line names the check.
run_preflight STUB_SERVE_FAILS=1
[ "$code" -ne 0 ] || fail "shop does not start: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL web-app: the shop did not start" ||
  fail "shop does not start: no FAIL line for web-app that says so, got: $output"

# Preflight leaves the shop as it found it: stopped if preflight started it,
# running if the participant had it running.
run_preflight
[ ! -e "$state/server-running" ] || fail "the shop was stopped before preflight and is running after it"
server_already_running=1 run_preflight
[ "$code" -eq 0 ] || fail "shop already running: exit code $code, expected 0"
[ -e "$state/server-running" ] || fail "the shop was running before preflight and is stopped after it"

# Node.js 18 is too old for the logic tests.
run_preflight STUB_NODE_VERSION=v18.20.0
[ "$code" -ne 0 ] || fail "Node 18: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL node: " || fail "Node 18: no FAIL line for node, got: $output"

# Preflight calls no model: it never runs copilot, and every HTTP request goes to localhost.
run_preflight
[ ! -e "$state/copilot-calls" ] || fail "preflight ran copilot: $(cat "$state/copilot-calls")"
[ -s "$state/curl-urls" ] || fail "the stand-in curl recorded no request, so the next test proves nothing"
if grep -v -q '^http://localhost[:/]' "$state/curl-urls"; then
  fail "preflight sent a request outside localhost: $(grep -v '^http://localhost[:/]' "$state/curl-urls")"
fi

# A later ticket adds a check by adding a script to checks/. The script's last line
# of output is its message. Exit code 0 is PASS, 77 is SKIP, anything else is FAIL.
# A skipped check does not fail the run.
copy="$work/copy"
mkdir -p "$copy/workshop" "$copy/.devcontainer"
cp -r workshop/preflight "$copy/workshop/preflight"
write_both "$copy/workshop/preflight/checks/60-azure" 'echo "the Azure lane is off in workshop/config.yml"' 'exit 77'
cd "$copy" && run_preflight
cd "$OLDPWD" || exit 1
[ "$code" -eq 0 ] || fail "skipped check: exit code $code, expected 0"
echo "$output" | grep -q -x "SKIP azure: the Azure lane is off in workshop/config.yml" ||
  fail "skipped check: no SKIP line for azure, got: $output"
write_both "$copy/workshop/preflight/checks/70-tracker" 'echo "the tracker did not answer"' 'exit 1'
cd "$copy" && run_preflight
cd "$OLDPWD" || exit 1
[ "$code" -ne 0 ] || fail "added failing check: exit code 0, expected non-zero"
echo "$output" | grep -q -x "FAIL tracker: the tracker did not answer" ||
  fail "added failing check: no FAIL line for tracker, got: $output"

# What a failing check writes to standard error is kept in a file, and the FAIL line says where.
printf '%s\n' 'echo "connection refused on port 443" >&2' 'echo "the tracker did not answer"' 'exit 1' \
  > "$copy/workshop/preflight/checks/70-tracker.sh"
printf '%s\n' '[Console]::Error.WriteLine("connection refused on port 443")' 'echo "the tracker did not answer"' 'exit 1' \
  > "$copy/workshop/preflight/checks/70-tracker.ps1"
cd "$copy" && run_preflight
cd "$OLDPWD" || exit 1
# PowerShell on Windows sees the folder as a Windows path, so only its end is compared.
echo "$output" | grep -q -x -E "FAIL tracker: the tracker did not answer\. Details: .*details[/\\]tracker\.txt" ||
  fail "details: the FAIL line does not name the details file, got: $output"
grep -q -F "connection refused on port 443" "$work/details/tracker.txt" 2> /dev/null ||
  fail "details: $work/details/tracker.txt does not hold what the check wrote to standard error"

# The tracker check: a chosen hosted tracker passes when its token lists one ticket,
# and fails with a named check when it cannot. It uses the tracker's stand-in gh.
cp workshop/tracker/tests/stand-ins/gh "$stubs/gh"
chmod +x "$stubs/gh"
ws_shim "$stubs"
mkdir -p "$work/github-setup"
write_both "$work/no-preflight" 'exit 0'
SETUP_ROOT="$work/github-setup" SETUP_PREFLIGHT="$work/no-preflight.sh" \
  ws_run workshop/setup/setup.sh --tracker github --repository contoso/eshop > /dev/null
github_config="$work/github-setup/workshop/config.yml"
issue='{"number": 3, "html_url": "https://github.com/contoso/eshop/issues/3", "labels": []}'
run_tracker_check() {
  mkdir -p "$work/state/github"
  printf '%s\n' "$issue" > "$work/state/github/3.json"
  output=$(
    export PATH="$stubs:$PATH" STUB_STATE="$work/state" STAND_IN_STATE="$work/state" STAND_IN_GITHUB_TOKEN=right-token \
      WORKSHOP_CONFIG="$github_config" PREFLIGHT_REPO_ROOT="$PWD" "$@"
    ws_run workshop/preflight/checks/60-tracker.sh 2> /dev/null
  )
  code=$?
}
run_tracker_check GITHUB_MCP_TOKEN=right-token
[ "$code" -eq 0 ] || fail "tracker check with a working token: exit code $code, expected 0, got: $output"
[ "$output" = "the github token lists ticket 3" ] || fail "tracker check with a working token printed: $output"
run_tracker_check GITHUB_MCP_TOKEN=wrong-token
[ "$code" -ne 0 ] && [ "$code" -ne 77 ] || fail "tracker check with a wrong token: exit code $code, expected a failure"
case "$output" in
  *"GITHUB_MCP_TOKEN could not list a ticket"*) ;;
  *) fail "tracker check with a wrong token does not say the token could not list a ticket: $output" ;;
esac
run_tracker_check GITHUB_MCP_TOKEN=
[ "$code" -ne 0 ] && [ "$code" -ne 77 ] || fail "tracker check without a token: exit code $code, expected a failure"
case "$output" in
  *"GITHUB_MCP_TOKEN is not set"*) ;;
  *) fail "tracker check without a token does not name the variable: $output" ;;
esac
# Through preflight, the failure is a FAIL line for the tracker check.
mkdir -p "$work/state/github" && printf '%s\n' "$issue" > "$work/state/github/3.json"
output=$(
  export PATH="$stubs:$PATH" STUB_STATE="$work/state" STAND_IN_STATE="$work/state" STAND_IN_GITHUB_TOKEN=right-token \
    PREFLIGHT_DETAILS_DIR="$work/details" WORKSHOP_CONFIG="$github_config" \
    GITHUB_MCP_TOKEN=wrong-token
  ws_run workshop/preflight/preflight.sh 2> /dev/null
)
echo "$output" | grep -q "^FAIL tracker: " || fail "preflight with a wrong tracker token has no FAIL line for tracker, got: $output"

# The optional lanes. With the defaults every lane is off, and each lane's check skips.
run_preflight
for check in azure scanner chromium; do
  echo "$output" | grep -q "^SKIP $check: " || fail "defaults: the $check check does not skip, got: $output"
done

# Workshop setup writes the configuration that turns the lanes on.
mkdir -p "$work/lanes-setup"
SETUP_ROOT="$work/lanes-setup" SETUP_PREFLIGHT="$work/no-preflight.sh" \
  ws_run workshop/setup/setup.sh --remote github --lanes azure,playwright-mcp,hosted-review > /dev/null
lanes_config="$work/lanes-setup/workshop/config.yml"
browsers="$work/browsers"
mkdir -p "$browsers/chromium-1200/chrome-linux"
run_lanes() {
  run_preflight WORKSHOP_CONFIG="$lanes_config" PLAYWRIGHT_BROWSERS_PATH="$browsers" STUB_AZ_SIGNED_IN=1 "$@"
}

# Every lane on, and every lane's tools present and signed in: each lane's check passes.
run_lanes
[ "$code" -eq 0 ] || fail "lanes on: exit code $code, expected 0, got: $output"
echo "$output" | grep -q "^PASS azure: .*Workshop subscription" || fail "lanes on: no PASS line for azure that names the subscription, got: $output"
echo "$output" | grep -q "^PASS scanner: " || fail "lanes on: no PASS line for scanner, got: $output"
echo "$output" | grep -q "^PASS chromium: " || fail "lanes on: no PASS line for chromium, got: $output"

# Azure: az account show fails when nobody signed in. The line names the check and says how to sign in.
run_lanes STUB_AZ_SIGNED_IN=
[ "$code" -ne 0 ] || fail "Azure not signed in: exit code 0, expected non-zero"
echo "$output" | grep "^FAIL azure: " | grep -q -F "az login" ||
  fail "Azure not signed in: no FAIL line for azure that says to run az login, got: $output"

# Hosted review: the scanner's query pack for JavaScript is missing.
run_lanes STUB_CODEQL_PACKS="codeql/java-queries (/opt/codeql/qlpacks/codeql/java-queries/1.6.0)"
[ "$code" -ne 0 ] || fail "no JavaScript queries: exit code 0, expected non-zero"
echo "$output" | grep "^FAIL scanner: " | grep -q -F "codeql/javascript-queries" ||
  fail "no JavaScript queries: no FAIL line for scanner that names codeql/javascript-queries, got: $output"

# Hosted review: the CodeQL CLI is not on the PATH.
nocodeql="$work/nocodeql"
mkdir -p "$nocodeql"
for tool in "$stubs"/*; do
  case "$(basename "$tool")" in codeql | codeql.ps1) ;; *) ln -s "$tool" "$nocodeql/" ;; esac
done
# The PowerShell run needs pwsh on the PATH. Its own folder is added, not the folder of a
# link to it such as /usr/local/bin, which can hold the real codeql.
search_path="$nocodeql:/usr/bin:/bin"
[ "$(ws_shell)" = pwsh ] && search_path="$search_path:$(dirname "$(readlink -f "$(command -v pwsh)")")"
output=$(
  export PATH="$search_path" STUB_STATE="$work/state" STUB_AZ_SIGNED_IN=1 \
    PREFLIGHT_DETAILS_DIR="$work/details" WORKSHOP_CONFIG="$lanes_config" PLAYWRIGHT_BROWSERS_PATH="$browsers"
  ws_run workshop/preflight/preflight.sh 2> /dev/null
)
echo "$output" | grep -q "^FAIL scanner: .*CodeQL" || fail "no CodeQL CLI: no FAIL line for scanner that names CodeQL, got: $output"

# Playwright MCP: no Chromium in the browsers folder.
mkdir -p "$work/no-browsers"
run_lanes PLAYWRIGHT_BROWSERS_PATH="$work/no-browsers"
[ "$code" -ne 0 ] || fail "no Chromium: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL chromium: " || fail "no Chromium: no FAIL line for chromium, got: $output"

# A lane that is off is not checked, whatever its tools.
run_preflight PLAYWRIGHT_BROWSERS_PATH="$work/no-browsers" STUB_CODEQL_PACKS=
[ "$code" -eq 0 ] || fail "lanes off with no tools: exit code $code, expected 0, got: $output"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "preflight tests passed"
