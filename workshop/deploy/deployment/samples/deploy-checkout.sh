#!/usr/bin/env bash
# Sample deploy command for the Deployment lab (workshop/deploy/deployment/README.md).
#
# Publishes the shop snapshot that app/serve.mjs is serving, waits until the
# site answers /health, and asks POST /api/orders/draft for the response the
# edit should give. The server prices the basket with the published checkout.js.
# There is no compile step.
#
# Usage:
#   bash workshop/deploy/deployment/samples/deploy-checkout.sh --expect <text> [--timeout <seconds>]
#
#   --expect <text>       text the new response contains, for example '"note":"Free delivery on this order"'
#   --timeout <seconds>   how long to wait for the site to become ready (default 30)
#
# Prints the response before the publish, then one result line:
#   DEPLOYED      the endpoint returned a response that contains <text>. Exit code 0.
#   STALE         the endpoint is ready but its response does not contain <text>. Exit code 1.
#   NOT DEPLOYED  publishing the snapshot failed. Exit code 2.
#   NOT READY     /health did not answer 200 within the timeout. Exit code 3.
# A usage error exits 64.
#
# SHOP_URL changes the address of the site (default http://localhost:5045).
# ORDERING_API_URL is the same setting, kept so older commands still point somewhere.

set -u
root=$(cd "$(dirname "$0")/../../../.." && pwd)
base_url=${SHOP_URL:-${ORDERING_API_URL:-http://localhost:5045}}
draft_url="$base_url/api/orders/draft?api-version=1.0"
health_url="$base_url/health"
expect=""
timeout=30

usage() {
  echo "usage: $0 --expect <text> [--timeout <seconds>]" >&2
  exit 64
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --expect) [ "$#" -ge 2 ] || usage; expect=$2; shift 2 ;;
    --timeout) [ "$#" -ge 2 ] || usage; timeout=$2; shift 2 ;;
    *) usage ;;
  esac
done
[ -n "$expect" ] || usage
case "$timeout" in '' | *[!0-9]*) usage ;; esac

# One basket item. The draft route prices it and stores nothing.
draft_request='{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'

checkout() {
  curl --silent --max-time 10 -X POST -H 'Content-Type: application/json' \
    --data "$draft_request" "$draft_url"
}

publish() {
  if command -v shop-publish > /dev/null 2>&1; then
    shop-publish
  else
    node "$root/app/publish.mjs"
  fi
}

echo "before: $(checkout)"

echo "publishing the shop"
if ! publish; then
  echo "NOT DEPLOYED: publishing the shop failed. The running site was not changed."
  exit 2
fi

echo "waiting for $health_url to answer 200 (at most $timeout s)"
deadline=$((SECONDS + timeout))
until [ "$(curl --silent --output /dev/null --max-time 5 --write-out '%{http_code}' "$health_url")" = 200 ]; do
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "NOT READY: the shop did not answer 200 at $health_url within $timeout s"
    exit 3
  fi
  sleep 1
done

response=$(checkout)
case "$response" in
  *"$expect"*)
    echo "DEPLOYED: $response"
    ;;
  *)
    echo "STALE: the response does not contain $expect: $response"
    exit 1
    ;;
esac
