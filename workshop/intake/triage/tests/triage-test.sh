#!/usr/bin/env bash
# Tests the triage schema check on the seeded tickets with recorded agent output.
# Run from anywhere: bash workshop/intake/triage/tests/triage-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model. Each test imports a seeded ticket into an empty tracker,
# runs the gate with a recorded output, and asserts the labels and comments the
# ticket ends with and the gate's exit code.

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
export TRACKER_NOW=2026-12-11T09:00:00Z
triage=workshop/intake/triage
recorded=$triage/tests/recorded
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }

# Imports a seed into a fresh tracker and runs the gate on it with a recorded output.
# Leaves the gate's output in $output, its exit code in $code and the ticket in $ticket.
run_gate() {
  local seed=$1 recording=$2
  export TRACKER_DIR="$work/$(basename "$recording")"
  rm -rf "$TRACKER_DIR"
  tracker import "$triage/seed/$seed" > /dev/null
  output=$(ws_run "$triage/checks/triage-gate.sh" 1 "$recorded/$recording" 2>&1)
  code=$?
  ticket=$(tracker show 1)
  labels=$(tracker labels 1 | paste -s -d '|' -)
}

# Every agent decision leaves a provenance comment that names the activity, the agent,
# the gate result, the decision, the labels before and after, and the recorded output.
assert_provenance() {
  local name=$1 gate=$2 decision=$3 after=$4
  case "$ticket" in *'```provenance'*) ;; *) fail "$name: no provenance comment"; return ;; esac
  local block
  block=$(printf '%s\n' "$ticket" | awk '/^```provenance$/ { inside = 1; next } inside && /^```$/ { exit } inside')
  for line in "activity: triage" "agent: triage" "schema-check: $gate" "decision: $decision" \
    "labels-before: needs-triage" "labels-after: $after" "at: 2026-12-11T09:00:00Z"; do
    printf '%s\n' "$block" | grep -q -x -F "$line" || fail "$name: provenance has no line '$line'"
  done
  printf '%s\n' "$block" | grep -q -E '^output: sha256:[0-9a-f]{64}$' || fail "$name: provenance has no output digest"
}

# The clear bug: valid output records the type and sets ready-for-classification.
run_gate 1-clear-bug.md clear-bug.json
[ "$code" = 0 ] || fail "clear bug: the gate exited $code: $output"
[ "$labels" = "ready-for-classification|type:bug" ] || fail "clear bug: labels are '$labels'"
assert_provenance "clear bug" passed ready-for-classification "ready-for-classification, type:bug"
case "$output" in *"ticket 1: needs-triage -> ready-for-classification"*) ;; *) fail "clear bug: the gate printed '$output'" ;; esac

# The cross-cutting change: the cross-cutting flag is recorded with the type.
run_gate 3-cross-cutting-change.md cross-cutting-change.json
[ "$code" = 0 ] || fail "cross-cutting change: the gate exited $code: $output"
[ "$labels" = "ready-for-classification|type:chore|cross-cutting" ] || fail "cross-cutting change: labels are '$labels'"
assert_provenance "cross-cutting change" passed ready-for-classification "ready-for-classification, type:chore, cross-cutting"

# The vague feature: needs-info, and the reporter is asked the agent's question.
run_gate 2-vague-feature.md vague-feature.json
[ "$code" = 0 ] || fail "vague feature: the gate exited $code: $output"
[ "$labels" = "needs-info" ] || fail "vague feature: labels are '$labels'"
case "$ticket" in
  *"### triage, 2026-12-11T09:00:00Z"*"Question for the reporter:"*"What should the shop remember for a returning customer"*) ;;
  *) fail "vague feature: no comment asks the reporter the question" ;;
esac
assert_provenance "vague feature" passed needs-info "needs-info"

# Malformed output advances no state label: needs-triage is replaced by escalate to
# human, and the gate writes the
# three-part record: what happened, what was tried and the decision needed.
for case_ in "malformed-prose.txt|not valid JSON" \
  "malformed-bad-values.json|type must be one of bug, feature, chore" \
  "malformed-bad-values.json|crossCutting must be true or false" \
  "malformed-bad-values.json|priority is not a field of the triage output" \
  "malformed-no-question.json|question is required when clarity is needs-info"; do
  recording=${case_%%|*}
  reason=${case_#*|}
  run_gate 1-clear-bug.md "$recording"
  [ "$code" = 1 ] || fail "$recording: the gate exited $code, expected 1"
  [ "$labels" = "escalate to human" ] || fail "$recording: labels are '$labels'"
  case "$ticket" in
    *"### triage-gate, 2026-12-11T09:00:00Z"*"What happened:"*"What was tried:"*"Decision needed:"*) ;;
    *) fail "$recording: no escalation record with its three parts" ;;
  esac
  case "$ticket" in *"$reason"*) ;; *) fail "$recording: the record does not say '$reason'" ;; esac
  case "$ticket" in *'`needs-triage` was replaced by `escalate to human`'*) ;;
    *) fail "$recording: the record does not say what the gate did to the labels" ;; esac
  case "$ticket" in *'replace `escalate to human` with `needs-triage`'*) ;;
    *) fail "$recording: the record does not say how to resume" ;; esac
  assert_provenance "$recording" failed escalated "escalate to human"
done

# A missing output file is malformed output too.
export TRACKER_DIR="$work/missing"
tracker import "$triage/seed/1-clear-bug.md" > /dev/null
ws_run "$triage/checks/triage-gate.sh" 1 "$work/no-such-file.json" > /dev/null 2>&1
code=$?
[ "$code" = 1 ] || fail "missing output: the gate exited $code, expected 1"
[ "$(tracker labels 1 | paste -s -d "|" -)" = "escalate to human" ] || fail "missing output: the ticket did not escalate"

# A person resumes by replacing escalate to human with needs-triage, and triage runs again.
tracker set-labels 1 needs-triage
ws_run "$triage/checks/triage-gate.sh" 1 "$recorded/clear-bug.json" > /dev/null 2>&1 || fail "resume: the gate failed on valid output"
[ "$(tracker labels 1 | paste -s -d "|" -)" = "ready-for-classification|type:bug" ] || fail "resume: the ticket did not reach ready-for-classification"

# The agent's name in the provenance comes from --agent.
export TRACKER_DIR="$work/agent"
tracker import "$triage/seed/1-clear-bug.md" > /dev/null
ws_run "$triage/checks/triage-gate.sh" 1 "$recorded/clear-bug.json" --agent my-triage > /dev/null
tracker show 1 | grep -q -x -F 'agent: my-triage' || fail "--agent does not name the agent in the provenance"

# The schema file the agent is given parses and lists the fields the gate accepts.
schema=$triage/checks/triage-output.schema.json
jq -e '.properties | has("type") and has("clarity") and has("crossCutting") and has("question") and has("rationale")' \
  "$schema" > /dev/null 2>&1 || fail "$schema does not describe the triage output"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "triage tests passed"
