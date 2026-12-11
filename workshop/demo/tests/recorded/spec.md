## Spec

### Ticket

#7

### Outcome

A shopper can sort the catalog by price, lowest first or highest first, in the Catalog API and on the web app's catalog page. Without a sort choice the catalog keeps its current order.

### Boundaries

The work changes `GetAllItems` in `src/Catalog.API/Apis/CatalogApi.cs`, the catalog page in `src/WebApp/Components/Pages/Catalog/Catalog.razor` and the tests in `tests/Catalog.FunctionalTests`. Version 1 of the API, the database and the integration events stay as they are. The new query parameter `sort` is an addition to version 2 of the public API.

### Acceptance criteria

- [ ] `GET /api/catalog/items?api-version=2.0&sort=price-asc` returns items in ascending price, with items of the same price ordered by id, and `sort=price-desc` returns them in descending price.
- [ ] `GET /api/catalog/items?api-version=2.0&sort=name` returns 400 with a problem details body.
- [ ] Requesting every page with `sort=price-asc` and a page size of 5 returns each catalog item exactly once.
- [ ] Without `sort`, the response of `GET /api/catalog/items?api-version=2.0` is the same as before the change.
- [ ] On the web app's catalog page, choosing "Price: low to high" lists the items in ascending price and puts `sort=price-asc` in the page's query string, and reloading the page keeps that order.
