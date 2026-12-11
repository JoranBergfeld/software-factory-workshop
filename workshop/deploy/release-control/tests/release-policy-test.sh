#!/usr/bin/env bash
# Tests the sample release policy through its command line: the line it prints
# and its exit code, for recorded evidence in tests/recorded/.
# Run from anywhere: bash workshop/deploy/release-control/tests/release-policy-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# Needs jq, as the policy does.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
. workshop/test-helpers.sh
policy=workshop/deploy/release-control/samples/release-policy.sh
recorded=workshop/deploy/release-control/tests/recorded

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

# Runs the policy. Leaves the output in $output and the exit code in $code.
decide() {
  output=$(ws_run "$policy" "$@" 2>&1)
  code=$?
}
expect() {
  local name=$1 want_code=$2 want_line=$3
  [ "$code" = "$want_code" ] || fail "$name: exit code $code, expected $want_code. Output: $output"
  printf '%s\n' "$output" | tail -n 1 | grep -q -E "$want_line" || fail "$name: the last line does not match '$want_line'. Output: $output"
}

# Every probe passed and Azure Monitor counted no 5xx for the revision.
decide --revision ordering-api--note "$recorded/healthy.json"
expect "healthy evidence" 0 '^WIDEN: ordering-api--note: 10 of 10 probes passed, 0 of 48 requests 5xx$'

# Every probe failed and every request the revision served was a 5xx.
decide --revision ordering-api--estimate "$recorded/failing.json"
expect "failing evidence" 2 '^ROLL BACK: ordering-api--estimate: 0 of 10 probes passed, 52 of 52 requests 5xx$'

# The probes passed, but 8 of 200 requests failed, more than the 1 percent allowed.
decide --revision ordering-api--note "$recorded/errors-under-load.json"
expect "5xx above the limit" 2 '^ROLL BACK: ordering-api--note: 10 of 10 probes passed, 8 of 200 requests 5xx$'

# 1 of 400 requests failed, under the 1 percent allowed.
decide --revision ordering-api--note "$recorded/rare-errors.json"
expect "5xx under the limit" 0 '^WIDEN: '

# The limit is an option.
decide --revision ordering-api--note --max-5xx-percent 5 "$recorded/errors-under-load.json"
expect "5xx under a raised limit" 0 '^WIDEN: '

# Missing or inconclusive evidence holds the current exposure.
decide --revision ordering-api--note "$recorded/no-metrics.json"
expect "no request count from Azure Monitor" 1 '^HOLD: ordering-api--note: .*no request count'

decide --revision ordering-api--note "$recorded/too-few-requests.json"
expect "too few requests" 1 '^HOLD: ordering-api--note: .*4 requests, fewer than 10'

decide --revision ordering-api--note "$recorded/too-few-probes.json"
expect "too few probes" 1 '^HOLD: ordering-api--note: .*2 probes, fewer than 10'

decide --revision ordering-api--note "$recorded/missing-probe.json"
expect "no probe result" 1 '^HOLD: ordering-api--note: .*no probe result'

decide --revision ordering-api--note "$recorded/malformed.txt"
expect "evidence that is not JSON" 1 '^HOLD: ordering-api--note: .*not JSON'

decide --revision ordering-api--note "$recorded/does-not-exist.json"
expect "no evidence file" 1 '^HOLD: ordering-api--note: .*no evidence'

# Evidence gathered for one revision is rejected when offered for another.
decide --revision ordering-api--estimate "$recorded/healthy.json"
expect "evidence for another revision" 1 '^HOLD: ordering-api--estimate: evidence rejected: it was collected for ordering-api--note$'
decide --revision ordering-api--note "$recorded/failing.json"
expect "failing evidence for another revision" 1 '^HOLD: ordering-api--note: evidence rejected: it was collected for ordering-api--estimate$'

# Usage errors.
decide "$recorded/healthy.json"
expect "no --revision" 64 'usage'
decide --revision ordering-api--note
expect "no evidence file argument" 64 'usage'

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "release policy tests passed"
