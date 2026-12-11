---
title: Let customers filter the catalog by price
---

## The problem

Customers scroll through the whole catalog to find something they can afford.

## Spec

### Ticket

See the request at the top of this ticket.

### Outcome

A customer can narrow the catalog page to items within a price range they choose.

### Boundaries

Changes the Catalog API's `GET /api/catalog/items` and the catalog page in the web app. Sorting, paging and the basket stay as they are.

### Acceptance criteria

- [ ] `GET /api/catalog/items?minPrice=10&maxPrice=20` returns only items priced from 10 to 20, both included.
- [ ] `GET /api/catalog/items?minPrice=30&maxPrice=20` returns 400.
