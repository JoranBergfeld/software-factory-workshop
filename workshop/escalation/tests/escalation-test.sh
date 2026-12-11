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

# The whole loop on the Markdown tracker, with the triage schema gate: malformed output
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
