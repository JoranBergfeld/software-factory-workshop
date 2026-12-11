#!/usr/bin/env bash
# Sample evidence collector for the Azure walkthrough
# (workshop/deploy/rollout-verification/README.md).
#
# Collects health evidence for one revision of ordering-api and writes it to a
# file in the evidence format the README describes. Every part of the evidence
# comes from that revision alone:
#   - the synthetic checkout probe (workshop/azure/checkout-probe.sh) asks the
#     revision through its own address, which the traffic split does not touch;
#   - the Requests metric in Azure Monitor is filtered on the revision's name,
#     and only time series labelled with that name are counted.
# The evidence names the revision, so the release policy can reject it when it
# is offered for another one.
#
# Usage:
#   bash workshop/deploy/rollout-verification/samples/collect-evidence.sh --revision <name> --output <file>
#        [--probes <n>] [--settle <seconds>] [--window <minutes>]
#        [--resource-group <name>] [--subscription <id>]
#
#   --revision <name>        the revision, for example ordering-api--note
#   --output <file>          where to write the evidence
#   --probes <n>             how many times to run the probe (default 10)
#   --settle <seconds>       how long to wait after the probes before asking Azure
#                            Monitor, which shows a request after a minute or more (default 120)
#   --window <minutes>       how far back to count requests (default 10)
#   --resource-group <name>  default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --subscription <id>      default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#
# Prints one result line:
#   EVIDENCE       the file is written. Exit code 0. Azure Monitor not answering
#                  is part of the evidence ("requests": null), not an error.
#   NOT SIGNED IN  the Azure CLI has no signed-in account. Exit code 2.
# A usage error exits 64.
#
# ROLLOUT_NOW (an ISO 8601 time in UTC) replaces the current time; the tests use it.
# DEPLOY_APP names another container app (default ordering-api), and DEPLOY_PROBE
# another probe with the checkout probe's options and exit codes. The instructor
# demonstration uses them for the Catalog API (workshop/demo/README.md).
# Needs jq.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
probe=${DEPLOY_PROBE:-workshop/azure/checkout-probe.sh}
app=${DEPLOY_APP:-ordering-api}
resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
subscription=${AZURE_SUBSCRIPTION_ID:-}
revision=""
output=""
probes=10
settle=120
window=10

usage() {
  echo "usage: $0 --revision <name> --output <file> [--probes <n>] [--settle <seconds>] [--window <minutes>] [--resource-group <name>] [--subscription <id>]" >&2
  exit 64
}
number() { case "$1" in '' | *[!0-9]*) usage ;; esac; }

while [ "$#" -gt 0 ]; do
  case "$1" in
    --revision) [ "$#" -ge 2 ] || usage; revision=$2; shift 2 ;;
    --output) [ "$#" -ge 2 ] || usage; output=$2; shift 2 ;;
    --probes) [ "$#" -ge 2 ] || usage; number "$2"; probes=$2; shift 2 ;;
    --settle) [ "$#" -ge 2 ] || usage; number "$2"; settle=$2; shift 2 ;;
    --window) [ "$#" -ge 2 ] || usage; number "$2"; window=$2; shift 2 ;;
    --resource-group) [ "$#" -ge 2 ] || usage; resource_group=$2; shift 2 ;;
    --subscription) [ "$#" -ge 2 ] || usage; subscription=$2; shift 2 ;;
    *) usage ;;
  esac
done
[ -n "$revision" ] && [ -n "$output" ] || usage
command -v jq > /dev/null || { echo "collect-evidence: jq is not installed" >&2; exit 64; }

scope=(--resource-group "$resource_group")
[ -z "$subscription" ] || scope+=(--subscription "$subscription")
az_value() { az "$@" --output tsv | tr -d '\r'; }

if ! az account show --output none > /dev/null 2>&1; then
  echo "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
fi

# 1. The synthetic checkout probe, against the revision's own address. Each run
#    is one request: a timeout of 0 means no retry.
passed=0
for _ in $(seq "$probes"); do
  if bash "$probe" --revision "$revision" "${scope[@]}" --timeout 0 > /dev/null; then
    passed=$((passed + 1))
  fi
done
echo "probe: $passed of $probes passed against $revision"

weight=$(az_value containerapp revision show --name "$app" --revision "$revision" "${scope[@]}" --query properties.trafficWeight)
case "$weight" in '' | *[!0-9]*) weight=null ;; esac

# 2. Azure Monitor: the Requests metric of this revision, per status code category.
[ "$settle" -eq 0 ] || { echo "waiting $settle s for Azure Monitor to count the probes"; sleep "$settle"; }
now=${ROLLOUT_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}
to_seconds=$(date -u -d "$now" +%s)
from=$(date -u -d "@$((to_seconds - window * 60))" +%Y-%m-%dT%H:%M:%SZ)
app_id=$(az_value containerapp show --name "$app" "${scope[@]}" --query id)
requests=null
if metrics=$(az monitor metrics list --resource "$app_id" --metric Requests --aggregation Total --interval PT1M \
  --start-time "$from" --end-time "$now" \
  --filter "revisionName eq '$revision' and statusCodeCategory eq '*'" --output json 2> /dev/null); then
  requests=$(printf '%s' "$metrics" | tr -d '\r' | jq -c --arg revision "$revision" --arg from "$from" --arg to "$now" '
    def dimension($name): [.metadatavalues[]? | select((.name.value | ascii_downcase) == ($name | ascii_downcase)) | .value][0];
    [.value[0].timeseries[]? | select(dimension("revisionName") == $revision)
      | { category: dimension("statusCodeCategory"), total: ([.data[]?.total // 0] | add // 0 | floor) }] as $series
    | if ($series | length) == 0 then null
      else
        def count($category): [$series[] | select(.category == $category) | .total] | add // 0;
        { from: $from, to: $to, total: ([$series[].total] | add),
          "2xx": count("2xx"), "4xx": count("4xx"), "5xx": count("5xx") }
      end') || requests=null
fi

jq -n --arg app "$app" --arg revision "$revision" --argjson weight "$weight" --arg at "$now" \
  --argjson runs "$probes" --argjson passed "$passed" --argjson requests "${requests:-null}" '
  { app: $app, revision: $revision, trafficWeight: $weight, collectedAt: $at,
    probe: { runs: $runs, passed: $passed }, requests: $requests }' | tr -d '\r' > "$output"

if [ "$requests" = null ]; then
  echo "EVIDENCE: $revision: $passed of $probes probes passed, no request count from Azure Monitor yet; written to $output"
else
  echo "EVIDENCE: $revision: $passed of $probes probes passed, $(jq -r '"\(.["5xx"]) of \(.total)"' <<< "$requests" | tr -d '\r') requests 5xx; written to $output"
fi
