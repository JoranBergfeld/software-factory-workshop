## Spec

### Ticket

#1

### Outcome

A customer sees on the catalog page and on the item page that an item has no stock, and cannot add it to the shopping bag.

### Boundaries

Use product.stock and the Add button in app/js/main.js. Leave checkout unchanged.

### Acceptance criteria

- [ ] On the item page of an item whose `stock` is 0, the page shows "Out of stock" and no "Add to shopping bag" button.
- [ ] On the catalog page, an item whose `stock` is 0 shows "Out of stock" under its price.
- [ ] An item whose `stock` is 1 or more shows the "Add to shopping bag" button, as it does today.
- [ ] The stock shown is current.
