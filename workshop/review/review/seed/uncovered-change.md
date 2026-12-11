---
title: Catalog API answers a batch request for any number of items
---

## What happened

`GET /api/catalog/items/by` takes any number of `ids`. A request with thousands of ids reaches the database as one query with thousands of parameters, and it is slow for every other caller while it runs.

## What you expected

400 Bad Request with a problem details body when a request asks for more than 50 items. A request for 50 items or fewer answers as it does today.

## Acceptance criteria

- `GET /api/catalog/items/by` with 51 `ids` answers 400 with a problem details body that says at most 50 items can be asked for.
- `GET /api/catalog/items/by?ids=1&ids=2&ids=3` still answers 200 with three items.
- A functional test in `tests/Catalog.FunctionalTests` covers the 400.

## Where

`src/Catalog.API`, `GetItemsByIds` in `Apis/CatalogApi.cs`.

## The candidate

`workshop/review/review/seed/uncovered-change.patch` is the change Build hands over for this ticket. It adds the 400 and no test for it, so the lines of the 400 response are not covered. The lab turns it into the candidate `candidate/<ticket number>`.
