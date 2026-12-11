#!/usr/bin/env bash
# Tests the classification schema check and the size override on the seeded tickets
# from the triage lab, with recorded agent output.
# Run from anywhere: bash workshop/intake/classification/tests/classification-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model. Each test imports a seeded ticket into an empty tracker,
# triages it with the triage lab's recorded output, runs the classification gate with
# a recorded output, and asserts the labels, the comments and the log the ticket ends with.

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
classification=workshop/intake/classification
recorded=$classification/tests/recorded
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }
labels_of() { tracker labels "$1" | paste -s -d '|' -; }

# Imports a triage seed into a fresh tracker as ticket 1 and triages it with the
# triage lab's recorded output. Each call gets its own tracker and its own log.
triaged() {
  local seed=$1 triage_recording=$2 name=$3
  export TRACKER_DIR="$work/$name/tickets"
  export SIZE_LOG="$work/$name/predicted-vs-actual.tsv"
  rm -rf "$work/$name"
  mkdir -p "$work/$name"
  : > "$SIZE_LOG"
  tracker import "$triage/seed/$seed" > /dev/null
  ws_run "$triage/checks/triage-gate.sh" 1 "$triage/tests/recorded/$triage_recording" > /dev/null
}

# Runs the classification gate on ticket 1 with a recorded output.
# Leaves the gate's output in $output, its exit code in $code, the ticket in $ticket.
classify() {
  output=$(ws_run "$classification/checks/classification-gate.sh" 1 "$recorded/$1" 2>&1)
  code=$?
  ticket=$(tracker show 1)
  labels=$(labels_of 1)
}

# The clear small bug: size:small and ready-for-build.
triaged 1-clear-bug.md clear-bug.json clear-bug
classify clear-bug.json
[ "$code" = 0 ] || fail "clear bug: the gate exited $code: $output"
[ "$labels" = "ready-for-build|type:bug|size:small" ] || fail "clear bug: labels are '$labels'"
case "$output" in *"ticket 1: ready-for-classification -> ready-for-build (size:small)"*) ;;
  *) fail "clear bug: the gate printed '$output'" ;; esac


# Every gated run leaves a provenance comment that names the activity, the agent, the
# gate result, the decision, the predicted size, the labels before and after and the output.
assert_provenance() {
  local name=$1 gate=$2 decision=$3 before=$4 after=$5
  local block
  block=$(printf '%s\n' "$ticket" | awk '/^### classification-gate, / { found = 1 } found && /^```provenance$/ { inside = 1; next } inside && /^```$/ { exit } inside')
  [ -n "$block" ] || { fail "$name: no classification provenance comment"; return; }
  for line in "activity: classification" "agent: classification" "schema-check: $gate" "decision: $decision" \
    "labels-before: $before" "labels-after: $after" "at: 2026-12-11T09:00:00Z"; do
    printf '%s\n' "$block" | grep -q -x -F "$line" || fail "$name: provenance has no line '$line'"
  done
  printf '%s\n' "$block" | grep -q -E '^output: sha256:[0-9a-f]{64}$' || fail "$name: provenance has no output digest"
}

# The agent's prediction is posted as a comment in its name.
case "$ticket" in
  *"### classification, 2026-12-11T09:00:00Z"*"Size prediction: small"*"Route: build"*"Examples: PP-03"*) ;;
  *) fail "clear bug: no prediction comment from the agent" ;;
esac
assert_provenance "clear bug" passed ready-for-build "ready-for-classification, type:bug" "ready-for-build, type:bug, size:small"
grep -q -x -F 'size: small' <<< "$ticket" || fail "clear bug: provenance does not record the predicted size"

# The cross-cutting change: a size label and ready-for-spec.
triaged 3-cross-cutting-change.md cross-cutting-change.json cross-cutting
classify cross-cutting-change.json
[ "$code" = 0 ] || fail "cross-cutting change: the gate exited $code: $output"
[ "$labels" = "ready-for-spec|type:chore|cross-cutting|size:large" ] || fail "cross-cutting change: labels are '$labels'"
assert_provenance "cross-cutting change" passed ready-for-spec \
  "ready-for-classification, type:chore, cross-cutting" "ready-for-spec, type:chore, cross-cutting, size:large"


# The vague feature waits on its reporter. Classification does not run on a ticket
# without ready-for-classification: even a valid output changes nothing.
triaged 2-vague-feature.md vague-feature.json vague-feature
unchanged=$(tracker show 1)
classify clear-bug.json
[ "$code" = 2 ] || fail "vague feature: the gate exited $code, expected 2"
[ "$labels" = "needs-info" ] || fail "vague feature: labels are '$labels'"
[ "$ticket" = "$unchanged" ] || fail "vague feature: the gate changed the ticket"
case "$output" in *"ticket 1 is not eligible for classification: it does not carry ready-for-classification."*) ;;
  *) fail "vague feature: the gate printed '$output'" ;; esac
[ -s "$SIZE_LOG" ] && fail "vague feature: the gate wrote to the log"


