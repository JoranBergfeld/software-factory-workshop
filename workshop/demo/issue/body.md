## What to change

A shopper can sort the catalog by price, lowest first or highest first.

The Catalog API's version 2 items endpoint, `GET /api/catalog/items` (`GetAllItems` in `src/Catalog.API/Apis/CatalogApi.cs`), takes a new optional query parameter `sort` with two values, `price-asc` and `price-desc`. Without the parameter the order stays as it is today. Sorting applies before paging and together with the existing `name`, `type` and `brand` filters. Items with the same price keep a fixed order by id, so a page never repeats or skips an item.

The catalog page in the web app (`src/WebApp/Components/Pages/Catalog/Catalog.razor`) gets a sort control with three choices: the current order, price low to high, and price high to low. The choice is kept in the page's query string, next to the brand and type filters.

## Acceptance criteria

- `GET /api/catalog/items?api-version=2.0&sort=price-asc` returns items in ascending price, and `sort=price-desc` in descending price.
- An unknown `sort` value returns 400 with a problem details body, as the endpoint does for other bad input.
- Paging through every page with a sort returns each item exactly once.
- Without `sort`, the response is the same as before the change.
- The catalog page sorts by price when the shopper picks a sort choice, and the choice survives a page reload.
- Tests in `tests/Catalog.FunctionalTests` cover both directions, the unknown value and paging.

## Boundaries

Nothing outside `src/Catalog.API`, `src/WebApp` and their tests changes. There is no database change and no change to any integration event. Version 1 of the API does not change.
