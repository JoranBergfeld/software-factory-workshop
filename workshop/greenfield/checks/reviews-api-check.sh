#!/usr/bin/env bash
# Checks the greenfield reviews module (workshop/greenfield/seed/reviews-api.md).
#
#   bash workshop/greenfield/checks/reviews-api-check.sh
#
# REVIEWS_MODULE names the file (default app/js/reviews.js). The module exports
# addReview({ productId, rating, text }) and listReviews(productId).
# Prints one PASS or FAIL line per criterion and exits 1 when any line is FAIL.

set -u
root=$(cd "$(dirname "$0")/../../.." && pwd)
export REVIEWS_MODULE=${REVIEWS_MODULE:-$root/app/js/reviews.js}
exec node "$root/workshop/greenfield/checks/reviews-check.mjs"
