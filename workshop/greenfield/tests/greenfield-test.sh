#!/usr/bin/env bash
# Tests the greenfield introduction: its seeded ticket, its guide and the check
# that calls the new service.
# Run from anywhere: bash workshop/greenfield/tests/greenfield-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
# With WORKSHOP_SHELL=pwsh it runs the PowerShell versions of the scripts.
#
# The tests need Node. The check imports a reviews module. A missing file, a module
# that forgets a review, and a module that accepts a rating of 9 each fail one line.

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

# The seeded ticket loads into the Markdown tracker as a feature with acceptance criteria.
seeds=$(ls workshop/greenfield/seed/*.md 2> /dev/null)
[ "$(printf '%s\n' "$seeds" | grep -c .)" = 1 ] || fail "workshop/greenfield/seed/ holds '$seeds', expected one ticket"
export TRACKER_DIR="$work/tickets"
id=$(ws_run workshop/tracker/tracker.sh import "$seeds" 2>&1)
[ "$id" = 1 ] || fail "import printed '$id', expected 1"
ticket=$(ws_run workshop/tracker/tracker.sh show 1 2> /dev/null)
printf '%s\n' "$ticket" | grep -q -F 'title: Add product reviews to the shop' || fail "the imported ticket has another title"
[ "$(ws_run workshop/tracker/tracker.sh labels 1 2> /dev/null)" = needs-triage ] || fail "the imported ticket does not start on needs-triage"
for section in '## The outcome you want' '## How you will know it works'; do
  printf '%s\n' "$ticket" | grep -q -x -F "$section" || fail "the imported ticket has no section: $section"
done
criteria=$(printf '%s\n' "$ticket" | grep -c -E '^- \[ \] ')
[ "$criteria" -ge 4 ] || fail "the ticket has $criteria acceptance criteria, expected at least 4"
for fact in 'app/js/reviews.js' 'addReview' 'listReviews' 'reviews-api-check.sh'; do
  printf '%s\n' "$ticket" | grep -q -F "$fact" || fail "the ticket does not name $fact"
done
unset TRACKER_DIR

write_module() {
  module="$work/$1.mjs"
  cat > "$module" <<EOF
const reviews = [];
export function addReview(review) {
  if (${2:-true} && (review.rating < 1 || review.rating > 5)) throw new Error("rating must be 1 to 5");
  const stored = { id: reviews.length + 1, ...review };
  ${3:-reviews.push(stored);}
  return stored;
}
export function listReviews(productId) {
  return reviews.filter((review) => review.productId === productId);
}
EOF
  printf '%s' "$module"
}

check() {
  output=$(
    REVIEWS_MODULE="$1" ws_run workshop/greenfield/checks/reviews-api-check.sh 2>&1
  )
  status=$?
}

# A module that does what the ticket says passes every line.
good=$(write_module good)
check "$good"
[ "$status" = 0 ] || fail "the check exited $status for a working module, expected 0: $output"
[ "$(printf '%s\n' "$output" | grep -c '^PASS ')" = 4 ] || fail "the check printed '$output' for a working module, expected four PASS lines"
printf '%s\n' "$output" | grep -q '^FAIL' && fail "the check printed a FAIL line for a working module"

# A missing module fails on its first line.
check "$work/missing.mjs"
[ "$status" = 1 ] || fail "the check exited $status when the module is missing, expected 1"
printf '%s\n' "$output" | grep -q -E '^FAIL the reviews module is present' || fail "the check printed '$output' when the module is missing"
[ "$(printf '%s\n' "$output" | grep -c .)" = 1 ] || fail "the check continued after the module was missing: $output"

# A module that forgets a posted review fails the list line.
forget=$(write_module forget true "/* not stored */")
check "$forget"
[ "$status" = 1 ] || fail "the check exited $status when a review is not stored, expected 1"
printf '%s\n' "$output" | grep -q -E '^FAIL listReviews' || fail "the check printed '$output' when a review is not stored"

# A module that accepts a rating of 9 fails the validation line.
open=$(write_module open false)
check "$open"
[ "$status" = 1 ] || fail "the check exited $status when a rating of 9 is accepted, expected 1"
printf '%s\n' "$output" | grep -q -E '^FAIL addReview with a rating of 9' || fail "the check printed '$output' when a rating of 9 is accepted"

# The guide has numbered steps, and each one says what the participant should see.
guide=workshop/greenfield/README.md
if [ -f "$guide" ]; then
  steps=$(tr -d '\r' < "$guide" | awk '/^## Steps$/ { inside = 1; next } /^## / { inside = 0 } inside')
  count=$(printf '%s\n' "$steps" | grep -c -E '^[0-9]+\. ')
  [ "$count" -ge 5 ] || fail "$guide has $count numbered steps under '## Steps', expected at least 5"
  silent=$(printf '%s\n' "$steps" | awk '
    /^[0-9]+\. / { if (step != "" && !seen) print step; step = $1; seen = 0 }
    /You should see/ { seen = 1 }
    END { if (step != "" && !seen) print step }')
  [ -z "$silent" ] || fail "$guide steps $(echo $silent) do not say what the participant should see"
  # The guide says how to set unfinished work aside and continue from the checkpoint.
  aside=$(tr -d '\r' < "$guide" | awk '/^## Setting the work aside$/ { inside = 1; next } /^## / { inside = 0 } inside')
  [ -n "$aside" ] || fail "$guide has no section '## Setting the work aside'"
  for fact in 'Ctrl-C' 'git stash push --include-untracked' 'checkpoint'; do
    printf '%s\n' "$aside" | grep -q -F -- "$fact" || fail "the section on setting the work aside does not name $fact"
  done
  for link in 'seed/reviews-api.md' 'checks/reviews-api-check.sh'; do
    grep -q -F "]($link)" "$guide" || fail "$guide does not link to $link"
  done
else
  fail "missing file: $guide"
fi

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "greenfield tests passed"
