---
title: Let customers filter the catalog by price
---

## Spec

### Ticket

#1

### Outcome

A customer can narrow the catalog page to items within a price range they choose.

### Boundaries

<!-- What the work changes and what it leaves as it is. -->

### Acceptance criteria

- [ ] `GET /api/catalog/items?minPrice=10&maxPrice=20` returns only items priced from 10 to 20, both included.
