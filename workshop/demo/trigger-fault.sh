#!/usr/bin/env bash
# Triggers the prepared checkout fault in the demo environment, for the instructor
# demonstration (workshop/demo/README.md). The instructor runs it after the rollout has
# closed the work issue, so the incident is separate from the deploy.
#
#   bash workshop/demo/trigger-fault.sh [--resource-group <name>] [--subscription <id>] [--requests <n>]
#
# 1. It deploys the prepared faulty revision checkout-3 of ordering-api with
#    workshop/azure/checkout-revision.sh deploy. That command's own probe sends a basket
#    of one product, which checkout-3 prices, so the deploy passes.
# 2. It sends the Operate lab's checkout probe, a basket of two products, to the Azure
#    address <n> times (default 3, the threshold of the checkout-5xx alert). checkout-3
#    answers 500 each time.
# The alert fires a few minutes later, and its action group starts the Operate workflow.
#
# Prints one result line:
#   FAULT          checkout-3 serves and <n> checkout requests failed. Exit code 0.
#   NOT TRIGGERED  the deploy failed, or a request did not fail. Exit code 1.
# A usage error exits 64. AZURE_RESOURCE_GROUP and AZURE_SUBSCRIPTION_ID are the defaults.

set -u
cd "$(dirname "$0")/../.." || exit 1
azure=()
requests=3

usage() {
  echo "usage: $0 [--resource-group <name>] [--subscription <id>] [--requests <n>]" >&2
  exit 64
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --resource-group | --subscription) [ "$#" -ge 2 ] || usage; azure+=("$1" "$2"); shift 2 ;;
    --requests) [ "$#" -ge 2 ] || usage; requests=$2; shift 2 ;;
    *) usage ;;
  esac
done
case "$requests" in '' | *[!0-9]* | 0) usage ;; esac

echo "1/2 deploying the prepared faulty revision checkout-3"
if ! bash workshop/azure/checkout-revision.sh deploy checkout-3 "${azure[@]}"; then
  echo "NOT TRIGGERED: checkout-3 did not deploy"
  exit 1
fi

if ! url=$(bash workshop/azure/checkout-probe.sh --print-url "${azure[@]}"); then
  echo "NOT TRIGGERED: ordering-api has no address"
  exit 1
fi
echo "2/2 sending $requests checkout requests with two products to $url"
failed=0
for _ in $(seq "$requests"); do
  if ORDERING_API_URL=$url bash workshop/operate/mitigation/checks/checkout-probe.sh; then
    :
  else
    failed=$((failed + 1))
  fi
done

if [ "$failed" -lt "$requests" ]; then
  echo "NOT TRIGGERED: $failed of $requests checkout requests failed. Is checkout-3 taking the traffic?"
  exit 1
fi
echo "FAULT: checkout-3 serves ordering-api, and $failed of $requests checkout requests answered 500. The checkout-5xx alert fires within about five minutes."
