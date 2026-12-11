#!/usr/bin/env bash
# Tests the live telemetry reader, the Azure variant of the telemetry reader, through
# its command line, and runs the diagnosis check on the telemetry it wrote.
# Run from anywhere: bash workshop/operate/investigation/tests/live-telemetry-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The tests need no Azure subscription. The az stand-in in workshop/azure/tests/stubs/
# answers Application Insights queries and the alerts API with the files in
# workshop/operate/investigation/tests/stubs/, which are written by hand in the shape of those responses. They
# are not recorded from a real run.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
. workshop/test-helpers.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cp workshop/azure/tests/stubs/az "$work/bin/" && chmod +x "$work/bin/az"
ws_shim "$work/bin"
export PATH="$work/bin:$PATH"
export STUB_STATE="$work/state"
export STUB_FIXTURES=workshop/operate/investigation/tests/stubs
export INCIDENTS_DIR="$work/incidents"
export TRACKER_NOW=2026-12-11T09:50:00Z
reader=workshop/operate/investigation/checks/read-live-telemetry.sh
folder="$work/runs/azure-checkout-5xx"

mkdir -p "$STUB_STATE"
printf '%s\n' 'ordering-api--checkout-2 2026-12-11T08:55:40Z' 'ordering-api--checkout-3 2026-12-11T09:30:12Z' > "$STUB_STATE/revisions"
echo 'ordering-api--checkout-3 100' > "$STUB_STATE/traffic"

run() {
  output=$("$@" 2>&1)
  code=$?
}

# Before the alert there is no folder to read into.
run ws_run "$reader" "$folder" requests
[ "$code" = 2 ] || fail "requests before the alert: exit code $code, expected 2. Output: $output"

# No alert has fired yet.
STUB_NO_ALERT=1 run ws_run "$reader" "$folder" alert
[ "$code" = 1 ] || fail "no alert: exit code $code, expected 1. Output: $output"
printf '%s\n' "$output" | grep -q '^NO ALERT' || fail "no alert: printed '$output'"

# The alert: the latest firing of the checkout-5xx rule, not the smart detector's.
run ws_run "$reader" "$folder" alert
[ "$code" = 0 ] || fail "alert: exit code $code. Output: $output"
alert="$folder/alert.json"
[ "$(jq -r .id "$alert")" = 0c8e1d52-6a3b-4f8e-9d17-2b5c3a9e4f10 ] || fail "alert: id is $(jq -r .id "$alert")"
[ "$(jq -r .firedAt "$alert")" = 2026-12-11T09:42:10Z ] || fail "alert: firedAt is $(jq -r .firedAt "$alert")"
[ "$(jq -r .window.from "$alert")" = 2026-12-11T09:37:10Z ] || fail "alert: the window starts at $(jq -r .window.from "$alert")"
[ "$(jq -r .endpoint "$alert")" = "POST /api/orders/draft" ] || fail "alert: endpoint is $(jq -r .endpoint "$alert")"
[ "$(jq -r .source "$alert")" = azure ] || fail "alert: source is $(jq -r .source "$alert")"
printf '%s\n' "$output" | grep -q '^firedAt: 2026-12-11T09:42:10Z' || fail "alert: printed '$output'"

# The alert opens an incident, as the captured alert does in the local lab.
number=$(ws_run workshop/operate/incident.sh open "$folder")
[ "$number" = 1 ] || fail "open: printed '$number'"

# The failing requests, each with the revision that served it.
run ws_run "$reader" "$folder" requests --failed
[ "$code" = 0 ] || fail "failed requests: exit code $code. Output: $output"
[ "$(printf '%s\n' "$output" | grep -c '  checkout-3  POST /api/orders/draft  500  ')" = 3 ] ||
  fail "failed requests: expected three 500s on checkout-3. Output: $output"
printf '%s\n' "$output" | grep -q '  200  ' && fail "failed requests: a 200 is listed. Output: $output"
grep -q -E 'monitor app-insights query .*--app appi-eshop .*--start-time 2026-12-11T07:37:10Z' "$STUB_STATE/calls" ||
  fail "failed requests: the query does not start two hours before the alert window. Calls: $(cat "$STUB_STATE/calls")"

# The exception of one failing request, linked by its operation id.
run ws_run "$reader" "$folder" exceptions --operation 8a1e7c3f9b2d4e60a1c5f7e9b3d2a407
[ "$(printf '%s\n' "$output" | wc -l)" = 1 ] || fail "exception of one request: expected one line. Output: $output"
printf '%s\n' "$output" | grep -q 'e3b0c442-98fc-4c14-9afb-f4c8996fb907  8a1e7c3f9b2d4e60a1c5f7e9b3d2a407  checkout-3  System.NotImplementedException' ||
  fail "exception of one request: printed '$output'"

# The revisions: the one that takes the traffic is active.
run ws_run "$reader" "$folder" revisions
printf '%s\n' "$output" | grep -q -E '^checkout-3  2026-12-11T09:30:12Z  .*  active$' || fail "revisions: checkout-3 is not active. Output: $output"
printf '%s\n' "$output" | grep -q -E '^checkout-2  .*  retired$' || fail "revisions: checkout-2 is not retired. Output: $output"

# The reader leaves the telemetry it read in the folder, so the diagnosis check can
# compare the agent's citations with exactly what the agent saw.
for file in requests.json exceptions.json revisions.json; do
  [ -s "$folder/$file" ] || fail "the folder has no $file"
done
run ws_run workshop/operate/investigation/checks/diagnosis-check.sh 1 "$STUB_FIXTURES/diagnosis.json"
[ "$code" = 0 ] || fail "diagnosis check on live telemetry: exit code $code. Output: $output"
printf '%s\n' "$output" | grep -q -x -F 'incident 1: ready-for-investigation -> rollback-proposed (restore checkout-2 on ordering-api)' ||
  fail "diagnosis check on live telemetry: printed '$output'"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "live telemetry tests passed"
