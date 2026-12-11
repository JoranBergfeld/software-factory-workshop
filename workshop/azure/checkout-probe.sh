#!/usr/bin/env bash
# Checkout probe for the Azure environment (workshop/azure/README.md).
#
# Asks the Ordering API on Azure Container Apps to price one basket item through
# POST /api/orders/draft, the same checkout endpoint and request as the local
# Deployment lab (workshop/deploy/deployment/README.md). It asks again until the
# endpoint answers 200 with a priced order, or the timeout runs out.
#
# Usage:
#   bash workshop/azure/checkout-probe.sh [--revision <name>] [--url <base url>]
#        [--resource-group <name>] [--subscription <id>] [--timeout <seconds>] [--print-url]
#
#   --revision <name>        ask this revision directly, through its own address,
#                            instead of the app's address, which splits traffic
#   --url <base url>         ask this address and look nothing up in Azure
#   --resource-group <name>  default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --subscription <id>      default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --timeout <seconds>      how long to keep asking (default 120)
#   --print-url              print the base address, such as https://<host>, and ask nothing.
#                            The Operate lab's probe takes it as ORDERING_API_URL.
#
# Prints one result line:
#   PASS  the endpoint answered 200 with a priced order. Exit code 0.
#   FAIL  it did not within the timeout. The line shows the last status and body. Exit code 1.
#   NO ADDRESS  the app or revision has no address in Azure. Exit code 2.
# A usage error exits 64.

set -u
app=ordering-api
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

if [ -z "$base_url" ]; then
  if [ -n "$revision" ]; then
    host=$(az containerapp revision show --name "$app" --revision "$revision" "${az_scope[@]}" \
      --query properties.fqdn --output tsv)
  else
    host=$(az containerapp show --name "$app" "${az_scope[@]}" \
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
draft_url="$base_url/api/orders/draft?api-version=1.0"

# One basket item. The draft endpoint prices it and stores nothing.
draft_request='{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'

deadline=$((SECONDS + timeout))
while :; do
  # The body, then the status code on a line of its own.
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
