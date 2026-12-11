---
title: Let customers filter the catalog by price
---

## The problem

Customers scroll through the whole catalog to find something they can afford.

## The outcome you want

A price filter on the catalog page, like other shops have.

## How you will know it works

Customers find products faster.

## Spec

### Ticket

<!-- This ticket, as #<number>. On a hosted tracker, a link to the issue also counts. -->

### Outcome

Customers can filter the catalog by price.

### Boundaries

The Catalog API and the catalog page in the web app. Prices are grouped into price bands that marketing defines, stored in a new table in the catalog database. The catalog page shows one button per price band.

### Acceptance criteria

- [ ] The price filter is easy to use.
- [ ] Filtering is fast.
- [ ] The catalog page shows the right products for the chosen price band.
- [ ] The Catalog API supports filtering by price band.
