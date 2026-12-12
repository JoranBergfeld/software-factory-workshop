#!/usr/bin/env bash
# The checkout probe. It opens the shop and checks out a basket of two products.
# The faulty revision blanks that checkout. The same probe verifies recovery.
# It is the check for a local server and for an Azure Static Web Apps preview.
# See workshop/operate/README.md and app/smoke.mjs.
#
#   bash workshop/operate/mitigation/checks/checkout-probe.sh
#
# Prints one result line:
#   PASS: checkout rendered; ...          exit 0
#   FAIL: checkout panel is blank; ...    exit 1
#
# SHOP_URL is the origin (default http://localhost:5045). ORDERING_API_URL is
# the same setting. A command named shop-smoke on the PATH replaces the browser
# check. The tests use it.

set -u
root=$(cd "$(dirname "$0")/../../../.." && pwd)
# The prevention monitor reads this basket. The browser check prices the same two products.
basket='{"buyerId":"probe","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""},{"id":"2","productId":2,"productName":"Workshop cap","unitPrice":15,"oldUnitPrice":15,"quantity":1,"pictureUrl":""}]}'
export SHOP_URL=${SHOP_URL:-${ORDERING_API_URL:-http://localhost:5045}}
if command -v shop-smoke > /dev/null 2>&1; then
  shop-smoke
  exit $?
fi
exec node "$root/app/smoke.mjs"
