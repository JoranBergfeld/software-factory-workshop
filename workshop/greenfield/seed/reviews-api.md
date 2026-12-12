---
title: Add product reviews to the shop
---

## The problem

The shop has no product reviews. A shopper who wants to know what other buyers thought of a product has nothing to read.

## The outcome you want

A reviews module the page can call, with no server and no build.

- The file is `app/js/reviews.js`. It exports `addReview` and `listReviews`.
- `addReview({ productId, rating, text })` stores the review in memory and returns it, including an `id`.
- `listReviews(productId)` returns that product's reviews, and an empty array when there are none.
- A rating outside 1 to 5 throws, and nothing is stored.
- Reviews are lost when the page reloads. `localStorage`, the catalog and sign-in are outside this ticket.

## How you will know it works

From the repository root, run `bash workshop/greenfield/checks/reviews-api-check.sh`, or `pwsh workshop/greenfield/checks/reviews-api-check.ps1`. The check imports `app/js/reviews.js`. It prints one line for each criterion below.

- [ ] `app/js/reviews.js` exists and exports `addReview` and `listReviews`.
- [ ] `addReview` with a rating of 5 returns an object that has an `id`.
- [ ] `listReviews(1)` returns the review just added.
- [ ] `addReview` with a rating of 9 throws, and the review is not stored.
