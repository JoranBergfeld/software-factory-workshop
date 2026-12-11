#!/usr/bin/env bash
# Tests the local Markdown tracker through its command line.
# Run from anywhere: bash workshop/tracker/tests/tracker-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell version, tracker.ps1, instead.
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# Each test works in its own empty tracker folder, set with TRACKER_DIR.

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
export TRACKER_DIR="$work/tickets"
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }

# A new ticket is one Markdown file and starts with needs-triage.
id=$(tracker create bug "Basket total ignores quantity")
[ "$id" = 1 ] || fail "create printed '$id', expected 1"
files=$(ls "$TRACKER_DIR")
[ "$files" = "1-basket-total-ignores-quantity.md" ] || fail "create wrote '$files', expected one file 1-basket-total-ignores-quantity.md"
[ "$(tracker labels 1)" = "needs-triage" ] || fail "a new ticket has labels '$(tracker labels 1)', expected needs-triage"
grep -q -F 'title: Basket total ignores quantity' "$TRACKER_DIR"/1-*.md || fail "the ticket file does not hold its title"
grep -q -F '## What happened' "$TRACKER_DIR"/1-*.md || fail "a bug ticket does not start from the bug form"

# The feature and chore forms exist; an unknown form is refused.
[ "$(tracker create feature "Wish list")" = 2 ] || fail "create feature did not print 2"
grep -q -F '## The outcome you want' "$TRACKER_DIR"/2-*.md || fail "a feature ticket does not start from the feature form"
[ "$(tracker create chore "Bump Npgsql")" = 3 ] || fail "create chore did not print 3"
grep -q -F '## What to change' "$TRACKER_DIR"/3-*.md || fail "a chore ticket does not start from the chore form"
tracker create epic "Nope" > /dev/null 2>&1 && fail "create accepted an unknown form"
[ "$(ls "$TRACKER_DIR" | wc -l | tr -d ' ')" = 3 ] || fail "an unknown form left a file behind"

# Labels can be replaced, and a label may contain spaces.
tracker set-labels 1 needs-triage "escalate to human" type:bug || fail "set-labels exited non-zero"
expected=$'needs-triage\nescalate to human\ntype:bug'
[ "$(tracker labels 1)" = "$expected" ] || fail "labels after set-labels are '$(tracker labels 1)'"
tracker set-labels 1 ready-for-classification
[ "$(tracker labels 1)" = "ready-for-classification" ] || fail "set-labels did not replace every label"
tracker set-labels 1
[ -z "$(tracker labels 1)" ] || fail "set-labels with no labels left '$(tracker labels 1)'"

# A comment is appended with its author, and the body stays in place.
echo "Which browser were you using?" | tracker comment 2 triage || fail "comment exited non-zero"
echo "Firefox 140." | tracker comment 2 reporter
ticket=$(cat "$TRACKER_DIR"/2-*.md)
case "$ticket" in
  *"## Comments"*"### triage, "*"Which browser were you using?"*"### reporter, "*"Firefox 140."*) ;;
  *) fail "comments are not appended in order with their authors" ;;
esac
grep -q -F '## The outcome you want' "$TRACKER_DIR"/2-*.md || fail "commenting changed the body"

# A seeded ticket is imported with the next number and starts with needs-triage.
cat > "$work/seed.md" <<'SEED'
---
title: Catalog search is slow
labels: ready-for-build
---

Search takes four seconds.
SEED
[ "$(tracker import "$work/seed.md")" = 4 ] || fail "import did not print 4"
[ "$(tracker labels 4)" = "needs-triage" ] || fail "an imported ticket has labels '$(tracker labels 4)'"
grep -q -F 'Search takes four seconds.' "$TRACKER_DIR"/4-*.md || fail "import lost the body"

# list prints one line per ticket with its labels.
list=$(tracker list)
case "$list" in
  *"4  needs-triage  Catalog search is slow"*) ;;
  *) fail "list does not show ticket 4: $list" ;;
esac

# A ticket is open until it is closed. Closing keeps its labels and comments.
[ "$(tracker state 4)" = open ] || fail "a new ticket has state '$(tracker state 4)', expected open"
tracker set-labels 4 ready-for-deploy
echo "Rolled out." | tracker comment 4 rollout-gate
tracker close 4 || fail "close exited non-zero"
[ "$(tracker state 4)" = closed ] || fail "a closed ticket has state '$(tracker state 4)', expected closed"
[ "$(tracker labels 4)" = ready-for-deploy ] || fail "close changed the labels to '$(tracker labels 4)'"
grep -q -F 'Rolled out.' "$TRACKER_DIR"/4-*.md || fail "close lost the comments"
tracker close 4 || fail "closing a closed ticket exited non-zero"
[ "$(grep -c '^state:' "$TRACKER_DIR"/4-*.md)" = 1 ] || fail "closing twice wrote the state twice"
[ "$(tracker state 3)" = open ] || fail "closing ticket 4 closed ticket 3"

# An unknown ticket is an error.
tracker labels 99 > /dev/null 2>&1 && fail "labels accepted an unknown ticket"
tracker close 99 > /dev/null 2>&1 && fail "close accepted an unknown ticket"

# The tracker reads and writes state labels through the label mapping in the workshop
# configuration: the field it names, and the value each state label is stored as.
# Labels that are not in the mapping are stored as they are.
export TRACKER_DIR="$work/mapped"
export WORKSHOP_CONFIG="$work/config.yml"
cat > "$WORKSHOP_CONFIG" <<'CONFIG'
tracker: markdown
labels:
  field: state
  map:
    "needs-triage": "state/triage"
    "ready-for-classification": "state/classify"
    "escalate to human": "state/human"
CONFIG
tracker create bug "Mapped labels" > /dev/null
mapped=$(cat "$TRACKER_DIR"/1-*.md)
case "$mapped" in
  *$'\nstate: state/triage\n'*) ;;
  *) fail "a new ticket does not store needs-triage as state/triage in the state field: $mapped" ;;
esac
case "$mapped" in
  *$'\nlabels:'*) fail "a ticket has a labels field when the mapping names the state field" ;;
esac
[ "$(tracker labels 1)" = "needs-triage" ] || fail "labels read '$(tracker labels 1)' through the mapping, expected needs-triage"
tracker set-labels 1 ready-for-classification type:bug "escalate to human"
grep -q -x -F 'state: state/classify, type:bug, state/human' "$TRACKER_DIR"/1-*.md ||
  fail "set-labels did not store labels through the mapping: $(grep '^state' "$TRACKER_DIR"/1-*.md)"
expected=$'ready-for-classification\ntype:bug\nescalate to human'
[ "$(tracker labels 1)" = "$expected" ] || fail "labels read '$(tracker labels 1)' after set-labels through the mapping"
case "$(tracker list)" in
  *"1  ready-for-classification, type:bug, escalate to human  Mapped labels"*) ;;
  *) fail "list does not show the state labels through the mapping: $(tracker list)" ;;
esac
unset WORKSHOP_CONFIG

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "tracker tests passed"
