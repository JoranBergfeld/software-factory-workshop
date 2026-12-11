#!/usr/bin/env bash
# Tests the triage lab's extra work: the keyword override and duplicate detection.
# Run from anywhere: bash workshop/intake/triage/tests/extra-work-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model. Each test imports seeded tickets into an empty tracker,
# runs the keyword override and the schema check with a recorded output, and asserts
# the labels and comments the ticket ends with.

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
extra=$triage/seed/extra-work
override=$triage/checks/keyword-override.sh
gate=$triage/checks/triage-gate.sh
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }
labels_of() { tracker labels "$1" | paste -s -d '|' -; }

# Starts a fresh tracker with the given seeds imported, numbered from 1.
fresh() {
  export TRACKER_DIR="$work/$1/tickets"
  shift
  local seed
  for seed in "$@"; do tracker import "$seed" > /dev/null; done
}

# --- Keyword override ---

# The list of risk words is a file a person owns, and it starts with auth, payments
# and schema migration.
words=$triage/checks/risk-words.txt
if [ -f "$words" ]; then
  for word in auth payment 'schema migration'; do
    grep -q -x -F "$word" "$words" || fail "$words does not list '$word'"
  done
  grep -q -i 'a person owns this file' "$words" || fail "$words does not say a person owns it"
else
  fail "missing file: $words"
fi

# A ticket that names a risk word ends cross-cutting, though the recorded agent output
# says it is not. The override changes the output before the gate moves the labels.
fresh payment "$extra/payment-status-page.md"
cp "$recorded/payment-status-page.json" "$work/payment.json"
output=$(ws_run "$override" 1 "$work/payment.json" 2>&1)
code=$?
[ "$code" = 0 ] || fail "payment: the override exited $code: $output"
case "$output" in *"ticket 1: keyword override: crossCutting false -> true (risk word: payment)"*) ;;
  *) fail "payment: the override printed '$output'" ;; esac
[ "$(jq -r .crossCutting "$work/payment.json")" = true ] || fail "payment: the output does not say crossCutting true"
[ "$(jq -r .rationale "$work/payment.json")" = "$(jq -r .rationale "$recorded/payment-status-page.json")" ] ||
  fail "payment: the override changed the agent's rationale"
ws_run "$gate" 1 "$work/payment.json" > /dev/null 2>&1 || fail "payment: the gate refused the overridden output"
[ "$(labels_of 1)" = "ready-for-classification|type:feature|cross-cutting" ] ||
  fail "payment: labels are '$(labels_of 1)'"
ticket=$(tracker show 1)
# The override leaves a comment that keeps what the agent said.
case "$ticket" in
  *"### keyword-override, 2026-12-11T09:00:00Z"*'`payment`, a risk word'*"The agent's output said \`crossCutting: false\`."*) ;;
  *) fail "payment: no comment from keyword-override that keeps the agent's value" ;;
esac
printf '%s\n' "$ticket" | grep -q -E "^Agent output before the override: sha256:[0-9a-f]{64}$" ||
  fail "payment: the override comment has no digest of the agent's output"
[ "$(printf '%s\n' "$ticket" | grep -n 'keyword-override,' | cut -d: -f1)" -lt \
  "$(printf '%s\n' "$ticket" | grep -n 'triage-gate,' | head -1 | cut -d: -f1)" ] 2> /dev/null ||
  fail "payment: the override comment does not come before the gate's"

# Matching ignores case and finds a word at the start of a longer one: auth matches
# Authentication.
fresh auth "$triage/seed/1-clear-bug.md"
printf '\nThe fix must not change Authentication.\n' >> "$(tracker path 1)"
cp "$recorded/clear-bug.json" "$work/auth.json"
output=$(ws_run "$override" 1 "$work/auth.json" 2>&1)
case "$output" in *"(risk word: auth)"*) ;; *) fail "auth: the override printed '$output'" ;; esac

# Only the title and the body count. A risk word in a comment does not.
fresh comment "$triage/seed/1-clear-bug.md"
echo "Could this be a schema migration problem?" | tracker comment 1 someone
cp "$recorded/clear-bug.json" "$work/comment.json"
before=$(cat "$work/comment.json")
output=$(ws_run "$override" 1 "$work/comment.json" 2>&1)
code=$?
[ "$code" = 0 ] || fail "comment: the override exited $code"
[ "$(cat "$work/comment.json")" = "$before" ] || fail "comment: the override changed the output for a word in a comment"
case "$output" in *"ticket 1: no risk word; the output is unchanged"*) ;; *) fail "comment: the override printed '$output'" ;; esac

# A ticket with no risk word: the output and the ticket are left as they were.
fresh clean "$triage/seed/1-clear-bug.md"
cp "$recorded/clear-bug.json" "$work/clean.json"
unchanged=$(tracker show 1)
ws_run "$override" 1 "$work/clean.json" > /dev/null 2>&1 || fail "clean: the override failed"
[ "$(tracker show 1)" = "$unchanged" ] || fail "clean: the override changed the ticket"
cmp -s "$work/clean.json" "$recorded/clear-bug.json" || fail "clean: the override changed the output"

