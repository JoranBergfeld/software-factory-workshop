#!/usr/bin/env bash
# The checkout probe. It asks the live checkout endpoint, POST /api/orders/draft on
# the Ordering API, to price a basket with two products. The faulty revision fails
# on that basket, and the same probe verifies recovery. See workshop/operate/README.md.
#
#   bash workshop/operate/mitigation/checks/checkout-probe.sh
#
# Prints one result line:
#   PASS: POST /api/orders/draft answered 200 <response>   exit 0
#   FAIL: POST /api/orders/draft answered <status> <response>   exit 1
#
# ORDERING_API_URL changes the address of the Ordering API (default http://localhost:5224).

set -u
base_url=${ORDERING_API_URL:-http://localhost:5224}
url="$base_url/api/orders/draft?api-version=1.0"
basket='{"buyerId":"probe","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""},{"id":"2","productId":2,"productName":"Workshop cap","unitPrice":15,"oldUnitPrice":15,"quantity":1,"pictureUrl":""}]}'

answer=$(curl --silent --max-time 10 -X POST -H 'Content-Type: application/json' \
  --data "$basket" --write-out '\n%{http_code}' "$url")
status=$(printf '%s\n' "$answer" | tail -n 1)
body=$(printf '%s\n' "$answer" | sed '$d')
[ -n "$status" ] || status=000

if [ "$status" = 200 ]; then
  echo "PASS: POST /api/orders/draft answered 200 $body"
  exit 0
fi
echo "FAIL: POST /api/orders/draft answered $status $body"
exit 1
