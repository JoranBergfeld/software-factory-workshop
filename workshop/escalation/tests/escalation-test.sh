#!/usr/bin/env bash
# Tests the escalation contract: the limits file, resume by relabel, the recipients
# and the sample hosted workflow.
# Run from anywhere: bash workshop/escalation/tests/escalation-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions of the scripts instead.
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.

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
escalation=workshop/escalation

# The limits file has an entry for every lane, and limit.sh prints it.
for lane in intake specification build test review deploy operate; do
  limit=$(ws_run "$escalation/limit.sh" "$lane" 2>&1)
  code=$?
  [ "$code" = 0 ] || fail "limit.sh $lane exited $code: $limit"
  case "$limit" in '' | *[!0-9]*) fail "limit.sh $lane printed '$limit', not a number" ;; esac
done
[ "$(ws_run "$escalation/limit.sh" build)" = 3 ] || fail "the build limit is not 3"
[ "$(ws_run "$escalation/limit.sh" review)" = 3 ] || fail "the review limit is not 3"

# An unknown lane is a usage error.
ws_run "$escalation/limit.sh" packaging > /dev/null 2>&1
code=$?
[ "$code" = 2 ] || fail "limit.sh for an unknown lane exited $code, not 2"

# A person edits the file, and limit.sh reads the new value.
printf 'intake: 0\nbuild: 5 # raised\n' > "$work/limits.yml"
[ "$(LIMITS_FILE="$work/limits.yml" ws_run "$escalation/limit.sh" build)" = 5 ] ||
  fail "limit.sh does not read an edited limits file"
printf 'build: three\n' > "$work/bad.yml"
LIMITS_FILE="$work/bad.yml" ws_run "$escalation/limit.sh" build > /dev/null 2>&1
code=$?
[ "$code" = 2 ] || fail "limit.sh accepted a limit that is not a number (exit $code)"


# Resume by relabel. An escalated ticket is not eligible for any activity. Replacing
# `escalate to human` with the activity's trigger label makes it eligible again.
export TRACKER_NOW=2026-12-11T09:00:00Z
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }
eligible() { ws_run "$escalation/eligible.sh" "$@" > /dev/null 2>&1; }

for pair in triage:needs-triage classification:ready-for-classification spec-writing:ready-for-spec \
  implementation:ready-for-build review:ready-for-review deployment:ready-for-deploy; do
  activity=${pair%%:*}
  trigger=${pair#*:}
  export TRACKER_DIR="$work/$activity"
  tracker create chore "Escalated in $activity" > /dev/null
  tracker set-labels 1 "escalate to human" type:chore
  eligible 1 "$activity"
  code=$?
  [ "$code" = 1 ] || fail "$activity: an escalated ticket is eligible (exit $code)"
  tracker set-labels 1 "escalate to human" "$trigger" type:chore
  eligible 1 "$activity"
  code=$?
  [ "$code" = 1 ] || fail "$activity: a ticket with both labels is eligible (exit $code)"
  tracker set-labels 1 "$trigger" type:chore
  eligible 1 "$activity"
  code=$?
  [ "$code" = 0 ] || fail "$activity: relabelled to $trigger, the ticket is not eligible (exit $code)"
done
ws_run "$escalation/eligible.sh" 1 packaging > /dev/null 2>&1
code=$?
[ "$code" = 2 ] || fail "eligible.sh for an unknown activity exited $code, not 2"

# escalate.sh is the one command every activity escalates with. It replaces the trigger
# label with escalate to human, keeps the other labels and posts the three-part record
# it reads from stdin.
export TRACKER_DIR="$work/escalate"
tracker create bug "Escalated by the shared command" > /dev/null
tracker set-labels 1 ready-for-build size:small type:bug
record=$'What happened: the check failed.\n\n- detail one\n\nWhat was tried: three retries.\n\nDecision needed: fix it by hand.'
output=$(printf '%s\n' "$record" | ws_run "$escalation/escalate.sh" 1 ready-for-build implementation --by "the implementation agent" 2>&1)
code=$?
[ "$code" = 0 ] || fail "escalate.sh exited $code: $output"
[ "$output" = "ticket 1: ready-for-build -> escalate to human" ] || fail "escalate.sh printed '$output'"
[ "$(tracker labels 1 | paste -s -d '|' -)" = "escalate to human|size:small|type:bug" ] ||
  fail "escalate.sh left the labels '$(tracker labels 1 | paste -s -d '|' -)'"
expected=$'### implementation, 2026-12-11T09:00:00Z\n\nEscalated to a human by the implementation agent.\n\n'"$record"
case "$(tracker show 1)" in *"$expected"*) ;; *) fail "escalate.sh did not post the record as given: $(tracker show 1)" ;; esac

