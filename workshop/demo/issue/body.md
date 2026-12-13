## What to change

Let shoppers compare prices in the static catalog. Add one sort control beside the filters.

## Acceptance criteria

- Default preserves catalog order. Ascending and descending sort by price, breaking ties by ascending ID.
- Changing order retains existing filters and leaves the source array intact.
- Reload restores the selection. Invalid or unavailable storage defaults safely and sorting still works.
- Opening app/index.html directly supports all three choices.
- Node tests cover ties and Playwright covers filters, storage and reload.