# Small work whose acceptance criteria are unclear goes to Specification, which writes
# them into the ticket. The agent says so with acceptanceCriteria: unclear.
triaged 1-clear-bug.md clear-bug.json small-unclear
classify small-unclear-criteria.json
[ "$code" = 0 ] || fail "small, unclear criteria: the gate exited $code: $output"
[ "$labels" = "ready-for-spec|type:bug|size:small" ] || fail "small, unclear criteria: labels are '$labels'"
case "$output" in *"ticket 1: ready-for-classification -> ready-for-spec (size:small)"*) ;;
  *) fail "small, unclear criteria: the gate printed '$output'" ;; esac
case "$ticket" in *"Acceptance criteria: unclear"*) ;; *) fail "small, unclear criteria: the prediction does not say the criteria are unclear" ;; esac

# Malformed output advances no state label: ready-for-classification is replaced by
# escalate to human, and the gate writes the three-part record. No size label is set
# and the log is not touched.
for case_ in "1-clear-bug.md|clear-bug.json|malformed-prose.txt|not valid JSON" \
  "1-clear-bug.md|clear-bug.json|malformed-bad-values.json|size must be one of small, medium, large" \
  "1-clear-bug.md|clear-bug.json|malformed-bad-values.json|route must be build or spec" \
  "1-clear-bug.md|clear-bug.json|malformed-bad-values.json|acceptanceCriteria must be clear or unclear" \
  "1-clear-bug.md|clear-bug.json|malformed-bad-values.json|priority is not a field of the classification output" \
  "1-clear-bug.md|clear-bug.json|malformed-medium-to-build.json|route must be spec when the size is medium" \
  "1-clear-bug.md|clear-bug.json|malformed-small-to-spec.json|route must be build for a small ticket that is not cross-cutting and has clear acceptance criteria" \
  "1-clear-bug.md|clear-bug.json|malformed-unclear-to-build.json|route must be spec when the acceptance criteria are unclear" \
  "3-cross-cutting-change.md|cross-cutting-change.json|malformed-cross-cutting-to-build.json|route must be spec for a cross-cutting ticket"; do
  IFS='|' read -r seed triage_recording recording reason <<< "$case_"
  triaged "$seed" "$triage_recording" malformed
  kept=$(labels_of 1 | sed 's/^ready-for-classification//; s/^|//')
  classify "$recording"
  [ "$code" = 1 ] || fail "$recording: the gate exited $code, expected 1"
  [ "$labels" = "escalate to human${kept:+|$kept}" ] || fail "$recording: labels are '$labels'"
  case "$ticket" in
    *"### classification-gate, 2026-12-11T09:00:00Z"*"What happened:"*"What was tried:"*"Decision needed:"*) ;;
    *) fail "$recording: no escalation record with its three parts" ;;
  esac
  case "$ticket" in *"$reason"*) ;; *) fail "$recording: the record does not say '$reason'" ;; esac
  case "$ticket" in *'`ready-for-classification` was replaced by `escalate to human`'*) ;;
    *) fail "$recording: the record does not say what the gate did to the labels" ;; esac
  case "$ticket" in *'replace `escalate to human` with `ready-for-classification`'*) ;;
    *) fail "$recording: the record does not say how to resume" ;; esac
  case "$ticket" in *"### classification, "*) fail "$recording: the agent's prediction was posted" ;; esac
  [ -s "$SIZE_LOG" ] && fail "$recording: the gate wrote to the log"
  assert_provenance "$recording" failed escalated "ready-for-classification${kept:+, ${kept//|/, }}" \
    "escalate to human${kept:+, ${kept//|/, }}"
done

# A person resumes by replacing escalate to human with ready-for-classification.
tracker set-labels 1 ready-for-classification type:chore cross-cutting
classify cross-cutting-change.json
[ "$labels" = "ready-for-spec|type:chore|cross-cutting|size:large" ] || fail "resume: labels are '$labels'"


# A size override: a person replaces the size label after the fact. The label changes,
# one line is appended to the predicted-versus-actual log, and the agent's comment
# stays as it was. Everything the ticket held before, apart from its labels line, is
# still there unchanged.
override() {
  output=$(ws_run "$classification/checks/size-override.sh" "$@" 2>&1)
  code=$?
  labels=$(labels_of 1)
}
without_labels() { grep -v '^labels: '; }
triaged 1-clear-bug.md clear-bug.json override
classify clear-bug.json
before_override=$(tracker show 1 | without_labels)
TRACKER_NOW=2026-12-12T10:00:00Z override 1 medium --by maria
[ "$code" = 0 ] || fail "size override: exited $code: $output"
[ "$labels" = "ready-for-build|type:bug|size:medium" ] || fail "size override: labels are '$labels'"
after_override=$(tracker show 1 | without_labels)
case "$after_override" in "$before_override"*) ;;
  *) fail "size override: the ticket's earlier text, with the agent's comment, changed" ;; esac
case "$after_override" in *"### maria, 2026-12-12T10:00:00Z"*"Size override: small -> medium"*) ;;
  *) fail "size override: no comment records the override" ;; esac
