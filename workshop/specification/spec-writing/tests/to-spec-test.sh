#!/usr/bin/env bash
# Tests the to-spec lab without a model: the sample to-spec skill, what its recorded
# drafts do to a ticket when they are written the way the skill writes them, approval,
# and resizing.
# Run from anywhere: bash workshop/specification/spec-writing/tests/to-spec-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.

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
export SIZE_LOG="$work/predicted-vs-actual.tsv"
activity=workshop/specification/spec-writing
sample=$activity/samples/to-spec/SKILL.md
seed=$activity/seed/out-of-stock-item.md
recorded=$activity/tests/recorded
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }
labels() { tracker labels "$1" | paste -s -d '|' -; }

# Starts a fresh tracker with the seeded ticket as ticket 1, on the labels
# Classification would have left on it.
fresh() {
  export TRACKER_DIR="$work/tickets-$1"
  rm -rf "$TRACKER_DIR"
  : > "$SIZE_LOG"
  tracker import "$seed" > /dev/null
  tracker set-labels 1 ready-for-spec size:medium type:feature
}

# Writes a recorded draft into ticket 1 with the command the sample skill names.
draft() {
  command=$(printf '%s\n' "$skill_body" | grep -E '^bash workshop/specification/spec-writing/checks/write-spec\.sh ' | head -1)
  command=$(printf '%s' "${command% <<*}" | sed 's/<number>/1/')
  # The command is split into words on purpose: the script path and its arguments.
  ws_run ${command#bash } < "$1"
}

[ -f "$sample" ] || { echo "FAIL: missing file: $sample"; exit 1; }
skill_front=$(tr -d '\r' < "$sample" | awk 'NR == 1 && $0 == "---" { inside = 1; next } inside && $0 == "---" { exit } inside')
skill_body=$(tr -d '\r' < "$sample" | awk 'NR == 1 && $0 == "---" { part = 1; next } part == 1 && $0 == "---" { part = 2; next } part == 2')

# The skill is to-spec, in a folder of the same name, and it has a description.
printf '%s\n' "$skill_front" | grep -q -x 'name: to-spec' || fail "the sample skill is not named to-spec"
printf '%s\n' "$skill_front" | grep -q '^description: ..' || fail "the sample skill has no description"

# It reads the ticket and writes the draft. It names no command that changes a label,
# comments, approves or resizes.
commands=$(printf '%s\n' "$skill_body" | grep -o -E 'tracker\.sh [a-z-]+' | sort -u | paste -s -d ' ' -)
[ "$commands" = "tracker.sh labels tracker.sh show" ] || fail "the sample names tracker commands other than show and labels: $commands"
for forbidden in approve.sh resize.sh set-labels; do
  printf '%s\n' "$skill_body" | grep -q -F "$forbidden" && fail "the sample skill names $forbidden"
done
printf '%s\n' "$skill_body" | grep -q -x -F "bash workshop/specification/spec-writing/checks/write-spec.sh <number> <<'SPEC'" ||
  fail "the sample skill does not write its draft with write-spec.sh"
printf '%s\n' "$skill_body" | grep -q -F 'spec-template.md' || fail "the sample skill does not read the spec template"

# The name does not collide with anything eShop ships: its skills under .github/skills/,
# and any file outside workshop/. The participant's activated copy is not a collision.
clash=$(git ls-files | grep -v -e '^workshop/' -e '^\.github/skills/to-spec/' | grep -i -E '(^|/)to-spec([./]|$)')
[ -z "$clash" ] || fail "to-spec collides with $clash"
for skill in .github/skills/*/SKILL.md; do
  [ -f "$skill" ] || continue
  [ "$skill" = .github/skills/to-spec/SKILL.md ] && continue
  tr -d '\r' < "$skill" | grep -q -x "name: to-spec" && fail "to-spec collides with $skill"
done

# A draft that passes the build-ready check, once approved, moves the ticket to ready-for-build.
fresh approved
draft "$recorded/out-of-stock-draft.md" > /dev/null || fail "writing the recorded draft failed"
[ "$(labels 1)" = "ready-for-spec|size:medium|type:feature" ] || fail "writing the draft changed the labels: $(labels 1)"
output=$(ws_run "$activity/checks/approve.sh" 1 --by ana 2>&1)
code=$?
[ "$code" = 0 ] || fail "approving a build-ready draft exited $code: $output"
[ "$(labels 1)" = "ready-for-build|size:medium|type:feature" ] || fail "an approved build-ready draft ended on: $(labels 1)"
printf '%s\n' "$output" | grep -q -x -F "ticket 1: ready-for-spec -> ready-for-build (approved by ana)" ||
  fail "approval did not print the label change: $output"
case "$(tracker show 1)" in *"### ana, 2026-12-11T09:00:00Z"*"Approved the spec"*"does not set priority"*) ;;
  *) fail "approval left no comment in the approver's name that says it sets no priority" ;; esac
tracker labels 1 | grep -q -i 'priority' && fail "approval set a priority label"

# The critic reviews the draft before approval. Its recorded critique of the draft,
# posted the way spec-critic posts it, changes no label.
fresh critique
draft "$recorded/out-of-stock-draft.md" > /dev/null
tracker comment 1 spec-critic < "$recorded/out-of-stock-draft-critique.md"
[ "$(labels 1)" = "ready-for-spec|size:medium|type:feature" ] || fail "the critique of the draft changed the labels: $(labels 1)"
grep -q -x -F "Verifiable criteria: 3 of 4" "$recorded/out-of-stock-draft-critique.md" ||
  fail "the recorded critique of the draft has no 'Verifiable criteria: 3 of 4' line"
ws_run "$activity/checks/build-ready.sh" 1 > /dev/null || fail "the critique broke the build-ready check on the draft"

# A draft that fails the build-ready check is not moved to ready-for-build, even when
# a person approves it. The check's lines say why, and the ticket is as it was.
fresh unlinked
draft "$recorded/out-of-stock-draft-unlinked.md" > /dev/null || fail "writing the unlinked draft failed"
before=$(tracker show 1)
output=$(ws_run "$activity/checks/approve.sh" 1 --by ana 2>&1)
code=$?
[ "$code" = 1 ] || fail "approving a draft that fails the build-ready check exited $code, expected 1"
[ "$(labels 1)" = "ready-for-spec|size:medium|type:feature" ] || fail "an approved draft that is not build-ready ended on: $(labels 1)"
[ "$(tracker show 1)" = "$before" ] || fail "approving a draft that is not build-ready changed the ticket"
for line in "ticket 1: build-ready check failed" "- the Ticket section is not filled" "ticket 1: not approved, it stays on ready-for-spec"; do
  printf '%s\n' "$output" | grep -q -x -F -- "$line" || fail "a failed approval did not print '$line': $output"
done

# The seeded ticket has no spec until the drafter writes one, and cannot be approved.
fresh seed
ws_run "$activity/checks/build-ready.sh" 1 | grep -q -x -F -- '- the ticket has no spec: there is no "## Spec" section' ||
  fail "the seeded ticket already has a spec"
ws_run "$activity/checks/approve.sh" 1 --by ana > /dev/null 2>&1
[ $? = 1 ] || fail "approving the seeded ticket without a spec did not exit 1"

# Large and cross-cutting work gets a Wayfinder map. Its short spec is not approved.
for extra in size:large cross-cutting; do
  fresh "wayfinder-${extra/:/-}"
  draft "$recorded/out-of-stock-draft.md" > /dev/null
  if [ "$extra" = size:large ]; then set_to="ready-for-spec size:large type:feature"; else set_to="ready-for-spec size:medium type:feature cross-cutting"; fi
  tracker set-labels 1 $set_to
  output=$(ws_run "$activity/checks/approve.sh" 1 --by ana 2>&1)
  code=$?
  [ "$code" = 1 ] || fail "$extra: approval exited $code, expected 1"
  [ "$(labels 1 | tr '|' ' ')" = "$set_to" ] || fail "$extra: approval changed the labels: $(labels 1)"
  printf '%s\n' "$output" | grep -q -F "Wayfinder map" || fail "$extra: approval did not name the Wayfinder map: $output"
done

# Approval only applies to a ticket on ready-for-spec, and needs a name.
fresh not-on-spec
draft "$recorded/out-of-stock-draft.md" > /dev/null
tracker set-labels 1 ready-for-build size:medium type:feature
ws_run "$activity/checks/approve.sh" 1 --by ana > /dev/null 2>&1
[ $? = 2 ] || fail "approving a ticket that is not on ready-for-spec did not exit 2"
ws_run "$activity/checks/approve.sh" 1 > /dev/null 2>&1
[ $? = 2 ] || fail "approval without --by did not exit 2"

# The draft goes into the body, before the comments, and a redraft replaces it.
fresh placement
echo "A comment from before the draft." | tracker comment 1 ana
draft "$recorded/out-of-stock-draft-unlinked.md" > /dev/null
draft "$recorded/out-of-stock-draft.md" > /dev/null
path=$(tracker path 1)
[ "$(grep -c -x '## Spec' "$path")" = 1 ] || fail "a redraft left more than one spec in the ticket"
grep -q -F 'The web app'"'"'s catalog page and item page.' "$path" && fail "a redraft kept the earlier draft's text"
spec_line=$(grep -n -x '## Spec' "$path" | cut -d: -f1)
comments_line=$(grep -n -x '## Comments' "$path" | cut -d: -f1)
[ "$spec_line" -lt "$comments_line" ] || fail "the draft is not before the comments"
grep -q -x -F 'A comment from before the draft.' "$path" || fail "writing the draft lost a comment"
grep -q -x -F "Customers see that an item is out of stock before they add it to the shopping bag, and cannot add it." "$path" ||
  fail "writing the draft lost the ticket's own text"
ws_run "$activity/checks/build-ready.sh" 1 > /dev/null || fail "the redrafted ticket does not pass the build-ready check"

# The drafter writes only into a ticket on ready-for-spec, and only a spec.
fresh write-guards
tracker set-labels 1 needs-triage
before=$(tracker show 1)
ws_run "$activity/checks/write-spec.sh" 1 < "$recorded/out-of-stock-draft.md" > /dev/null 2>&1
[ $? = 2 ] || fail "writing a spec into a ticket that is not on ready-for-spec did not exit 2"
tracker set-labels 1 ready-for-spec size:medium type:feature
before=$(tracker show 1)
echo "Some text that is not a spec." | ws_run "$activity/checks/write-spec.sh" 1 > /dev/null 2>&1
[ $? = 2 ] || fail "writing text without a \"## Spec\" heading did not exit 2"
[ "$(tracker show 1)" = "$before" ] || fail "a refused write changed the ticket"

# The rounds between the drafter and spec-critic are limited by Specification's limit
# in workshop/escalation/limits.yml. A draft written after more critiques than the limit
# escalates instead: the draft is not written, escalate to human replaces
# ready-for-spec, and the record says why. A person resumes by relabelling.
round_draft() {
  output=$(ws_run "$activity/checks/write-spec.sh" 1 < "$recorded/$1" 2>&1)
  code=$?
}
critique() { tracker comment 1 spec-critic < "$recorded/out-of-stock-draft-critique.md"; }
printf 'specification: 1\n' > "$work/limits.yml"
fresh round-limit
export LIMITS_FILE="$work/limits.yml"
round_draft out-of-stock-draft.md
[ "$code" = 0 ] || fail "round limit: the first draft exited $code: $output"
critique
round_draft out-of-stock-draft.md
[ "$code" = 0 ] || fail "round limit: the redraft within the limit exited $code: $output"
critique
before_spec=$(tracker show 1 | sed -n '/^## Spec$/,/^## Comments$/p')
round_draft out-of-stock-small-draft.md
[ "$code" = 1 ] || fail "round limit: the draft past the limit exited $code, expected 1: $output"
[ "$(labels 1)" = "escalate to human|size:medium|type:feature" ] || fail "round limit: labels are '$(labels 1)'"
printf '%s\n' "$output" | grep -q -x -F "ticket 1: ready-for-spec -> escalate to human (round limit 1 reached)" ||
  fail "round limit: printed '$output'"
[ "$(tracker show 1 | sed -n '/^## Spec$/,/^## Comments$/p')" = "$before_spec" ] || fail "round limit: the draft past the limit was written"
ticket=$(tracker show 1)
parts=$(printf '%s\n' "$ticket" | grep -E '^(What happened|What was tried|Decision needed): .' | cut -d : -f 1 | paste -s -d '|' -)
[ "$parts" = "What happened|What was tried|Decision needed" ] || fail "round limit: the record's parts are '$parts'"
case "$ticket" in *"replace \`escalate to human\` with \`ready-for-spec\`"*) ;; *) fail "round limit: the record does not say how to resume" ;; esac
# Relabelled, the drafter starts counting again.
tracker set-labels 1 ready-for-spec size:medium type:feature
round_draft out-of-stock-draft.md
[ "$code" = 0 ] || fail "round limit: after the relabel the draft exited $code: $output"
unset LIMITS_FILE
# The limit in limits.yml is 2: two critiques still allow a redraft.
fresh round-limit-default
round_draft out-of-stock-draft.md
critique
critique
round_draft out-of-stock-draft.md
[ "$code" = 0 ] || fail "round limit 2: a redraft after two critiques exited $code: $output"

# A resize in either direction replaces the size label, keeps the ticket on
# ready-for-spec, and appends one line to the predicted-versus-actual log.
tab=$(printf '\t')
for case in "large:Wayfinder map" "small:acceptance criteria"; do
  size=${case%%:*}
  next=${case#*:}
  fresh "resize-$size"
  output=$(ws_run "$activity/checks/resize.sh" 1 "$size" --by ana 2>&1)
  code=$?
  [ "$code" = 0 ] || fail "resize to $size exited $code: $output"
  [ "$(labels 1)" = "ready-for-spec|size:$size|type:feature" ] || fail "resize to $size ended on: $(labels 1)"
  printf '%s\n' "$output" | grep -q -x -F "ticket 1: size:medium -> size:$size (spec resize, predicted medium)" ||
    fail "resize to $size did not print the size change: $output"
  printf '%s\n' "$output" | grep -q -F "$next" || fail "resize to $size did not say what the ticket gets next: $output"
  expected="2026-12-11T09:00:00Z${tab}1${tab}feature${tab}medium${tab}${size}${tab}spec-resize${tab}ana"
  [ "$(cat "$SIZE_LOG")" = "$expected" ] || fail "resize to $size logged '$(cat "$SIZE_LOG")', expected '$expected'"
  case "$(tracker show 1)" in *"### ana, 2026-12-11T09:00:00Z"*"Spec resize: medium -> $size."*) ;;
    *) fail "resize to $size left no comment in the person's name" ;; esac
done

# The predicted size in the log is the classification agent's, when the ticket has one,
# even after a size override changed the label.
fresh resize-predicted
printf 'Classified.\n\n```provenance\nschema-check: passed\nsize: small\n```\n' | tracker comment 1 classification-gate
ws_run "$activity/checks/resize.sh" 1 large --by ana > /dev/null 2>&1 || fail "resize after a classification failed"
[ "$(cut -f 4,5 "$SIZE_LOG")" = "small${tab}large" ] || fail "resize after a classification logged: $(cat "$SIZE_LOG")"

# A second resize of a ticket that classification did not size keeps the predicted
# size of the first, the size the ticket had before any resize.
fresh resize-twice
ws_run "$activity/checks/resize.sh" 1 large --by ana > /dev/null 2>&1
output=$(ws_run "$activity/checks/resize.sh" 1 small --by ana 2>&1)
printf '%s\n' "$output" | grep -q -x -F "ticket 1: size:large -> size:small (spec resize, predicted medium)" ||
  fail "a second resize did not keep the first predicted size: $output"
[ "$(cut -f 4,5 "$SIZE_LOG" | paste -s -d '|' -)" = "medium${tab}large|medium${tab}small" ] ||
  fail "two resizes logged: $(cat "$SIZE_LOG")"

# A resize to the size the ticket has, to no size, or of a ticket outside
# Specification changes nothing.
fresh resize-guards
before=$(tracker show 1)
for args in "1 medium --by ana" "1 huge --by ana" "1 large"; do
  ws_run "$activity/checks/resize.sh" $args > /dev/null 2>&1
  [ $? = 2 ] || fail "resize.sh $args did not exit 2"
done
tracker set-labels 1 ready-for-build size:medium type:feature
before=$(tracker show 1)
ws_run "$activity/checks/resize.sh" 1 large --by ana > /dev/null 2>&1
[ $? = 2 ] || fail "resizing a ticket that is not on ready-for-spec did not exit 2"
[ "$(tracker show 1)" = "$before" ] || fail "a refused resize changed the ticket"
[ -s "$SIZE_LOG" ] && fail "a refused resize wrote to the log: $(cat "$SIZE_LOG")"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
