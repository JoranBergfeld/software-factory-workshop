#!/usr/bin/env bash
# Tests the Azure rollback tool through its command line, and the unchanged recovery
# check after it, pointed at the Azure address with ORDERING_API_URL.
# Run from anywhere: bash workshop/operate/mitigation/tests/rollback-azure-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The tests need no Azure subscription. The az stand-in in workshop/azure/tests/stubs/
# models ordering-api's revisions and traffic, and the curl stand-in in stubs/ answers
# as the revision that takes the traffic: checkout-3 fails a basket of two products.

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
cp workshop/azure/tests/stubs/az workshop/operate/mitigation/tests/stubs/curl workshop/operate/mitigation/tests/stubs/shop-smoke "$work/bin/" && chmod +x "$work/bin"/*
ws_shim "$work/bin"
export PATH="$work/bin:$PATH"
export STUB_STATE="$work/state"
export TRACKER_NOW=2026-12-11T09:55:00Z
export ORDERING_API_URL=https://ordering-api.example.swedencentral.azurecontainerapps.io
export ORDERING_HANDLER_PATH="$work/checkout.js"
mitigation=workshop/operate/mitigation/checks
incident() { ws_run workshop/operate/incident.sh "$@"; }
labels() { incident labels 1 | paste -s -d '|' -; }

# ordering-api on Azure with checkout-3 taking all traffic, and one incident on the given labels.
reset() {
  rm -rf "$STUB_STATE" "$work/incidents"
  mkdir -p "$STUB_STATE"
  echo 'original handler' > "$ORDERING_HANDLER_PATH"
  export INCIDENTS_DIR="$work/incidents"
  printf '%s\n' 'ordering-api--checkout-2 2026-12-11T08:55:40Z' 'ordering-api--checkout-3 2026-12-11T09:30:12Z' > "$STUB_STATE/revisions"
  echo 'ordering-api--checkout-3 100' > "$STUB_STATE/traffic"
  echo checkout-3 > "$STUB_STATE/served-revision"
  touch "$STUB_STATE/served-faulty"
  incident open workshop/operate/investigation/seed/checkout-5xx > /dev/null
  incident set-field 1 service ordering-api
  incident set-field 1 active-revision checkout-3
  incident set-field 1 known-good-revision "$1"
  shift
  incident set-labels 1 "$@"
}
run() {
  output=$("$@" 2>&1)
  code=$?
}

# Without the approval the tool refuses and moves no traffic.
reset checkout-2 rollback-proposed
run ws_run "$mitigation/rollback-azure.sh" 1
[ "$code" = 2 ] || fail "rollback without approval: exit code $code, expected 2. Output: $output"
printf '%s\n' "$output" | grep -q '^REFUSED' || fail "rollback without approval: printed '$output'"
grep -q 'traffic set' "$STUB_STATE/calls" 2> /dev/null && fail "rollback without approval: traffic was moved"
[ "$(labels)" = rollback-proposed ] || fail "rollback without approval: labels are '$(labels)'"

# Approved: all traffic goes back to the known-good revision, which still exists.
reset checkout-2 rollback-approved
run ws_run "$mitigation/rollback-azure.sh" 1
[ "$code" = 0 ] || fail "approved rollback: exit code $code. Output: $output"
grep -q 'const revision = "checkout-2"' "$ORDERING_HANDLER_PATH" || fail "approved rollback: the checkout file is not checkout-2"
grep -q 'containerapp' "$STUB_STATE/calls" 2> /dev/null && fail "approved rollback: it called Container Apps"
[ "$(labels)" = rolled-back ] || fail "approved rollback: labels are '$(labels)'"
[ "$(incident field 1 active-revision)" = checkout-2 ] || fail "approved rollback: active-revision is $(incident field 1 active-revision)"
incident show 1 | grep -q -F 'Restored checkout-2 on ordering-api. The checkout file is that revision.' || fail "approved rollback: no comment records the restore"
printf '%s\n' "$output" | grep -q -x -F 'incident 1: rollback-approved -> rolled-back (checkout-2 on ordering-api)' ||
  fail "approved rollback: printed '$output'"

# The recovery check, unchanged, runs the same two-product probe against Azure and passes.
run ws_run "$mitigation/recovery-check.sh" 1
[ "$code" = 0 ] || fail "recovery after the Azure rollback: exit code $code. Output: $output"
[ "$(labels)" = recovered ] || fail "recovery after the Azure rollback: labels are '$(labels)'"
incident show 1 | grep -q -F 'PASS: checkout rendered; revision checkout-2' || fail "recovery after the Azure rollback: the probe result is not attached"

# A known-good name that is not a revision file: escalate and copy nothing.
reset checkout-missing rollback-approved
run ws_run "$mitigation/rollback-azure.sh" 1
[ "$code" = 1 ] || fail "rollback to a missing revision: exit code $code, expected 1. Output: $output"
grep -q 'const revision' "$ORDERING_HANDLER_PATH" && fail "rollback to a missing revision: the checkout file was replaced"
[ "$(labels)" = "escalate to human" ] || fail "rollback to a missing revision: labels are '$(labels)'"
ticket=$(incident show 1)
for part in "What happened:" "What was tried:" "Decision needed:" "no checkout-missing.js"; do
  case "$ticket" in *"$part"*) ;; *) fail "rollback to a missing revision: the incident has no '$part'" ;; esac
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "Azure rollback tests passed"
