---
title: Catalog page shows an error when I go back past the first page
---

## What happened

On the catalog page I clicked the previous-page link from the first page. The address bar showed `?page=-1` and the page said "An error occurred while loading the catalog." The browser's network tab showed the Catalog API answering 500 to `GET /api/catalog/items?pageIndex=-1&pageSize=12`.

## What you expected

To stay on the first page, or to see a message that there is no earlier page.

## Steps to reproduce

1. Run eShop with `aspire start` and open the web app.
2. Open `http://localhost:5045/?page=-1`.

## Where

The catalog page in `src/WebApp`, and the Catalog API behind it.
