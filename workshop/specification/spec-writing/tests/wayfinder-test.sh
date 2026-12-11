#!/usr/bin/env bash
# Tests the Wayfinder hand-off without a model: the sample wayfinder and grilling
# skills, what the recorded map does to a resized ticket when it is written the way
# the wayfinder skill writes it, and the instructor script of the demonstration.
# Run from anywhere: bash workshop/specification/spec-writing/tests/wayfinder-test.sh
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
seed=$activity/seed/out-of-stock-item.md
recorded=$activity/tests/recorded
write_map=$activity/checks/write-map.sh
script=workshop/specification/wayfinder-demo.md
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }
labels() { tracker labels "$1" | paste -s -d '|' -; }

front() { tr -d '\r' < "$1" | awk 'NR == 1 && $0 == "---" { inside = 1; next } inside && $0 == "---" { exit } inside'; }
body() { tr -d '\r' < "$1" | awk 'NR == 1 && $0 == "---" { part = 1; next } part == 1 && $0 == "---" { part = 2; next } part == 2'; }

# Both skills are in samples/, in a folder named after the skill, with a description,
# and neither name collides with a skill eShop ships or any file outside workshop/.
for name in wayfinder grilling; do
  sample=$activity/samples/$name/SKILL.md
  if [ ! -f "$sample" ]; then
    fail "missing file: $sample"
    continue
  fi
  front "$sample" | grep -q -x "name: $name" || fail "the sample skill in samples/$name is not named $name"
  front "$sample" | grep -q '^description: ..' || fail "the sample $name skill has no description"
  clash=$(git ls-files | grep -v -e '^workshop/' -e "^\.github/skills/$name/" | grep -i -E "(^|/)$name([./]|\$)")
  [ -z "$clash" ] || fail "$name collides with $clash"
  for skill in .github/skills/*/SKILL.md; do
    [ -f "$skill" ] || continue
    [ "$skill" = ".github/skills/$name/SKILL.md" ] && continue
    tr -d '\r' < "$skill" | grep -q -x "name: $name" && fail "$name collides with $skill"
  done
  # Neither skill changes a label, approves or resizes.
  for forbidden in set-labels approve.sh resize.sh graduate.sh; do
    body "$sample" | grep -q -F "$forbidden" && fail "the sample $name skill names $forbidden"
  done
done

# The wayfinder skill writes its map with write-map.sh and reads with show and labels.
wayfinder_body=$(body "$activity/samples/wayfinder/SKILL.md")
printf '%s\n' "$wayfinder_body" | grep -q -x -F "bash workshop/specification/spec-writing/checks/write-map.sh <number> <<'MAP'" ||
  fail "the sample wayfinder skill does not write its map with write-map.sh"
commands=$(printf '%s\n' "$wayfinder_body" | grep -o -E 'tracker\.sh [a-z-]+' | sort -u | paste -s -d ' ' -)
[ "$commands" = "tracker.sh labels tracker.sh show" ] || fail "the sample wayfinder skill names tracker commands other than show and labels: $commands"
# The grilling skill only reads and comments.
commands=$(body "$activity/samples/grilling/SKILL.md" | grep -o -E 'tracker\.sh [a-z-]+' | sort -u | paste -s -d ' ' -)
[ "$commands" = "tracker.sh comment tracker.sh show" ] || fail "the sample grilling skill names tracker commands other than show and comment: $commands"
body "$activity/samples/grilling/SKILL.md" | grep -q -F 'close' && ! body "$activity/samples/grilling/SKILL.md" | grep -q -F 'tracker.sh close' ||
  fail "the sample grilling skill does not leave closing the decision to a person"

# Writes the recorded map into ticket 1 with the command the sample skill names.
map() {
  command=$(printf '%s\n' "$wayfinder_body" | grep -E '^bash workshop/specification/spec-writing/checks/write-map\.sh ' | head -1)
  command=$(printf '%s' "${command% <<*}" | sed 's/<number>/1/')
  # The command is split into words on purpose: the script path and its arguments.
  ws_run ${command#bash } < "$1"
}

# A fresh tracker with the seeded medium ticket as ticket 1, drafted, then resized to large.
fresh() {
  export TRACKER_DIR="$work/tickets-$1"
  rm -rf "$TRACKER_DIR"
  : > "$SIZE_LOG"
  tracker import "$seed" > /dev/null
  tracker set-labels 1 ready-for-spec size:medium type:feature
  ws_run "$activity/checks/write-spec.sh" 1 < "$recorded/out-of-stock-draft.md" > /dev/null
  ws_run "$activity/checks/resize.sh" 1 large --by ana > /dev/null
}

# The resize to large hands off to a Wayfinder map: one decision ticket per decision,
# each on wayfinder:decision and no state label, each linking back to the ticket. The
# map takes the short spec's place, and the ticket keeps its labels.
fresh map
output=$(map "$recorded/out-of-stock-map.md" 2>&1)
code=$?
[ "$code" = 0 ] || fail "writing the recorded map exited $code: $output"
printf '%s\n' "$output" | grep -q -x -F "ticket 1: Wayfinder map written, decisions #2, #3, #4" ||
  fail "writing the map did not print its decisions: $output"
[ "$(labels 1)" = "ready-for-spec|size:large|type:feature" ] || fail "writing the map changed the ticket's labels: $(labels 1)"
n=2
for title in "Where checkout learns the stock" "What happens to an item in the shopping bag that runs out" "Whether the Catalog API's contract changes"; do
  [ "$(labels $n)" = "wayfinder:decision" ] || fail "decision $n is on: $(labels $n)"
  show=$(tracker show $n)
  printf '%s\n' "$show" | grep -q -x -F "title: $title" || fail "decision $n is not titled '$title'"
  printf '%s\n' "$show" | grep -q -x -F "## Question" || fail "decision $n has no question"
  printf '%s\n' "$show" | grep -q -F "#1" || fail "decision $n does not link to the ticket it decides for"
  tracker show 1 | grep -q -x -F -- "- [ ] #$n $title" || fail "the map does not list decision #$n"
  n=$((n + 1))
done
[ "$(tracker list | wc -l | tr -d ' ')" = 4 ] || fail "writing the map did not create exactly three decision tickets: $(tracker list)"
path=$(tracker path 1)
[ "$(grep -c -x '## Wayfinder map' "$path")" = 1 ] || fail "the ticket does not have one Wayfinder map"
grep -q -x '## Spec' "$path" && fail "the map did not take the short spec's place"
grep -q -x -F '### Destination' "$path" || fail "the map lost its destination"
grep -q -x -F -- '- Back-in-stock notices.' "$path" || fail "the map lost its out-of-scope list"
map_line=$(grep -n -x '## Wayfinder map' "$path" | cut -d: -f1)
comments_line=$(grep -n -x '## Comments' "$path" | cut -d: -f1)
[ "$map_line" -lt "$comments_line" ] || fail "the map is not before the comments"
grep -q -F 'Spec resize: medium -> large.' "$path" || fail "writing the map lost the resize comment"

# A mapped ticket is never approved and never graduates, whatever the policy says.
ws_run "$activity/checks/approve.sh" 1 --by ana > /dev/null 2>&1
[ $? = 1 ] || fail "a mapped ticket was not refused approval"
export GRADUATION_POLICY="$work/policy.yml"
printf 'feature/large:\n  grant: yes\n  minimum-drafts: 1\n  maximum-override-percent: 100\n' > "$GRADUATION_POLICY"
ws_run "$activity/checks/graduate.sh" 1 2>&1 | grep -q -F "Wayfinder maps never graduate" || fail "a mapped ticket was not refused graduation"
[ "$(labels 1)" = "ready-for-spec|size:large|type:feature" ] || fail "approval or graduation moved the mapped ticket: $(labels 1)"

# A person answers a decision. The grilling skill's recorded resolution, posted as a
# comment, changes no label. Closing the decision is a person's act.
tracker comment 2 grilling < "$recorded/out-of-stock-resolution.md"
[ "$(labels 2)" = "wayfinder:decision" ] || fail "the resolution changed the decision's labels: $(labels 2)"
[ "$(tracker state 2)" = open ] || fail "the resolution closed the decision"
grep -q -x -F 'Decided by: ana' "$recorded/out-of-stock-resolution.md" || fail "the recorded resolution names no person who decided"

# write-map.sh refuses work that is not large or cross-cutting, a ticket that already
# has a map, text that is not a map, a map with no decision, and a ticket not on
# ready-for-spec. Each refusal changes nothing.
refused() {
  local name=$1 input=$2 before
  before=$(tracker list; tracker show 1)
  printf '%s\n' "$input" | ws_run "$write_map" 1 > /dev/null 2>&1
  [ $? = 2 ] || fail "$name: write-map.sh did not exit 2"
  [ "$(tracker list; tracker show 1)" = "$before" ] || fail "$name: a refused map changed the tracker"
}
recorded_map=$(cat "$recorded/out-of-stock-map.md")
refused "already mapped" "$recorded_map"
fresh medium
tracker set-labels 1 ready-for-spec size:medium type:feature
refused "medium ticket" "$recorded_map"
tracker set-labels 1 ready-for-spec size:medium type:feature cross-cutting
printf '%s\n' "$recorded_map" | ws_run "$write_map" 1 > /dev/null 2>&1 || fail "a cross-cutting medium ticket was refused a map"
fresh guards
refused "not a map" "Some text that is not a map."
refused "no decision" "$(printf '## Wayfinder map\n\n### Destination\n\nSomewhere.\n\n### Decisions\n')"
tracker set-labels 1 ready-for-build size:large type:feature
refused "not on ready-for-spec" "$recorded_map"
ws_run "$write_map" > /dev/null 2>&1 < /dev/null
[ $? = 2 ] || fail "write-map.sh without a ticket number did not exit 2"

# The instructor script lists each step of the demonstration and what the room sees.
if [ ! -f "$script" ]; then
  fail "missing file: $script"
else
  steps=$(tr -d '\r' < "$script" | grep -c -E '^[0-9]+\. ')
  sees=$(tr -d '\r' < "$script" | grep -c -E '^ +The room sees ')
  [ "$steps" -ge 5 ] || fail "the instructor script has $steps numbered steps"
  [ "$steps" = "$sees" ] || fail "the instructor script has $steps steps and $sees 'The room sees' lines"
  for name in resize.sh write-map.sh samples/wayfinder samples/grilling approve.sh; do
    grep -q -F "$name" "$script" || fail "the instructor script does not use $name"
  done
fi

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
