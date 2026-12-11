#!/usr/bin/env bash
# The preventive monitor of the Azure walkthrough in workshop/operate/README.md (section
# Optional). The prevention ticket's criterion is that the checkout probe,
# workshop/operate/mitigation/checks/checkout-probe.sh, passes against every revision that
# takes traffic. This monitor sends that probe's request, a basket of two products, to
# ordering-api every five minutes from five locations, and alerts when it fails.
#
# Usage:
#   bash workshop/azure/preventive-monitor.sh [--resource-group <name>] [--subscription <id>]
#   bash workshop/azure/preventive-monitor.sh --status [--resource-group <name>] [--subscription <id>]
#
# Creates, or updates when it exists, in the resource group of provision.sh:
#   checkout-probe         an Application Insights standard availability test
#   checkout-probe-failed  a metric alert on its availability, sent to the action group ag-checkout
# --status prints the test's results of the last hour, newest first:
#   timestamp  location  passed|failed  message
#
# Prints one result line:
#   MONITOR      the test and its alert are in place. Exit code 0.
#   NOT CREATED  a command failed. The line names it. Exit code 3.
# A usage error exits 64. teardown.sh removes both with the resource group.

set -u
cd "$(dirname "$0")/../.." || exit 1
app=ordering-api
insights=appi-eshop
action_group=ag-checkout
test_name=checkout-probe
alert_name=checkout-probe-failed
probe=workshop/operate/mitigation/checks/checkout-probe.sh
# Geographic locations the test runs from, all in Europe.
locations=(emea-nl-ams-azr emea-gb-db3-azr emea-fr-pra-edge emea-ru-msa-edge emea-se-sto-edge)

resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
subscription=${AZURE_SUBSCRIPTION_ID:-}
status=""

usage() {
  echo "usage: $0 [--status] [--resource-group <name>] [--subscription <id>]" >&2
  exit 64
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --status) status=1; shift ;;
    --resource-group) [ "$#" -ge 2 ] || usage; resource_group=$2; shift 2 ;;
    --subscription) [ "$#" -ge 2 ] || usage; subscription=$2; shift 2 ;;
    *) usage ;;
  esac
done

export AZURE_EXTENSION_USE_DYNAMIC_INSTALL=yes_without_prompt
scope=(--resource-group "$resource_group")
[ -z "$subscription" ] || scope+=(--subscription "$subscription")
az_value() { az "$@" --output tsv | tr -d '\r'; }

if [ -n "$status" ]; then
  az monitor app-insights query --app "$insights" "${scope[@]}" --offset 1h --output json --analytics-query \
    "availabilityResults | where name == '$test_name' | project timestamp, location, success, message | order by timestamp desc" |
    jq -r '.tables[0] as $t | $t.rows[] | [.[0], .[1], (if .[2] == "1" or .[2] == true then "passed" else "failed" end), (.[3] // "")] | join("  ")' |
    tr -d '\r'
  exit 0
fi

# The request is the Operate probe's own basket, so the monitor tests the criterion as written.
basket=$(sed -n "s/^basket='\(.*\)'\$/\1/p" "$probe")
[ -n "$basket" ] || { echo "NOT CREATED: could not read the basket from $probe"; exit 3; }
body=$(printf '%s' "$basket" | base64 | tr -d '\n')

host=$(az_value containerapp show --name "$app" "${scope[@]}" --query properties.configuration.ingress.fqdn)
insights_id=$(az_value monitor app-insights component show --app "$insights" "${scope[@]}" --query id)
location=$(az_value monitor app-insights component show --app "$insights" "${scope[@]}" --query location)
action_group_id=$(az_value monitor action-group show --name "$action_group" "${scope[@]}" --query id)
if [ -z "$host" ] || [ -z "$insights_id" ] || [ -z "$action_group_id" ]; then
  echo "NOT CREATED: $resource_group lacks ordering-api, $insights or $action_group. Run workshop/azure/provision.sh first."
  exit 3
fi
url="https://$host/api/orders/draft"

where=()
for id in "${locations[@]}"; do where+=(--locations "Id=$id"); done
if ! az monitor app-insights web-test create --name "$test_name" "${scope[@]}" --location "$location" \
  --web-test-kind standard --defined-web-test-name "$test_name" --enabled true \
  --http-verb POST --request-url "$url?api-version=1.0" --request-body "$body" \
  --headers key=Content-Type value=application/json \
  --expected-status-code 200 --frequency 300 --timeout 30 --retry-enabled false "${where[@]}" \
  --description "The prevention criterion of the checkout incident: $probe passes" \
  --tags "hidden-link:$insights_id=Resource" --output none; then
  echo "NOT CREATED: could not create the availability test $test_name"
  exit 3
fi

if ! az monitor metrics alert create --name "$alert_name" "${scope[@]}" --scopes "$insights_id" \
  --condition "avg availabilityResults/availabilityPercentage < 100 where availabilityResult/name includes $test_name" \
  --window-size 5m --evaluation-frequency 1m --severity 2 --action "$action_group_id" \
  --description "The checkout probe failed: a revision that takes traffic breaks the prevention criterion" \
  --output none; then
  echo "NOT CREATED: could not create the alert $alert_name"
  exit 3
fi

echo "MONITOR: $test_name sends the checkout probe to $url every 5 minutes; $alert_name alerts $action_group"
