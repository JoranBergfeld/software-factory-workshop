## Spec

### Ticket

#1

### Outcome

A customer cannot add an item with no stock to the shopping bag from its item page.

### Boundaries

`src/WebApp/Components/Pages/Item/ItemPage.razor` only. The catalog page, the Catalog API and Ordering do not change.

### Acceptance criteria

- [ ] On the item page of an item whose `AvailableStock` is 0, the page shows "Out of stock" and no "Add to shopping bag" button.
- [ ] On the item page of an item whose `AvailableStock` is 1 or more, the page shows the "Add to shopping bag" button, as it does today.
