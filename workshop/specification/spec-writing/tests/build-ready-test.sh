#!/usr/bin/env bash
# Tests the build-ready check on tickets in the Markdown tracker.
# Run from anywhere: bash workshop/specification/spec-writing/tests/build-ready-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# Each test imports a ticket into an empty tracker, runs the check on it, and asserts
# the check's exit code and the lines it prints, and that the ticket is unchanged.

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
activity=workshop/specification/spec-writing
tickets=$activity/tests/tickets
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }

# Imports a file as ticket 1 of a fresh tracker and runs the check on it.
# Leaves the check's output in $output and its exit code in $code.
run_check() {
  export TRACKER_DIR="$work/tracker-$(basename "$1")"
  rm -rf "$TRACKER_DIR"
  tracker import "$1" > /dev/null
  tracker set-labels 1 ready-for-spec size:medium type:feature
  before=$(tracker show 1)
  output=$(ws_run "$activity/checks/build-ready.sh" 1 2>&1)
  code=$?
  [ "$(tracker show 1)" = "$before" ] || fail "$(basename "$1"): the check changed the ticket"
}

expect_line() {
  printf '%s\n' "$output" | grep -q -x -F -- "$2" || fail "$1: the check did not print '$2'; it printed: $output"
}

# A complete spec passes.
run_check "$tickets/complete.md"
[ "$code" = 0 ] || fail "complete spec: the check exited $code: $output"
expect_line "complete spec" "ticket 1: build-ready check passed"

# A section that holds only the template's guidance comment is not filled.
run_check "$tickets/unfilled-boundaries.md"
[ "$code" = 1 ] || fail "unfilled section: the check exited $code, expected 1"
expect_line "unfilled section" "ticket 1: build-ready check failed"
expect_line "unfilled section" "- the Boundaries section is not filled"

# A spec that does not name its own ticket fails, and so does one that names another.
for fixture in no-ticket-link.md wrong-ticket-link.md; do
  run_check "$tickets/$fixture"
  [ "$code" = 1 ] || fail "$fixture: the check exited $code, expected 1"
  expect_line "$fixture" "- the spec does not link to its ticket, #1"
done

# A link to the ticket on a hosted tracker counts.
sed 's|^#1$|[The request](https://github.com/example/shop/issues/1)|' "$tickets/complete.md" > "$work/hosted-link.md"
run_check "$work/hosted-link.md"
[ "$code" = 0 ] || fail "hosted link: the check exited $code: $output"

# An acceptance criterion is a list item with text. Prose under the heading is not one.
run_check "$tickets/no-criterion.md"
[ "$code" = 1 ] || fail "no criterion: the check exited $code, expected 1"
expect_line "no criterion" "- the spec has no acceptance criterion"

# The template, pasted into a ticket and left as it is, fails on every section.
{ printf -- '---\ntitle: Template only\n---\n\n'; cat "$activity/spec-template.md"; } > "$work/template-only.md"
run_check "$work/template-only.md"
[ "$code" = 1 ] || fail "template only: the check exited $code, expected 1"
for name in Ticket Outcome Boundaries "Acceptance criteria"; do
  expect_line "template only" "- the $name section is not filled"
done
expect_line "template only" "- the spec has no acceptance criterion"

# A ticket with no spec fails.
printf -- '---\ntitle: No spec\n---\n\n## The problem\n\nSomething.\n' > "$work/no-spec.md"
run_check "$work/no-spec.md"
[ "$code" = 1 ] || fail "no spec: the check exited $code, expected 1"
expect_line "no spec" '- the ticket has no spec: there is no "## Spec" section'

# A spec section that is missing a heading of the template fails on it.
grep -v -x -F '### Boundaries' "$tickets/complete.md" > "$work/no-boundaries-heading.md"
run_check "$work/no-boundaries-heading.md"
[ "$code" = 1 ] || fail "no heading: the check exited $code, expected 1"
expect_line "no heading" "- the spec has no Boundaries section"

# The seeded vague ticket fails only on its missing ticket link. Once the link is in,
# it passes, although no criterion in it is verifiable: the check cannot judge that.
seed=$activity/seed/vague-catalog-price-filter.md
run_check "$seed"
[ "$code" = 1 ] || fail "seed: the check exited $code, expected 1"
expect_line "seed" "- the Ticket section is not filled"
[ "$(printf '%s\n' "$output" | grep -c '^- ')" = 1 ] || fail "seed: the check found more than the missing link: $output"
sed 's|^<!-- This ticket, as #<number>.*-->$|#1|' "$seed" > "$work/seed-with-link.md"
run_check "$work/seed-with-link.md"
[ "$code" = 0 ] || fail "seed with its link: the check exited $code: $output"

# A wrong command line is a usage error, exit 2.
ws_run "$activity/checks/build-ready.sh" > /dev/null 2>&1
[ $? = 2 ] || fail "no ticket number: the check did not exit 2"
ws_run "$activity/checks/build-ready.sh" 9 > /dev/null 2>&1
[ $? = 2 ] || fail "unknown ticket: the check did not exit 2"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
