#!/usr/bin/env bash
# Tests the Mitigation activity of the Operate lane through its commands: the
# checkout probe, the rollback tool and the recovery check.
# Run from anywhere: bash workshop/operate/mitigation/tests/mitigation-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The tests need no .NET, Aspire or Docker. Stand-ins for aspire and curl in
# stubs/ model the Ordering API: a rebuild serves the revision in the handler file,
# and the faulty revision answers 500 for a basket with more than one product.
# The handler file is a copy in a temporary folder, so eShop's source is not touched.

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
export TRACKER_NOW=2026-12-11T09:50:00Z
mkdir -p "$work/bin" && cp workshop/operate/mitigation/tests/stubs/* "$work/bin/" && chmod +x "$work/bin"/*
ws_shim "$work/bin"
export PATH="$work/bin:$PATH"
export STUB_STATE="$work/state"
export ORDERING_HANDLER_PATH="$work/CreateOrderDraftCommandHandler.cs"
mitigation=workshop/operate/mitigation/checks
incident() { ws_run workshop/operate/incident.sh "$@"; }

# Starts a fresh service and incidents folder. The service runs the given revision.
reset() {
  rm -rf "$STUB_STATE" "$work/incidents"
  mkdir -p "$STUB_STATE"
  export INCIDENTS_DIR="$work/incidents"
  ws_run workshop/operate/revisions/deploy-revision.sh "$1" --timeout 2 > "$work/deploy-output" 2>&1 ||
    fail "deploying $1 exited non-zero: $(cat "$work/deploy-output")"
  : > "$STUB_STATE/aspire-calls"
}

# Opens the checkout incident and moves it to the given labels, with the known-good revision recorded.
open_incident() {
  incident open workshop/operate/investigation/seed/checkout-5xx > /dev/null
  incident set-field 1 known-good-revision checkout-2
  incident set-field 1 service ordering-api
  incident set-labels 1 "$@"
}

labels() { incident labels 1 | paste -s -d '|' -; }

# The faulty revision deploys: the deploy command's own request has one product.
reset checkout-3
grep -q -E '^DEPLOYED: .*"revision":"checkout-3"' "$work/deploy-output" ||
  fail "deploy checkout-3: no DEPLOYED line with the revision. Output: $(cat "$work/deploy-output")"

# The checkout probe fails against the faulty revision...
output=$(ws_run "$mitigation/checkout-probe.sh" 2>&1)
code=$?
[ "$code" = 1 ] || fail "probe on checkout-3: exit code $code, expected 1. Output: $output"
printf '%s\n' "$output" | tail -n 1 | grep -q -E '^FAIL: POST /api/orders/draft answered 500' ||
  fail "probe on checkout-3: last line is not a FAIL with status 500. Output: $output"

# ...and passes against the known-good one.
reset checkout-2
output=$(ws_run "$mitigation/checkout-probe.sh" 2>&1)
code=$?
[ "$code" = 0 ] || fail "probe on checkout-2: exit code $code, expected 0. Output: $output"
printf '%s\n' "$output" | tail -n 1 | grep -q -E '^PASS: POST /api/orders/draft answered 200 .*"revision":"checkout-2"' ||
  fail "probe on checkout-2: last line is not a PASS with the revision. Output: $output"

# The rollback tool refuses an incident whose rollback nobody approved, and changes nothing.
reset checkout-3
open_incident rollback-proposed
output=$(ws_run "$mitigation/rollback.sh" 1 2>&1)
code=$?
[ "$code" = 2 ] || fail "rollback without approval: exit code $code, expected 2. Output: $output"
[ -s "$STUB_STATE/aspire-calls" ] && fail "rollback without approval: the service was rebuilt"
[ "$(labels)" = rollback-proposed ] || fail "rollback without approval: labels are '$(labels)'"

# An approved rollback restores the known-good revision and records it on the incident.
reset checkout-3
open_incident rollback-approved
output=$(ws_run "$mitigation/rollback.sh" 1 2>&1)
code=$?
[ "$code" = 0 ] || fail "approved rollback: exit code $code, expected 0. Output: $output"
[ "$(cat "$STUB_STATE/served-revision")" = checkout-2 ] || fail "approved rollback: the service serves $(cat "$STUB_STATE/served-revision")"
[ "$(labels)" = rolled-back ] || fail "approved rollback: labels are '$(labels)'"
[ "$(incident field 1 active-revision)" = checkout-2 ] || fail "approved rollback: active-revision is not checkout-2"
incident show 1 | grep -q -F 'Restored checkout-2 on ordering-api' || fail "approved rollback: no comment records the restore"
printf '%s\n' "$output" | grep -q -x -F 'incident 1: rollback-approved -> rolled-back (checkout-2 on ordering-api)' ||
  fail "approved rollback: printed '$output'"

# The recovery check passes after the rollback and attaches the probe result.
output=$(ws_run "$mitigation/recovery-check.sh" 1 2>&1)
code=$?
[ "$code" = 0 ] || fail "recovery after rollback: exit code $code, expected 0. Output: $output"
[ "$(labels)" = recovered ] || fail "recovery after rollback: labels are '$(labels)'"
[ "$(incident field 1 recovery)" = passed ] || fail "recovery after rollback: the recovery field is not passed"
incident show 1 | grep -q -E '^PASS: POST /api/orders/draft answered 200' || fail "recovery after rollback: the probe result is not attached"

# The recovery check fails while the faulty revision still serves, and escalates.
reset checkout-3
open_incident rolled-back
output=$(ws_run "$mitigation/recovery-check.sh" 1 2>&1)
code=$?
[ "$code" = 1 ] || fail "recovery on checkout-3: exit code $code, expected 1. Output: $output"
[ "$(labels)" = "escalate to human" ] || fail "recovery on checkout-3: labels are '$(labels)'"
[ "$(incident field 1 recovery)" = failed ] || fail "recovery on checkout-3: the recovery field is not failed"
ticket=$(incident show 1)
for part in "What happened:" "What was tried:" "Decision needed:" "FAIL: POST /api/orders/draft answered 500"; do
  case "$ticket" in *"$part"*) ;; *) fail "recovery on checkout-3: the incident has no '$part'" ;; esac
done

# The recovery check runs only after a rollback.
reset checkout-2
open_incident rollback-proposed
output=$(ws_run "$mitigation/recovery-check.sh" 1 2>&1)
code=$?
[ "$code" = 2 ] || fail "recovery before rollback: exit code $code, expected 2. Output: $output"
[ "$(labels)" = rollback-proposed ] || fail "recovery before rollback: labels are '$(labels)'"

# A rollback whose deploy fails escalates and keeps the incident away from recovered.
reset checkout-3
open_incident rollback-approved
output=$(STUB_REBUILD_FAILS=1 ws_run "$mitigation/rollback.sh" 1 2>&1)
code=$?
[ "$code" = 1 ] || fail "failed rollback: exit code $code, expected 1. Output: $output"
[ "$(labels)" = "escalate to human" ] || fail "failed rollback: labels are '$(labels)'"
incident show 1 | grep -q -F 'Decision needed:' || fail "failed rollback: no escalation record"

# Only a revision the checkpoint has can be restored.
reset checkout-3
open_incident rollback-approved
incident set-field 1 known-good-revision checkout-9
output=$(ws_run "$mitigation/rollback.sh" 1 2>&1)
code=$?
[ "$code" = 1 ] || fail "unknown revision: exit code $code, expected 1. Output: $output"
[ -s "$STUB_STATE/aspire-calls" ] && fail "unknown revision: the service was rebuilt"
[ "$(labels)" = "escalate to human" ] || fail "unknown revision: labels are '$(labels)'"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "mitigation tests passed"
