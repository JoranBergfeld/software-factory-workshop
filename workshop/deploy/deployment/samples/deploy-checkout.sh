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
# A stale response or a site that is not ready is retried: the command publishes
# again, up to Deploy's retry limit in workshop/escalation/limits.yml, and prints a
# "retrying" line before each retry. A failed publish is not retried.
#
# SHOP_URL changes the address of the site (default http://localhost:5045).
# ORDERING_API_URL is the same setting, kept so older commands still point somewhere.
# LIMITS_FILE passes through to workshop/escalation/limit.sh.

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

retries=$(bash "$root/workshop/escalation/limit.sh" deploy) || exit 2
tries=0

echo "before: $(checkout)"

# Publishes, waits for the health endpoint and asks the checkout route once.
# Leaves the result line in $result and the reason in $reason, and returns the
# result's exit code.
deploy_once() {
  echo "publishing the shop"
  if ! publish; then
    reason="publishing the shop failed. The running site was not changed."
    result="NOT DEPLOYED: $reason"
    return 2
  fi

  echo "waiting for $health_url to answer 200 (at most $timeout s)"
  local deadline=$((SECONDS + timeout))
  until [ "$(curl --silent --output /dev/null --max-time 5 --write-out '%{http_code}' "$health_url")" = 200 ]; do
    if [ "$SECONDS" -ge "$deadline" ]; then
      reason="the shop did not answer 200 at $health_url within $timeout s"
      result="NOT READY: $reason"
      return 3
    fi
    sleep 1
  done

  local response
  response=$(checkout)
  case "$response" in
    *"$expect"*)
      reason=$response
      result="DEPLOYED: $response"
      return 0
      ;;
    *)
      reason="the response does not contain $expect: $response"
      result="STALE: $reason"
      return 1
      ;;
  esac
}

while :; do
  deploy_once
  code=$?
  # A stale response or a site that is not ready gets another publish while retries are left.
  if { [ "$code" = 1 ] || [ "$code" = 3 ]; } && [ "$tries" -lt "$retries" ]; then
    tries=$((tries + 1))
    echo "retrying ($tries of $retries): $reason"
    continue
  fi
  echo "$result"
  exit "$code"
done
