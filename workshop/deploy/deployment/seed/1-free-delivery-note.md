---
title: Show a free delivery note on the draft order
---

## The problem

Buyers learn about free delivery only after they place the order. The draft order that the checkout page asks for has no room to tell them earlier.

## The outcome you want

`POST /api/orders/draft` returns `"note":"Free delivery on this order"` next to the total.

## How you will know it works

The checkout probe gets a 200 with a priced order, and the response has the note.

## Accepted revision

Review merged this change as `free-delivery-note.patch` in `workshop/deploy/deployment/seed/`. Deploy it with the revision suffix `note`.
