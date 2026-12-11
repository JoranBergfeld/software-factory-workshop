#!/usr/bin/env bash
# Reachability probe for a Static Web Apps deployment (workshop/azure/README.md).
#
# Asks the shop's production hostname, or one preview environment, for a priced
# one-item draft. A faulty checkout revision still answers that request, so a
# deploy can finish. The two-product failure is the Operate probe,
# workshop/operate/mitigation/checks/checkout-probe.sh, and the pull-request
# smoke job. Those open the page in a browser.
#
# Usage:
#   bash workshop/azure/checkout-probe.sh [--revision <name>] [--url <base url>]
#        [--resource-group <name>] [--subscription <id>] [--timeout <seconds>] [--print-url]
#
# Prints one result line:
#   PASS  the endpoint answered 200 with a priced order. Exit code 0.
#   FAIL  it did not within the timeout. Exit code 1.
#   NO ADDRESS  the app or preview has no hostname. Exit code 2.
# A usage error exits 64.

set -u
app=shop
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

az_scope=(--resource-group "$resource_group")
[ -z "$subscription" ] || az_scope+=(--subscription "$subscription")
az_value() { az "$@" --output tsv | tr -d '\r'; }

if [ -z "$base_url" ]; then
  if [ -n "$revision" ]; then
    host=$(az_value staticwebapp environment show --name "$app" --environment-name "$revision" "${az_scope[@]}" --query hostname)
  else
    host=$(az_value staticwebapp show --name "$app" "${az_scope[@]}" --query defaultHostname)
  fi
  if [ -z "$host" ]; then
    echo "NO ADDRESS: $app${revision:+ preview $revision} in $resource_group has no hostname."
    exit 2
  fi
  base_url="https://$host"
fi
if [ -n "$print_url" ]; then
  echo "$base_url"
  exit 0
fi

draft_url="$base_url/api/orders/draft?api-version=1.0"
draft_request='{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'
deadline=$((SECONDS + timeout))
while :; do
  answer=$(curl --silent --max-time 15 --write-out '\n%{http_code}' -X POST \
    -H 'Content-Type: application/json' --data "$draft_request" "$draft_url")
  status=$(printf '%s\n' "$answer" | tail -n 1)
  body=$(printf '%s\n' "$answer" | sed '$d')
  if [ "$status" = 200 ]; then
    case "$body" in
      *'"total":10'*)
        echo "PASS: $draft_url answered 200: $body"
        exit 0
        ;;
    esac
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "FAIL: $draft_url answered $status within $timeout s, with no priced order: $body"
    exit 1
  fi
  sleep 2
done
