---
title: Show a delivery estimate on the draft order
---

## The problem

Buyers cannot see when an order would arrive until after they place it.

## The outcome you want

`POST /api/orders/draft` returns a `deliveryEstimate` next to the total.

## How you will know it works

The checkout probe gets a 200 with a priced order, and the response has a delivery estimate.

## Accepted revision

Review merged this change as `delivery-estimate.patch` in `workshop/deploy/deployment/seed/`. Deploy it with the revision suffix `estimate`.
