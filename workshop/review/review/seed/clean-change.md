---
title: Catalog API returns 500 for a negative page index
---

## What happened

`GET /api/catalog/items?pageIndex=-1` returns 500 Internal Server Error. The Catalog API log shows a PostgreSQL error: OFFSET must not be negative.

## What you expected

400 Bad Request that says the page index must be 0 or more, the same way the API answers other invalid query values.

## Acceptance criteria

- `GET /api/catalog/items?pageIndex=-1&pageSize=5` answers 400 with a problem details body, for api-version 1.0 and 2.0.
- `GET /api/catalog/items?pageIndex=0&pageSize=5` still answers 200 with five items.
- A functional test in `tests/Catalog.FunctionalTests` covers the 400.

## Where

`src/Catalog.API`, the routes in `Apis/CatalogApi.cs`.

## The candidate

`workshop/review/review/seed/clean-change.patch` is the change Build hands over for this ticket. The lab turns it into the candidate `candidate/<ticket number>`.
