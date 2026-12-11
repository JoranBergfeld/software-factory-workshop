#!/usr/bin/env bash
# Tests the Investigation activity of the Operate lane: the telemetry reader on the
# captured telemetry, and the diagnosis check on recorded agent output.
# Run from anywhere: bash workshop/operate/investigation/tests/investigation-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model or needs Azure. Each diagnosis test opens an incident from a
# captured alert in an empty incidents folder, runs the check with a recorded
# output, and asserts the labels, fields and comments the incident ends with.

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
export TRACKER_NOW=2026-12-11T09:45:00Z
investigation=workshop/operate/investigation
seed=$investigation/seed
recorded=$investigation/tests/recorded
incident() { ws_run workshop/operate/incident.sh "$@"; }
read_telemetry() { ws_run "$investigation/checks/read-telemetry.sh" "$@" | tr -d '\r'; }

# The telemetry reader lists the failed requests of the checkout incident: four 500s
# on the checkout endpoint, all on checkout-3.
failed=$(read_telemetry "$seed/checkout-5xx" requests --failed)
[ "$(printf '%s\n' "$failed" | grep -c .)" = 4 ] || fail "requests --failed: expected 4 lines, got: $failed"
for id in req-7c07 req-7c09 req-7c0b req-7c0c; do
  printf '%s\n' "$failed" | grep -F "$id" | grep -F 'checkout-3' | grep -F 'POST /api/orders/draft' | grep -q -w 500 ||
    fail "requests --failed: no line for $id with checkout-3, the endpoint and 500"
done
[ "$(read_telemetry "$seed/checkout-5xx" requests --revision checkout-2 --endpoint 'POST /api/orders/draft' | grep -c .)" = 3 ] ||
  fail "requests --revision checkout-2 --endpoint: expected 3 lines"

# It links a request to its exception through the operation.
exception=$(read_telemetry "$seed/checkout-5xx" exceptions --operation op-51a6)
printf '%s\n' "$exception" | grep -F exc-3e01 | grep -F System.NotImplementedException | grep -q -F CreateOrderDraftCommandHandler.Handle ||
  fail "exceptions --operation op-51a6: got '$exception'"

# It shows which revision is active and when its rollout closed.
revisions=$(read_telemetry "$seed/checkout-5xx" revisions)
printf '%s\n' "$revisions" | grep -F checkout-3 | grep -F 2026-12-11T09:31:02Z | grep -q -w active ||
  fail "revisions: checkout-3 is not shown active with its rollout close. Got: $revisions"
alert=$(read_telemetry "$seed/checkout-5xx" alert)
printf '%s\n' "$alert" | grep -q -F 'POST /api/orders/draft' || fail "alert: the endpoint is not shown. Got: $alert"

# The fault-triggering requests came after the rollout of checkout-3 had closed.
first_500=$(printf '%s\n' "$failed" | awk '{ print $1 }' | sort | head -n 1)
[[ "$first_500" > 2026-12-11T09:31:02Z ]] || fail "the first 500 ($first_500) is not after the rollout closed"

# The captured telemetry of the inconclusive case has 503s on both revisions and no exception.
[ -z "$(read_telemetry "$seed/inconclusive" exceptions)" ] || fail "inconclusive: the telemetry has exceptions"
read_telemetry "$seed/inconclusive" requests --failed | grep -q -F checkout-2 || fail "inconclusive: no failed request on checkout-2"

# Opens the incident for a case in a fresh folder and runs the check with a recorded output.
run_check() {
  local case_=$1 recording=$2
  export INCIDENTS_DIR="$work/$recording"
  rm -rf "$INCIDENTS_DIR"
  number=$(incident open "$seed/$case_")
  output=$(ws_run "$investigation/checks/diagnosis-check.sh" "$number" "$recorded/$recording" 2>&1)
  code=$?
  record=$(incident show "$number")
  labels=$(incident labels "$number" | paste -s -d '|' -)
}

# Opening an incident plays the alert: it starts on ready-for-investigation.
export INCIDENTS_DIR="$work/open"
number=$(incident open "$seed/checkout-5xx")
[ "$number" = 1 ] || fail "open: printed '$number', expected 1"
[ "$(incident labels 1)" = ready-for-investigation ] || fail "open: labels are '$(incident labels 1)'"
[ "$(incident field 1 telemetry)" = "$seed/checkout-5xx" ] || fail "open: the telemetry field is '$(incident field 1 telemetry)'"
incident show 1 | grep -q -F 'alert-checkout-5xx-20261211-0942' || fail "open: the incident does not name the alert"