# Without --by the record names its author. A label already there is not doubled.
tracker create chore "Escalated incident" > /dev/null
tracker set-labels 2 "escalate to human" mitigating
printf 'What happened: a.\nWhat was tried: b.\nDecision needed: c.\n' |
  ws_run "$escalation/escalate.sh" 2 mitigating operate-recovery > /dev/null 2>&1
[ "$(tracker labels 2 | paste -s -d '|' -)" = "escalate to human" ] ||
  fail "escalate.sh on an escalated record left '$(tracker labels 2 | paste -s -d '|' -)'"
tracker show 2 | grep -q -x -F 'Escalated to a human by `operate-recovery`.' ||
  fail "escalate.sh without --by does not name the author"

# A record without its three parts in order changes nothing.
for broken in $'What happened: a.\nDecision needed: c.' $'What happened: a.\nWhat was tried:\nDecision needed: c.' \
  $'What was tried: b.\nWhat happened: a.\nDecision needed: c.'; do
  tracker set-labels 1 ready-for-build type:bug
  before=$(tracker show 1)
  printf '%s\n' "$broken" | ws_run "$escalation/escalate.sh" 1 ready-for-build implementation > /dev/null 2>&1
  code=$?
  [ "$code" = 2 ] || fail "escalate.sh with a broken record exited $code, not 2: $broken"
  [ "$(tracker show 1)" = "$before" ] || fail "escalate.sh with a broken record changed the ticket: $broken"
done
ws_run "$escalation/escalate.sh" 1 ready-for-build < /dev/null > /dev/null 2>&1
code=$?
[ "$code" = 2 ] || fail "escalate.sh without an author exited $code, not 2"
printf 'What happened: a.\nWhat was tried: b.\nDecision needed: c.\n' |
  ws_run "$escalation/escalate.sh" 99 ready-for-build implementation > /dev/null 2>&1
code=$?
[ "$code" = 2 ] || fail "escalate.sh for a ticket that does not exist exited $code, not 2"

# Every activity escalates through escalate.sh, in both versions.
for script in workshop/intake/triage/checks/triage-gate workshop/intake/classification/checks/classification-gate \
  workshop/review/review/checks/merge-gate workshop/review/review/checks/record-findings \
  workshop/deploy/release-control/samples/rollout workshop/operate/incident workshop/demo/run-activity \
  workshop/build/implementation/checks/escalate workshop/specification/spec-writing/checks/write-spec; do
  grep -q 'escalation/escalate\.sh' "$script.sh" || fail "$script.sh does not escalate through escalate.sh"
  grep -q 'escalation/escalate\.ps1' "$script.ps1" || fail "$script.ps1 does not escalate through escalate.ps1"
  grep -q 'set-labels[^|]*escalate to human' "$script.sh" && fail "$script.sh sets escalate to human itself"
done

