#!/usr/bin/env bash
# Tests the Prevention handoff activity of the Operate lane: the tracker write action
# that files the follow-up ticket.
# Run from anywhere: bash workshop/operate/prevention-handoff/tests/prevention-handoff-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model. Each test takes the checkout incident through the diagnosis
# check, the rollback and the recovery check with recorded output and stand-ins for
# aspire and curl, then files the recorded follow-up into an empty Markdown tracker.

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
export TRACKER_NOW=2026-12-11T10:00:00Z
mkdir -p "$work/bin" && cp workshop/operate/mitigation/tests/stubs/* "$work/bin/" && chmod +x "$work/bin"/*
ws_shim "$work/bin"
export PATH="$work/bin:$PATH"
export STUB_STATE="$work/state"
export ORDERING_HANDLER_PATH="$work/CreateOrderDraftCommandHandler.cs"
operate=workshop/operate
follow_up=$operate/prevention-handoff/tests/recorded/follow-up.json
incident() { ws_run $operate/incident.sh "$@"; }
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }

# Takes the checkout incident from the alert to the recovery check. The service runs
# checkout-3. With "recovered" the rollback restores checkout-2 and the check passes;
# with "not recovered" the rebuild changes nothing and the check fails.
run_incident() {
  rm -rf "$STUB_STATE" "$work/incidents" "$work/tickets"
  mkdir -p "$STUB_STATE"
  export INCIDENTS_DIR="$work/incidents" TRACKER_DIR="$work/tickets"
  ws_run $operate/revisions/deploy-revision.sh checkout-3 --timeout 2 > /dev/null 2>&1
  incident open $operate/investigation/seed/checkout-5xx > /dev/null
  ws_run $operate/investigation/checks/diagnosis-check.sh 1 $operate/investigation/tests/recorded/checkout-5xx-diagnosis.json > /dev/null
  incident set-labels 1 rollback-approved
  ws_run $operate/mitigation/checks/rollback.sh 1 --timeout 2 > /dev/null
  if [ "$1" = "not recovered" ]; then
    ws_run $operate/revisions/deploy-revision.sh checkout-3 --timeout 2 > /dev/null 2>&1
  fi
  ws_run $operate/mitigation/checks/recovery-check.sh 1 > /dev/null
}

file() {
  output=$(ws_run $operate/prevention-handoff/checks/file-follow-up.sh 1 "$1" 2>&1)
  code=$?
}

ticket_count() {
  find "$work/tickets" -name '*.md' 2> /dev/null | wc -l | tr -d ' '
}

# A recorded follow-up and a passing recovery check file one ticket, on needs-triage.
run_incident recovered
[ "$(incident labels 1)" = recovered ] || fail "setup: the incident is on '$(incident labels 1)', not recovered"
file "$follow_up"
[ "$code" = 0 ] || fail "file: exit code $code. Output: $output"
[ "$(ticket_count)" = 1 ] || fail "file: $(ticket_count) tickets in the tracker, expected 1"
[ "$(tracker labels 1 2> /dev/null)" = needs-triage ] || fail "file: the ticket's labels are '$(tracker labels 1 2> /dev/null)'"
ticket=$(tracker show 1 2> /dev/null)
case "$ticket" in *"title: Checkout fails with 500 for a basket with more than one product on checkout-3"*) ;; *) fail "file: the ticket has the wrong title" ;; esac
printf '%s\n' "$output" | grep -q -x -F 'incident 1: recovered -> follow-up-filed (ticket 1 on needs-triage)' ||
  fail "file: printed '$output'"

# The ticket links the incident evidence, the mitigation and the recovery result, and
# carries the prevention criterion.
incident_file=$(basename "$(incident path 1)")
for text in "## Incident evidence" "## Mitigation" "## Recovery result" "## Prevention criterion" \
  "$incident_file" "$operate/investigation/seed/checkout-5xx" "req-7c07" "exc-3e01" "checkout-3" \
  "Restored checkout-2 on ordering-api" "PASS: POST /api/orders/draft answered 200" \
  'Before exposure widens on any future revision of the Ordering API, `bash workshop/operate/mitigation/checks/checkout-probe.sh` passes'; do
  case "$ticket" in *"$text"*) ;; *) fail "file: the ticket does not contain '$text'" ;; esac
done
# The link to the incident record resolves from the ticket's folder.
link=$(printf '%s\n' "$ticket" | grep -o -E '\]\([^)]*'"$incident_file"'\)' | head -n 1 | sed -E 's/^\]\(//; s/\)$//')
[ -n "$link" ] && [ -f "$work/tickets/$link" ] || fail "file: the incident link '$link' does not resolve from the ticket"

# The incident records the follow-up.
[ "$(incident labels 1)" = follow-up-filed ] || fail "file: the incident is on '$(incident labels 1)'"
[ "$(incident field 1 follow-up)" = 1 ] || fail "file: the incident does not record ticket 1"

# A second follow-up for the same incident files nothing.
file "$follow_up"
[ "$code" = 0 ] || fail "second follow-up: exit code $code. Output: $output"
[ "$(ticket_count)" = 1 ] || fail "second follow-up: $(ticket_count) tickets in the tracker, expected 1"
case "$output" in *"already has follow-up ticket 1"*"Nothing filed"*) ;; *) fail "second follow-up: printed '$output'" ;; esac
# Relabelling the incident back to recovered does not open the way to a second ticket.
incident set-labels 1 recovered
file "$follow_up"
[ "$(ticket_count)" = 1 ] || fail "relabelled second follow-up: $(ticket_count) tickets in the tracker, expected 1"

# No ticket is filed when the recovery check has not passed.
run_incident "not recovered"
[ "$(incident field 1 recovery)" = failed ] || fail "setup: the recovery check did not fail"
file "$follow_up"
[ "$code" = 1 ] || fail "not recovered: exit code $code, expected 1. Output: $output"
[ "$(ticket_count)" = 0 ] || fail "not recovered: $(ticket_count) tickets were filed"
case "$output" in REFUSED*) ;; *) fail "not recovered: printed '$output'" ;; esac
# Not even when someone relabels the incident to recovered by hand.
incident set-labels 1 recovered
file "$follow_up"
[ "$(ticket_count)" = 0 ] || fail "relabelled without recovery: $(ticket_count) tickets were filed"

# A follow-up without a prevention criterion that names a runnable check is malformed:
# nothing is filed and the incident escalates.
run_incident recovered
jq '.preventionCriterion = "Be more careful with checkout."' "$follow_up" > "$work/vague.json"
file "$work/vague.json"
[ "$code" = 1 ] || fail "vague criterion: exit code $code, expected 1. Output: $output"
[ "$(ticket_count)" = 0 ] || fail "vague criterion: $(ticket_count) tickets were filed"
[ "$(incident labels 1)" = "escalate to human" ] || fail "vague criterion: the incident is on '$(incident labels 1)'"
incident show 1 | grep -q -F 'Decision needed:' || fail "vague criterion: no escalation record"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "prevention handoff tests passed"
