---
title: Catalog name search ignores case
---

## What happened

`GET /api/catalog/items?name=alpine&api-version=2.0` answers 200 with no items. `GET /api/catalog/items?name=Alpine&api-version=2.0` answers with the items whose names start with `Alpine`, such as `Alpine Fusion Goggles`. A customer who types the name in lower case finds nothing.

## What you expected

The name filter matches the start of an item's name whatever the case of the letters.

## Acceptance criteria

- `GET /api/catalog/items?name=alpine&pageIndex=0&pageSize=5&api-version=2.0` answers 200 with the same items as `name=Alpine`.
- `GET /api/catalog/items/by/alpine?pageIndex=0&pageSize=5&api-version=1.0` answers 200 with the same items as `/items/by/Alpine`.
- A functional test in `tests/Catalog.FunctionalTests` covers both versions.

## Where

`src/Catalog.API`, the methods `GetAllItems` and `GetItemsByName` in `Apis/CatalogApi.cs`.