# The checkout incident: the diagnosis cites evidence that holds, and a rollback is proposed.
run_check checkout-5xx checkout-5xx-diagnosis.json
[ "$code" = 0 ] || fail "checkout incident: exit code $code. Output: $output"
[ "$labels" = rollback-proposed ] || fail "checkout incident: labels are '$labels'"
[ "$(incident field 1 known-good-revision)" = checkout-2 ] || fail "checkout incident: known-good-revision is not checkout-2"
[ "$(incident field 1 active-revision)" = checkout-3 ] || fail "checkout incident: active-revision is not checkout-3"
[ "$(incident field 1 endpoint)" = 'POST /api/orders/draft' ] || fail "checkout incident: endpoint is not recorded"
[ "$(incident field 1 diagnosis)" = "$recorded/checkout-5xx-diagnosis.json" ] || fail "checkout incident: the diagnosis file is not recorded"
for text in "Proposed mitigation: restore checkout-2 on ordering-api" req-7c07 exc-3e01 "rollback-approved"; do
  case "$record" in *"$text"*) ;; *) fail "checkout incident: the record has no '$text'" ;; esac
done
printf '%s\n' "$output" | grep -q -x -F 'incident 1: ready-for-investigation -> rollback-proposed (restore checkout-2 on ordering-api)' ||
  fail "checkout incident: printed '$output'"

# The inconclusive case: the agent says so, the incident escalates with the three-part
# record, and no rollback is proposed or performed.
run_check inconclusive inconclusive-diagnosis.json
[ "$code" = 1 ] || fail "inconclusive: exit code $code, expected 1. Output: $output"
[ "$labels" = "escalate to human" ] || fail "inconclusive: labels are '$labels'"
for part in "What happened:" "What was tried:" "Decision needed:" "Is a dependency of the Ordering API"; do
  case "$record" in *"$part"*) ;; *) fail "inconclusive: the record has no '$part'" ;; esac
done
[ -z "$(incident field 1 known-good-revision)" ] || fail "inconclusive: a known-good revision was recorded"
rollback=$(ws_run workshop/operate/mitigation/checks/rollback.sh 1 2>&1)
[ $? = 2 ] || fail "inconclusive: the rollback tool did not refuse: $rollback"
case "$rollback" in REFUSED*) ;; *) fail "inconclusive: the rollback tool printed '$rollback'" ;; esac

# An agent that claims a conclusive diagnosis the telemetry does not support escalates too.
run_check inconclusive overconfident-diagnosis.json
[ "$code" = 1 ] || fail "overconfident: exit code $code, expected 1. Output: $output"
[ "$labels" = "escalate to human" ] || fail "overconfident: labels are '$labels'"
case "$record" in *"exceptions must cite at least one exception"*) ;; *) fail "overconfident: the record does not name the missing exception" ;; esac
case "$record" in *"checkout-2 is not known-good"*) ;; *) fail "overconfident: the record does not reject checkout-2" ;; esac

# A known-good revision without evidence that it served checkout escalates.
run_check checkout-5xx wrong-known-good-diagnosis.json
[ "$code" = 1 ] || fail "wrong known-good: exit code $code, expected 1. Output: $output"
case "$record" in *"checkout-1 is not known-good"*) ;; *) fail "wrong known-good: the record does not reject checkout-1" ;; esac

# Malformed output escalates and names the rule it broke.
printf 'The failure is on checkout.\n' > "$work/prose.txt"
export INCIDENTS_DIR="$work/prose"
incident open "$seed/checkout-5xx" > /dev/null
output=$(ws_run "$investigation/checks/diagnosis-check.sh" 1 "$work/prose.txt" 2>&1)
[ $? = 1 ] || fail "prose: the check did not escalate. Output: $output"
incident show 1 | grep -q -F 'not valid JSON' || fail "prose: the record does not say the output is not JSON"

# A cited request that does not exist, or a revision that is not active, fails the check.
jq '.failingRequests += ["req-0000"] | .activeRevision = "checkout-2"' "$recorded/checkout-5xx-diagnosis.json" > "$work/bad-citations.json"
export INCIDENTS_DIR="$work/bad-citations"
incident open "$seed/checkout-5xx" > /dev/null
ws_run "$investigation/checks/diagnosis-check.sh" 1 "$work/bad-citations.json" > /dev/null 2>&1
record=$(incident show 1)
case "$record" in *"req-0000 is not a request in the telemetry"*) ;; *) fail "bad citations: the unknown request is not named" ;; esac
case "$record" in *"activeRevision checkout-2 is not the active revision, checkout-3"*) ;; *) fail "bad citations: the wrong active revision is not named" ;; esac

# Escalated work resumes when a person relabels it with the trigger label.
incident set-labels 1 ready-for-investigation
ws_run "$investigation/checks/diagnosis-check.sh" 1 "$recorded/checkout-5xx-diagnosis.json" > /dev/null 2>&1 ||
  fail "resume: the check failed on valid output"
[ "$(incident labels 1)" = rollback-proposed ] || fail "resume: labels are '$(incident labels 1)'"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "investigation tests passed"
