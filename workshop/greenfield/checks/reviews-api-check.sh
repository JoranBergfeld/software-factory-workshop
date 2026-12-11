#!/usr/bin/env bash
# Checks the greenfield ticket (workshop/greenfield/seed/reviews-api.md) against the
# running Reviews API. Start eShop with `aspire start` first.
#
# Usage:
#   bash workshop/greenfield/checks/reviews-api-check.sh
#
# Prints one line per acceptance criterion it can check by calling the service,
# PASS or FAIL. The ticket's first criterion, the resource in the Aspire dashboard,
# is checked by looking at the dashboard. Exits 0 when every line is PASS and 1
# otherwise. When /health does not answer 200 the check stops there.
#
# REVIEWS_API_URL changes the address of the Reviews API (default http://localhost:5250).

set -u
base_url=${REVIEWS_API_URL:-http://localhost:5250}
body=$(mktemp)
trap 'rm -f "$body"' EXIT
failed=0

# call <method> <path> [<json>]: prints the status code and leaves the body in $body.
call() {
  local arguments=(--silent --max-time 10 --output "$body" --write-out '%{http_code}' --request "$1")
  [ "$#" -lt 3 ] || arguments+=(--header 'Content-Type: application/json' --data "$3")
  : > "$body"
  curl "${arguments[@]}" "$base_url$2"
}

result() {
  if [ "$1" = pass ]; then
    echo "PASS $2"
  else
    echo "FAIL $2: $3"
    failed=1
  fi
}

code=$(call GET /health)
if [ "$code" != 200 ]; then
  result fail "GET $base_url/health answers 200" "got ${code:-no answer}. Is eShop running, and does the AppHost register reviews-api on port 5250?"
  exit 1
fi
result pass "GET $base_url/health answers 200"

# A text no earlier run has used, so the list line finds this run's review.
text="Greenfield check $(date +%s)-$$"
code=$(call POST /api/reviews "{\"productId\":1,\"rating\":5,\"text\":\"$text\"}")
if [ "$code" = 201 ] && grep -q -E '"id" *:' "$body"; then
  result pass "POST $base_url/api/reviews with a rating of 5 answers 201 with an id"
else
  result fail "POST $base_url/api/reviews with a rating of 5 answers 201 with an id" "got $code: $(head -c 200 "$body")"
fi

code=$(call GET '/api/reviews?productId=1')
if [ "$code" = 200 ] && grep -q -F "$text" "$body"; then
  result pass "GET $base_url/api/reviews?productId=1 lists the review just posted"
else
  result fail "GET $base_url/api/reviews?productId=1 lists the review just posted" "got $code: $(head -c 200 "$body")"
fi

code=$(call POST /api/reviews '{"productId":1,"rating":9,"text":"Greenfield check, out of range"}')
if [ "$code" = 400 ]; then
  result pass "POST $base_url/api/reviews with a rating of 9 answers 400"
else
  result fail "POST $base_url/api/reviews with a rating of 9 answers 400" "got $code"
fi

exit "$failed"
