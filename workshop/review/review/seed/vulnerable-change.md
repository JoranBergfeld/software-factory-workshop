---
title: Catalog has no name search that ignores case
---

## What happened

`GET /api/catalog/items?name=wanderer` finds nothing, and `GET /api/catalog/items?name=Wanderer` finds the Wanderer Black Hiking Boots. The name filter compares case, and customers type names in lower case.

## What you expected

A search endpoint that matches the start of the name in any case.

## Acceptance criteria

- `GET /api/catalog/items/search?name=wanderer%20black` answers 200 with the Wanderer Black Hiking Boots, for api-version 1.0 and 2.0.
- The existing `name` filter on `GET /api/catalog/items` is unchanged.
- A functional test in `tests/Catalog.FunctionalTests` covers the search.

## Where

`src/Catalog.API`, the routes in `Apis/CatalogApi.cs`.

## The candidate

`workshop/review/review/seed/vulnerable-change.patch` is the change Build hands over for this ticket. It builds the SQL text from the name in the request, which is an SQL injection. The lab turns it into the candidate `candidate/<ticket number>`.
