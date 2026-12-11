#!/usr/bin/env bash
# Tests the greenfield introduction: its seeded ticket, its guide and the check
# that calls the new service.
# Run from anywhere: bash workshop/greenfield/tests/greenfield-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
# With WORKSHOP_SHELL=pwsh it runs the PowerShell versions of the scripts.
#
# The tests need no .NET, Aspire or Docker. The check is run against a stand-in
# for curl that models the Reviews API.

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
printf '%s\n' "$ticket" | grep -q -F 'title: Add a Reviews API to eShop' || fail "the imported ticket has another title"
[ "$(ws_run workshop/tracker/tracker.sh labels 1 2> /dev/null)" = needs-triage ] || fail "the imported ticket does not start on needs-triage"
for section in '## The outcome you want' '## How you will know it works'; do
  printf '%s\n' "$ticket" | grep -q -x -F "$section" || fail "the imported ticket has no section: $section"
done
criteria=$(printf '%s\n' "$ticket" | grep -c -E '^- \[ \] ')
[ "$criteria" -ge 4 ] || fail "the ticket has $criteria acceptance criteria, expected at least 4"
for fact in 'reviews-api' 'aspire start' 'http://localhost:5250' 'reviews-api-check.sh'; do
  printf '%s\n' "$ticket" | grep -q -F "$fact" || fail "the ticket does not name $fact"
done
unset TRACKER_DIR

# The check calls the running Reviews API. A stand-in for curl models the service:
# it keeps the posted reviews in a file and answers as the ticket says, unless a
# test makes it break one rule.
stubs="$work/bin"
mkdir -p "$stubs"
cat > "$stubs/curl" <<'STUB'
#!/usr/bin/env bash
method=GET; data=""; output=/dev/stdout; url=""
while [ "$#" -gt 0 ]; do
  case "$1" in
    --request) method=$2; shift 2 ;;
    --data) data=$2; shift 2 ;;
    --output) output=$2; shift 2 ;;
    --header | --max-time | --write-out) shift 2 ;;
    http*) url=$1; shift ;;
    *) shift ;;
  esac
done
echo "$method $url" >> "$STUB_STATE/calls"
if [ -n "${STUB_DOWN:-}" ]; then printf 000; exit 7; fi
touch "$STUB_STATE/reviews"
answer() { printf '%s' "$2" > "$output"; printf '%s' "$1"; }
case "$method $url" in
  "GET http://localhost:5250/health") answer 200 Healthy ;;
  "POST http://localhost:5250/api/reviews")
    rating=$(printf '%s' "$data" | sed -E 's/.*"rating": *([0-9]+).*/\1/')
    if [ -z "${STUB_NO_VALIDATION:-}" ] && { [ "$rating" -lt 1 ] || [ "$rating" -gt 5 ]; }; then
      answer 400 '{"title":"rating must be 1 to 5"}'
    else
      review="{\"id\":$(($(wc -l < "$STUB_STATE/reviews") + 1)),${data#\{}"
      [ -n "${STUB_FORGETS:-}" ] || echo "$review" >> "$STUB_STATE/reviews"
      answer 201 "$review"
    fi
    ;;
  "GET http://localhost:5250/api/reviews?productId=1")
    answer 200 "[$(paste -s -d, "$STUB_STATE/reviews")]" ;;
  *) answer 404 "" ;;
esac
STUB
chmod +x "$stubs/curl"
ws_shim "$stubs"

check() {
  STUB_STATE=$(mktemp -d "$work/state.XXXX")
  export STUB_STATE
  output=$(
    [ "$#" -eq 0 ] || export "$@"
    export PATH="$stubs:$PATH"
    ws_run workshop/greenfield/checks/reviews-api-check.sh 2>&1
  )
  status=$?
}

# A service that does what the ticket says passes every line.
check
[ "$status" = 0 ] || fail "the check exited $status for a working service, expected 0: $output"
[ "$(printf '%s\n' "$output" | grep -c '^PASS ')" = 4 ] || fail "the check printed '$output' for a working service, expected four PASS lines"
printf '%s\n' "$output" | grep -q '^FAIL' && fail "the check printed a FAIL line for a working service"

# A service that is not running fails on its first line and calls nothing else.
check STUB_DOWN=1
[ "$status" = 1 ] || fail "the check exited $status when the service is down, expected 1"
printf '%s\n' "$output" | grep -q -E '^FAIL .*health' || fail "the check printed '$output' when the service is down, expected a FAIL line for /health"
[ "$(wc -l < "$STUB_STATE/calls" | tr -d ' ')" = 1 ] || fail "the check called the service after /health failed"

# A service that forgets a posted review fails the list line.
check STUB_FORGETS=1
[ "$status" = 1 ] || fail "the check exited $status when a review is not stored, expected 1"
printf '%s\n' "$output" | grep -q -E '^FAIL GET .*productId=1' || fail "the check printed '$output' when a review is not stored, expected a FAIL line for the list"

# A service that accepts a rating of 9 fails the validation line.
check STUB_NO_VALIDATION=1
[ "$status" = 1 ] || fail "the check exited $status when a rating of 9 is accepted, expected 1"
printf '%s\n' "$output" | grep -q -E '^FAIL POST .*rating of 9' || fail "the check printed '$output' when a rating of 9 is accepted, expected a FAIL line for it"

# REVIEWS_API_URL points the check at another address.
check REVIEWS_API_URL=http://localhost:6000
grep -q -F 'localhost:6000/health' "$STUB_STATE/calls" 2> /dev/null || fail "the check ignored REVIEWS_API_URL"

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
  for fact in 'aspire stop' 'git stash push --include-untracked' 'checkpoint'; do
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
