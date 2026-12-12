#!/usr/bin/env bash
# Sample release policy for the Azure walkthrough (workshop/deploy/release-control/README.md).
#
# Reads the health evidence for one revision, in the format that
# workshop/deploy/rollout-verification/README.md describes, and says whether the
# revision's exposure widens, holds or rolls back. It changes nothing in Azure.
# The same evidence always gives the same decision.
#
# Usage:
#   bash workshop/deploy/release-control/samples/release-policy.sh --revision <name>
#        [--min-probes <n>] [--min-requests <n>] [--max-5xx-percent <n>] <evidence file>
#
#   --revision <name>        the revision the decision is for. Evidence collected
#                            for another revision is rejected.
#   --min-probes <n>         fewer probe runs than this is inconclusive (default 10)
#   --min-requests <n>       fewer requests in Azure Monitor than this is inconclusive (default 10)
#   --max-5xx-percent <n>    a larger share of 5xx responses rolls back (default 1)
#
# Prints one result line:
#   WIDEN      every probe passed and the 5xx share is within the limit. Exit code 0.
#   HOLD       the evidence is missing, inconclusive or for another revision. Exit code 1.
#   ROLL BACK  a probe failed or the 5xx share is over the limit. Exit code 2.
# A usage error exits 64.
#
# Needs jq.

set -u
revision=""
evidence=""
min_probes=10
min_requests=10
max_5xx_percent=1

usage() {
  echo "usage: $0 --revision <name> [--min-probes <n>] [--min-requests <n>] [--max-5xx-percent <n>] <evidence file>" >&2
  exit 64
}

number() { case "$1" in '' | *[!0-9]*) usage ;; esac; }

while [ "$#" -gt 0 ]; do
  case "$1" in
    --revision) [ "$#" -ge 2 ] || usage; revision=$2; shift 2 ;;
    --min-probes) [ "$#" -ge 2 ] || usage; number "$2"; min_probes=$2; shift 2 ;;
    --min-requests) [ "$#" -ge 2 ] || usage; number "$2"; min_requests=$2; shift 2 ;;
    --max-5xx-percent) [ "$#" -ge 2 ] || usage; number "$2"; max_5xx_percent=$2; shift 2 ;;
    -*) usage ;;
    *) [ -z "$evidence" ] || usage; evidence=$1; shift ;;
  esac
done
[ -n "$revision" ] && [ -n "$evidence" ] || usage
command -v jq > /dev/null || { echo "release-policy: jq is not installed" >&2; exit 64; }

hold() {
  echo "HOLD: $revision: $1"
  exit 1
}

[ -f "$evidence" ] || hold "no evidence: $evidence does not exist"
jq -e 'type == "object"' "$evidence" > /dev/null 2>&1 || hold "the evidence in $evidence is not JSON"

collected_for=$(jq -r '.revision // ""' "$evidence" | tr -d '\r')
[ "$collected_for" = "$revision" ] || hold "evidence rejected: it was collected for ${collected_for:-no revision}"

# Each value is a whole number, or empty when the evidence lacks it.
value() { jq -r "$1 | if type == \"number\" and . >= 0 and floor == . then tostring else \"\" end" "$evidence" | tr -d '\r'; }
runs=$(value '.probe.runs')
passed=$(value '.probe.passed')
total=$(value '.requests.total')
errors=$(value '.requests["5xx"]')

[ -n "$runs" ] && [ -n "$passed" ] || hold "no probe result in the evidence"
[ "$passed" -le "$runs" ] || hold "the probe result says $passed of $runs passed"
summary="$passed of $runs probes passed"

# A failed probe is direct evidence against the revision, whatever Azure Monitor counted.
if [ "$passed" -lt "$runs" ]; then
  [ -n "$total" ] && [ -n "$errors" ] && summary="$summary, $errors of $total requests 5xx"
  echo "ROLL BACK: $revision: $summary"
  exit 2
fi

[ "$runs" -ge "$min_probes" ] || hold "$summary; $runs probes, fewer than $min_probes"
# No request count yet. The canary waits. A static preview is gated by the smoke job, not by this count.
if [ -z "$total" ] || [ -z "$errors" ]; then
  hold "$summary; no request count from Azure Monitor"
fi
[ "$errors" -le "$total" ] || hold "$summary; Azure Monitor counted $errors 5xx in $total requests"
summary="$summary, $errors of $total requests 5xx"
[ "$total" -ge "$min_requests" ] || hold "$summary; $total requests, fewer than $min_requests"

if [ $((errors * 100)) -gt $((total * max_5xx_percent)) ]; then
  echo "ROLL BACK: $revision: $summary"
  exit 2
fi
echo "WIDEN: $revision: $summary"