# The whole loop on the Markdown tracker, with the triage schema check: malformed output
# escalates, the gate refuses the escalated ticket, a hand edit of the labels field
# resumes it, and the gate then runs.
triage=workshop/intake/triage
export TRACKER_DIR="$work/resume"
tracker import "$triage/seed/1-clear-bug.md" > /dev/null
ws_run "$triage/checks/triage-gate.sh" 1 "$triage/tests/recorded/malformed-bad-values.json" > /dev/null 2>&1
[ "$(tracker labels 1)" = "escalate to human" ] || fail "resume: the malformed output did not escalate"
output=$(ws_run "$triage/checks/triage-gate.sh" 1 "$triage/tests/recorded/clear-bug.json" 2>&1)
code=$?
[ "$code" = 2 ] || fail "resume: the gate ran on an escalated ticket (exit $code): $output"
[ "$(tracker labels 1)" = "escalate to human" ] || fail "resume: the refused run changed the labels"
case "$output" in *"not eligible"*) ;; *) fail "resume: the refusal does not say why: $output" ;; esac
path=$(tracker path 1)
sed 's/^labels: escalate to human$/labels: needs-triage/' "$path" > "$path.new" && mv "$path.new" "$path"
output=$(ws_run "$triage/checks/triage-gate.sh" 1 "$triage/tests/recorded/clear-bug.json" 2>&1)
code=$?
[ "$code" = 0 ] || fail "resume: after the relabel the gate exited $code: $output"
[ "$(tracker labels 1 | paste -s -d '|' -)" = "ready-for-classification|type:bug" ] ||
  fail "resume: after the relabel the labels are '$(tracker labels 1 | paste -s -d '|' -)'"


# codeowners.md at the root lists the recipients for every lane, and recipients.sh
# prints them as one comma-separated line for a mail step.
if [ -f codeowners.md ]; then
  grep -q -i 'escalate to human' codeowners.md || fail "codeowners.md does not say what it is for"
  recipients=$(ws_run "$escalation/recipients.sh" 2>&1)
  code=$?
  [ "$code" = 0 ] || fail "recipients.sh exited $code: $recipients"
  [ "$recipients" = "owner-one@example.com,owner-two@example.com" ] ||
    fail "recipients.sh printed '$recipients'"
else
  fail "missing file: codeowners.md"
fi
printf '# Owners\n\nNo addresses yet.\n' > "$work/no-owners.md"
CODEOWNERS_FILE="$work/no-owners.md" ws_run "$escalation/recipients.sh" > /dev/null 2>&1
code=$?
[ "$code" = 1 ] || fail "recipients.sh with no addresses exited $code, not 1"


# The sample hosted workflow emails the code owners when the label is applied. It is
# a sample: it sits in workshop/escalation/hosted/, and the checkpoint does not run it.
workflow=$escalation/hosted/escalation-email.yml
if [ -f "$workflow" ]; then
  grep -q -E '^[[:space:]]+types:[[:space:]]*\[labeled\]' "$workflow" || fail "the workflow does not run when a label is applied"
  grep -q -F "github.event.label.name == 'escalate to human'" "$workflow" || fail "the workflow does not check for escalate to human"
  grep -q -F 'workshop/escalation/recipients.sh' "$workflow" || fail "the workflow does not read codeowners.md through recipients.sh"
  grep -q -F 'github.event.issue.html_url' "$workflow" || fail "the workflow does not send a link to the ticket"
  grep -q -F 'secrets.ESCALATION_SMTP_URL' "$workflow" || fail "the workflow does not use the secret ESCALATION_SMTP_URL"
  grep -q -F 'ESCALATION_SMTP_URL' "$escalation/README.md" 2> /dev/null || fail "the README does not document the secret ESCALATION_SMTP_URL"
else
  fail "missing file: $workflow"
fi
[ -e .github/workflows/escalation-email.yml ] && fail "the sample workflow is installed in .github/workflows/"

# The README documents each part of the contract, and the Intake lane README links to it.
if [ -f "$escalation/README.md" ]; then
  for heading in '## When an activity escalates' '## The record' '## Who is told' '## Limits' \
    '## Resume by relabel' '## needs-info is not an escalation' '## Hosted email'; do
    grep -q -x -F "$heading" "$escalation/README.md" || fail "the escalation README has no section: $heading"
  done
else
  fail "missing file: $escalation/README.md"
fi
grep -q -F '](../escalation/README.md)' workshop/intake/README.md || fail "the Intake README does not link to the escalation README"

[ "$failures" -eq 0 ]