# Output that already says cross-cutting is left alone.
fresh already "$triage/seed/3-cross-cutting-change.md"
cp "$recorded/cross-cutting-change.json" "$work/already.json"
unchanged=$(tracker show 1)
output=$(ws_run "$override" 1 "$work/already.json" 2>&1)
[ "$(tracker show 1)" = "$unchanged" ] || fail "already: the override commented on a ticket the agent called cross-cutting"
cmp -s "$work/already.json" "$recorded/cross-cutting-change.json" || fail "already: the override changed the output"
case "$output" in *"already says crossCutting true"*) ;; *) fail "already: the override printed '$output'" ;; esac

# Malformed output is left for the schema check, which escalates it.
fresh malformed "$extra/payment-status-page.md"
cp "$recorded/malformed-prose.txt" "$work/prose.txt"
ws_run "$override" 1 "$work/prose.txt" > /dev/null 2>&1 || fail "malformed: the override failed on prose"
cmp -s "$work/prose.txt" "$recorded/malformed-prose.txt" || fail "malformed: the override changed prose output"
ws_run "$gate" 1 "$work/prose.txt" > /dev/null 2>&1
[ "$(labels_of 1)" = "escalate to human" ] || fail "malformed: labels are '$(labels_of 1)'"

# RISK_WORDS names another list. A list with a line that is not a plain word is refused.
fresh list "$triage/seed/1-clear-bug.md"
printf '# a test list\nnegative\n' > "$work/words.txt"
cp "$recorded/clear-bug.json" "$work/list.json"
output=$(RISK_WORDS="$work/words.txt" ws_run "$override" 1 "$work/list.json" 2>&1)
case "$output" in *"(risk word: negative)"*) ;; *) fail "RISK_WORDS: the override printed '$output'" ;; esac
printf 'pay.*\n' > "$work/bad-words.txt"
cp "$recorded/clear-bug.json" "$work/bad.json"
RISK_WORDS="$work/bad-words.txt" ws_run "$override" 1 "$work/bad.json" > /dev/null 2>&1
code=$?
[ "$code" = 2 ] || fail "bad list: the override exited $code, expected 2"
cmp -s "$work/bad.json" "$recorded/clear-bug.json" || fail "bad list: the override changed the output"

# Usage errors exit 2.
ws_run "$override" > /dev/null 2>&1
[ $? = 2 ] || fail "no arguments: the override did not exit 2"
ws_run "$override" 99 "$work/clean.json" > /dev/null 2>&1
[ $? = 2 ] || fail "no such ticket: the override did not exit 2"

# --- Duplicate detection ---

# The sample is a version of the triage agent that compares a ticket with the open
# tickets before it decides, and keeps the output format the gate checks.
sample=$triage/samples/triage-duplicates.agent.md
if [ -f "$sample" ]; then
  sed -n '2p' "$sample" | grep -q -x -F 'name: triage' || fail "$sample is not named triage"
  for phrase in 'workshop/tracker/tickets/' 'duplicate' 'needs-info' 'triage-output.schema.json'; do
    grep -q -F "$phrase" "$sample" || fail "$sample does not mention $phrase"
  done
else
  fail "missing file: $sample"
fi

# The seeded duplicate reports the clear bug again in other words. With the three
# triage seeds imported first, it is ticket 4. The recorded output of the sample agent
# holds it on needs-info and asks the reporter whether it is ticket 1.
fresh duplicate "$triage"/seed/[0-9]-*.md "$extra/duplicate-catalog-paging.md"
[ "$(tracker show 4 | sed -n 's/^title: //p')" = "Catalog page shows an error when I go back past the first page" ] ||
  fail "duplicate: ticket 4 is not the seeded duplicate"
ws_run "$gate" 1 "$recorded/clear-bug.json" > /dev/null 2>&1
output=$(ws_run "$gate" 4 "$recorded/duplicate-of-1.json" 2>&1)
code=$?
[ "$code" = 0 ] || fail "duplicate: the gate exited $code: $output"
[ "$(labels_of 4)" = "needs-info" ] || fail "duplicate: labels are '$(labels_of 4)'"
case "$(tracker show 4)" in
  *"### triage, 2026-12-11T09:00:00Z"*"Question for the reporter:"*"ticket 1"*) ;;
  *) fail "duplicate: no question to the reporter that names ticket 1" ;;
esac
tracker show 4 | grep -q -E '^rationale: .*duplicate of ticket 1' || fail "duplicate: the provenance rationale does not name ticket 1"
[ "$(labels_of 1)" = "ready-for-classification|type:bug" ] || fail "duplicate: ticket 1 changed: '$(labels_of 1)'"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "triage extra work tests passed"
