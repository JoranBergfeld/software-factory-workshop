---
title: Catalog name search ignores case
---

## What happened

Typing `alpine` in the catalog's name box shows no products. Typing `Alpine` shows the products whose names start with `Alpine`, such as `Alpine Fusion Goggles`. A shopper who types the name in lower case finds nothing.

## What you expected

The name filter matches the start of a product's name whatever the case of the letters.

## Acceptance criteria

- `filterByName(products, "alpine")` returns the same products as `filterByName(products, "Alpine")`.
- `filterByName(products, "wanderer")` returns the Wanderer Black Hiking Boots.
- A test in `app/js/catalog.test.js` covers both.

## Where

`app/js/catalog.js`, the function `filterByName`.
