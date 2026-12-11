#!/usr/bin/env bash
# The probe of the demonstration's change, for the rollout of the Catalog API in the
# instructor demonstration (workshop/demo/README.md). It takes the options of the
# checkout probe, workshop/azure/checkout-probe.sh, and gives the same exit codes, so the
# evidence collector runs it in that probe's place (DEPLOY_PROBE).
#
# It asks the Catalog API for the first page of items sorted by price, lowest first:
#   GET /api/catalog/items?api-version=2.0&sort=price-asc&pageSize=10
# and passes when the answer is 200 with at least two items in ascending price. A
# revision without the change ignores the parameter, lists the items by name, and fails.
#
# Usage:
#   bash workshop/demo/catalog-probe.sh [--revision <name>] [--url <base url>]
#        [--resource-group <name>] [--subscription <id>] [--timeout <seconds>] [--print-url]
#
#   --revision <name>        ask this revision of catalog-api through its own address
#   --url <base url>         ask this address and look nothing up in Azure
#   --resource-group <name>  default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --subscription <id>      default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --timeout <seconds>      how long to keep asking (default 120; 0 asks once)
#   --print-url              print the base address and ask nothing
#
# Prints one result line:
#   PASS        200 with items in ascending price. Exit code 0.
#   FAIL        not within the timeout. The line shows the last status and body. Exit code 1.
#   NO ADDRESS  the app or revision has no address in Azure. Exit code 2.
# A usage error exits 64. Needs jq.

set -u
app=catalog-api
resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
subscription=${AZURE_SUBSCRIPTION_ID:-}
revision=""
base_url=""
timeout=120
print_url=""

usage() {
  echo "usage: $0 [--revision <name>] [--url <base url>] [--resource-group <name>] [--subscription <id>] [--timeout <seconds>] [--print-url]" >&2
  exit 64
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --revision) [ "$#" -ge 2 ] || usage; revision=$2; shift 2 ;;
    --url) [ "$#" -ge 2 ] || usage; base_url=${2%/}; shift 2 ;;
    --resource-group) [ "$#" -ge 2 ] || usage; resource_group=$2; shift 2 ;;
    --subscription) [ "$#" -ge 2 ] || usage; subscription=$2; shift 2 ;;
    --timeout) [ "$#" -ge 2 ] || usage; timeout=$2; shift 2 ;;
    --print-url) print_url=1; shift ;;
    *) usage ;;
  esac
done
case "$timeout" in '' | *[!0-9]*) usage ;; esac
command -v jq > /dev/null || { echo "catalog-probe: jq is not installed" >&2; exit 64; }

scope=(--resource-group "$resource_group")
[ -z "$subscription" ] || scope+=(--subscription "$subscription")

if [ -z "$base_url" ]; then
  if [ -n "$revision" ]; then
    host=$(az containerapp revision show --name "$app" --revision "$revision" "${scope[@]}" \
      --query properties.fqdn --output tsv)
  else
    host=$(az containerapp show --name "$app" "${scope[@]}" \
      --query properties.configuration.ingress.fqdn --output tsv)
  fi
  host=$(printf '%s' "$host" | tr -d '\r')
  if [ -z "$host" ]; then
    echo "NO ADDRESS: $app${revision:+ revision $revision} in $resource_group has no address. Is its ingress external?"
    exit 2
  fi
  base_url="https://$host"
fi
if [ -n "$print_url" ]; then
  echo "$base_url"
  exit 0
fi
url="$base_url/api/catalog/items?api-version=2.0&sort=price-asc&pageSize=10"

deadline=$((SECONDS + timeout))
while :; do
  answer=$(curl --silent --max-time 15 --write-out '\n%{http_code}' "$url")
  status=$(printf '%s\n' "$answer" | tail -n 1)
  body=$(printf '%s\n' "$answer" | sed '$d')
  if [ "$status" = 200 ] &&
    printf '%s' "$body" | jq -e '[.data[]?.price] as $prices | ($prices | length) >= 2 and $prices == ($prices | sort)' > /dev/null 2>&1; then
    echo "PASS: $url answered 200 with prices $(printf '%s' "$body" | jq -r '[.data[].price] | map(tostring) | join(", ")' | tr -d '\r')"
    exit 0
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "FAIL: $url answered $status within $timeout s, without items in ascending price: $(printf '%s' "$body" | head -c 300)"
    exit 1
  fi
  sleep 2
done