expected_line=$(printf '%s\t%s\t%s\t%s\t%s\t%s\t%s' 2026-12-12T10:00:00Z 1 bug small medium size-override maria)
[ "$(cat "$SIZE_LOG")" = "$expected_line" ] || fail "size override: the log holds '$(cat "$SIZE_LOG")'"
case "$output" in *"ticket 1: size:small -> size:medium (size override, predicted small)"*) ;;
  *) fail "size override: printed '$output'" ;; esac

# A second override appends a second line. The predicted size is still the agent's.
TRACKER_NOW=2026-12-13T10:00:00Z override 1 large --by maria
[ "$labels" = "ready-for-build|type:bug|size:large" ] || fail "second override: labels are '$labels'"
[ "$(wc -l < "$SIZE_LOG" | tr -d ' ')" = 2 ] || fail "second override: the log does not have two lines"
[ "$(tail -n 1 "$SIZE_LOG" | cut -f 4,5)" = "$(printf 'small\tlarge')" ] ||
  fail "second override: the last line is '$(tail -n 1 "$SIZE_LOG")'"

# Overriding with the size the ticket already has changes nothing.
unchanged=$(tracker show 1)
override 1 large --by maria
[ "$code" = 2 ] || fail "same size: exited $code, expected 2"
[ "$(tracker show 1)" = "$unchanged" ] || fail "same size: the ticket changed"
[ "$(wc -l < "$SIZE_LOG" | tr -d ' ')" = 2 ] || fail "same size: the log changed"

# A ticket classification never sized has no prediction to override.
triaged 2-vague-feature.md vague-feature.json no-prediction
unchanged=$(tracker show 1)
override 1 small --by maria
[ "$code" = 2 ] || fail "no prediction: exited $code, expected 2"
[ "$(tracker show 1)" = "$unchanged" ] || fail "no prediction: the ticket changed"
[ -s "$SIZE_LOG" ] && fail "no prediction: the log changed"

# An unknown size is a usage error.
triaged 1-clear-bug.md clear-bug.json bad-size
classify clear-bug.json
override 1 huge --by maria
[ "$code" = 2 ] || fail "unknown size: exited $code, expected 2"
[ "$labels" = "ready-for-build|type:bug|size:small" ] || fail "unknown size: labels are '$labels'"

# The log in the folder starts empty and is not ignored by git.
log=$classification/predicted-vs-actual.tsv
[ -f "$log" ] || fail "$log does not exist"
[ -s "$log" ] && fail "$log is not empty"
git check-ignore -q "$log" 2> /dev/null && fail "$log is ignored by git"


# A missing output file is malformed output too.
triaged 1-clear-bug.md clear-bug.json missing
output=$(ws_run "$classification/checks/classification-gate.sh" 1 "$work/no-such-file.json" 2>&1)
code=$?
[ "$code" = 1 ] || fail "missing output: the gate exited $code, expected 1"
[ "$(labels_of 1)" = "escalate to human|type:bug" ] || fail "missing output: the ticket did not escalate"

# The agent's name in the comment and the provenance comes from --agent.
triaged 1-clear-bug.md clear-bug.json agent
ws_run "$classification/checks/classification-gate.sh" 1 "$recorded/clear-bug.json" --agent my-classifier > /dev/null
tracker show 1 | grep -q -x -F 'agent: my-classifier' || fail "--agent does not name the agent in the provenance"
tracker show 1 | grep -q '^### my-classifier, ' || fail "--agent does not name the author of the prediction comment"

# The schema file the agent is given parses and lists the fields the gate accepts.
schema=$classification/checks/classification-output.schema.json
jq -e '.properties | has("size") and has("route") and has("acceptanceCriteria") and has("examples") and has("rationale")' \
  "$schema" > /dev/null 2>&1 || fail "$schema does not describe the classification output"

# The sample agent and the planning-poker examples it reads are in the folder, and every
# example id a recorded output cites is one of them.
sample=$classification/samples/classification.agent.md
[ -f "$sample" ] || fail "missing sample agent: $sample"
grep -q -x -F 'name: classification' "$sample" 2> /dev/null || fail "$sample is not named classification"
poker=$classification/seed/planning-poker.md
[ -f "$poker" ] || fail "missing planning-poker examples: $poker"
grep -q -F 'seed/planning-poker.md' "$sample" 2> /dev/null || fail "$sample does not point to the planning-poker examples"
for id in $(jq -r '.examples[]?' "$recorded"/*.json 2> /dev/null | tr -d '\r' | sort -u); do
  grep -q -E "^\| $id \|" "$poker" 2> /dev/null || fail "a recorded output cites $id, which is not in $poker"
done


# A ticket that carries escalate to human is not eligible, even with ready-for-classification.
triaged 1-clear-bug.md clear-bug.json escalated
tracker set-labels 1 "escalate to human" ready-for-classification type:bug
unchanged=$(tracker show 1)
classify clear-bug.json
[ "$code" = 2 ] || fail "escalated ticket: the gate exited $code, expected 2"
[ "$ticket" = "$unchanged" ] || fail "escalated ticket: the gate changed the ticket"
case "$output" in *"it carries escalate to human"*) ;; *) fail "escalated ticket: the gate printed '$output'" ;; esac

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "classification tests passed"
