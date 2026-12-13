## Spec

### Ticket

#7

### Outcome

Shoppers can compare prices in the catalog.

### Boundaries

Change the catalog, its markup and tests only. Keep the existing filter behavior.

### Acceptance criteria

- [ ] Default preserves catalog order. Ascending and descending sort by price, breaking ties by ascending ID.
- [ ] Changing order retains existing filters and leaves the source array intact.
- [ ] Reload restores the selection. Invalid or unavailable storage defaults safely and sorting still works.
- [ ] Opening app/index.html directly supports all three choices.
- [ ] Node tests cover ties and Playwright covers filters, storage and reload.
