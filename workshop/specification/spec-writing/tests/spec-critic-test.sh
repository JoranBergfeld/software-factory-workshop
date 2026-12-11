#!/usr/bin/env bash
# Tests the sample spec-critic agent without a model: what its file allows it to do,
# and what its recorded critique does to a ticket when it is posted the way the
# sample posts it. Also tests that the lane's names do not collide with eShop's.
# Run from anywhere: bash workshop/specification/spec-writing/tests/spec-critic-test.sh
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
activity=workshop/specification/spec-writing
sample=$activity/samples/spec-critic.agent.md
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }

[ -f "$sample" ] || { echo "FAIL: missing file: $sample"; exit 1; }
front=$(tr -d '\r' < "$sample" | awk 'NR == 1 && $0 == "---" { inside = 1; next } inside && $0 == "---" { exit } inside')
body=$(tr -d '\r' < "$sample" | awk 'NR == 1 && $0 == "---" { part = 1; next } part == 1 && $0 == "---" { part = 2; next } part == 2')

# The agent is spec-critic, and its tools do not include editing files.
printf '%s\n' "$front" | grep -q -x 'name: spec-critic' || fail "the sample is not named spec-critic"
tools=$(printf '%s\n' "$front" | sed -n 's/^tools: //p')
[ -n "$tools" ] || fail "the sample does not list its tools"
case "$tools" in *'"edit"'*) fail "the sample has the edit tool: $tools" ;; esac

# The only tracker command it names is comment, as spec-critic. It never sets labels.
commands=$(printf '%s\n' "$body" | grep -o -E 'tracker\.sh [a-z-]+' | sort -u)
[ "$commands" = "tracker.sh comment" ] || fail "the sample names tracker commands other than comment: $commands"
post=$(printf '%s\n' "$body" | grep -E '^bash workshop/tracker/tracker\.sh comment ' | head -1)
[ "$post" = "bash workshop/tracker/tracker.sh comment <number> spec-critic <<'CRITIQUE'" ] ||
  fail "the sample does not post its critique with the comment command as spec-critic: '$post'"

# The critique answers the critic's three questions.
for topic in 'acceptance criterion' 'ADR' 'glossary'; do
  printf '%s\n' "$body" | grep -q -i -F "$topic" || fail "the sample's instructions do not mention $topic"
done

# Posted the way the sample posts it, the recorded critique becomes a comment from
# spec-critic, and the ticket's labels are the ones it had.
export TRACKER_DIR="$work/tickets"
tracker import "$activity/seed/vague-catalog-price-filter.md" > /dev/null
tracker set-labels 1 ready-for-spec size:medium type:feature
recorded=$activity/tests/recorded/vague-catalog-price-filter-critique.md
command=$(printf '%s' "${post% <<*}" | sed 's/<number>/1/')
# The command is split into words on purpose: the script path and its arguments.
ws_run ${command#bash } < "$recorded" || fail "posting the recorded critique failed"
[ "$(tracker labels 1 | paste -s -d '|' -)" = "ready-for-spec|size:medium|type:feature" ] ||
  fail "posting the critique changed the labels: $(tracker labels 1 | paste -s -d '|' -)"
ticket=$(tracker show 1)
case "$ticket" in *"### spec-critic, 2026-12-11T09:00:00Z"*"Verifiable criteria: 1 of 4"*) ;;
  *) fail "the ticket has no comment from spec-critic with the critique" ;; esac
for line in "ADR: needed" "Glossary: price band"; do
  grep -q -F "$line" "$recorded" || fail "the recorded critique has no line '$line'"
done

# The lane's agent and template names do not collide with anything eShop ships: its
# skills under .github/skills/, and any file outside workshop/. The participant's
# activated copy, .github/agents/spec-critic.agent.md, is not a collision.
for name in spec-critic spec-template; do
  clash=$(git ls-files | grep -v -e '^workshop/' -e '^\.github/agents/spec-critic\.agent\.md$' |
    grep -i -E "(^|/)$name([./]|$)")
  [ -z "$clash" ] || fail "$name collides with $clash"
  for skill in .github/skills/*/SKILL.md; do
    [ -f "$skill" ] || continue
    tr -d '\r' < "$skill" | grep -q -x "name: $name" && fail "$name collides with $skill"
  done
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
