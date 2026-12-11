---
title: Catalog name search is case sensitive
---

## What happened

`GET /api/catalog/items?name=wanderer` finds nothing, and `GET /api/catalog/items?name=Wanderer` finds the Wanderer Black Hiking Boots. Customers type names in lower case.

## What you expected

The name search matches the start of the name in any case, for api-version 1.0 (`/api/catalog/items/by/{name}`) and 2.0 (`/api/catalog/items?name=`).

## Acceptance criteria

- `GET /api/catalog/items?name=wanderer%20black` answers 200 with the Wanderer Black Hiking Boots.
- `GET /api/catalog/items/by/wanderer%20black` answers the same for api-version 1.0.
- A functional test in `tests/Catalog.FunctionalTests` covers both.

## Where

`src/Catalog.API`, `GetAllItems` in `Apis/CatalogApi.cs`.

## The candidate

`workshop/review/review/seed/vulnerable-change.patch` is the change Build hands over for this ticket. It builds the SQL text from the name in the request, which is an SQL injection. The lab turns it into the candidate `candidate/<ticket number>`.
