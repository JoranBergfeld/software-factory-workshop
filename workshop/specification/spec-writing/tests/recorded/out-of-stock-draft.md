## Spec

### Ticket

#1

### Outcome

A customer sees on the catalog page and on the item page that an item has no stock, and cannot add it to the shopping bag.

### Boundaries

The Catalog API already stores `AvailableStock` on each catalog item. The web app's `CatalogItem` record in `src/WebAppComponents/Catalog/CatalogItem.cs` gets the field, the catalog list marks items with no stock, and `src/WebApp/Components/Pages/Item/ItemPage.razor` replaces the "Add to shopping bag" button for them. The Catalog API's contract and the catalog database do not change. Ordering's stock check stays as it is.

### Acceptance criteria

- [ ] On the item page of an item whose `AvailableStock` is 0, the page shows "Out of stock" and no "Add to shopping bag" button.
- [ ] On the catalog page, an item whose `AvailableStock` is 0 shows "Out of stock" under its price.
- [ ] An item whose `AvailableStock` is 1 or more shows the "Add to shopping bag" button, as it does today.
- [ ] The stock shown is current.
