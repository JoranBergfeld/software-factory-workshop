---
title: Catalog API returns 500 for a negative page index
---

## What happened

`GET /api/catalog/items?pageIndex=-1` returns 500 Internal Server Error. The Catalog API log shows a PostgreSQL error: OFFSET must not be negative.

## What you expected

400 Bad Request that says the page index must be 0 or more, the same way the API answers other invalid query values.

## Steps to reproduce

1. Run eShop with `aspire start`.
2. Call `GET /api/catalog/items?pageIndex=-1&pageSize=10` on the Catalog API with api-version 1.0.

## Where

`src/Catalog.API`, the items endpoint in `Apis/CatalogApi.cs`.
