## Spec

### Ticket

#1

### Outcome

A customer cannot add an item with no stock to the shopping bag from its item page.

### Boundaries

Use product.stock and the Add button in app/js/main.js. Leave checkout unchanged.

### Acceptance criteria

- [ ] On the item page of an item whose `stock` is 0, the page shows "Out of stock" and no "Add to shopping bag" button.
- [ ] On the item page of an item whose `stock` is 1 or more, the page shows the "Add to shopping bag" button, as it does today.
