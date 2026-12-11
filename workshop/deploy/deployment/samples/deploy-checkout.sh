#!/usr/bin/env bash
# Sample deploy command for the Deployment lab (workshop/deploy/deployment/README.md).
#
# Rebuilds and restarts the Ordering API in the running AppHost, waits until it
# answers its health endpoint, and asks the checkout endpoint (POST
# /api/orders/draft) for the response the edit should give.
#
# Usage:
#   bash workshop/deploy/deployment/samples/deploy-checkout.sh --expect <text> [--timeout <seconds>]
#
#   --expect <text>       text the new response contains, for example '"note":"Free delivery on this order"'
#   --timeout <seconds>   how long to wait for the service to become ready (default 180)
#
# Prints the response before the rebuild, then one result line:
#   DEPLOYED      the endpoint returned a response that contains <text>. Exit code 0.
#   STALE         the endpoint is ready but its response does not contain <text>. Exit code 1.
#   NOT DEPLOYED  the rebuild failed, for example because the edit does not compile. Exit code 2.
#   NOT READY     the health endpoint did not answer 200 within the timeout. Exit code 3.
# A usage error exits 64.
#
# ORDERING_API_URL changes the address of the Ordering API (default http://localhost:5224).

set -u
resource=ordering-api
base_url=${ORDERING_API_URL:-http://localhost:5224}
draft_url="$base_url/api/orders/draft?api-version=1.0"
health_url="$base_url/health"
expect=""
timeout=180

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

# One basket item. The draft endpoint prices it and stores nothing.
draft_request='{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'

checkout() {
  curl --silent --max-time 10 -X POST -H 'Content-Type: application/json' \
    --data "$draft_request" "$draft_url"
}

echo "before: $(checkout)"

echo "rebuilding $resource"
if ! aspire resource "$resource" rebuild --non-interactive; then
  echo "NOT DEPLOYED: 'aspire resource $resource rebuild' failed. The running service was not changed."
  exit 2
fi

echo "waiting for $health_url to answer 200 (at most $timeout s)"
deadline=$((SECONDS + timeout))
until [ "$(curl --silent --output /dev/null --max-time 5 --write-out '%{http_code}' "$health_url")" = 200 ]; do
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "NOT READY: $resource did not answer 200 at $health_url within $timeout s"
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
