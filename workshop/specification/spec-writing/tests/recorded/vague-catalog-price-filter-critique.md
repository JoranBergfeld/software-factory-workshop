Spec critique of #1

| Criterion | Verifiable | What is missing |
| --- | --- | --- |
| The price filter is easy to use. | no | Names no action and no result. Rewrite: "On the catalog page, choosing a price band shows only items in that band, in one click." |
| Filtering is fast. | no | Names no number and no conditions. Rewrite: "`GET /api/catalog/items?priceBand=<id>` answers in under 500 ms with the seeded catalog." |
| The catalog page shows the right products for the chosen price band. | no | "Right" is not defined. Say whether a band's bounds are inclusive and what an item priced exactly on a bound shows in. |
| The Catalog API supports filtering by price band. | yes | Checkable as written. Name the endpoint and the parameter so that a test can call it. |

Verifiable criteria: 1 of 4
ADR: needed, price bands are stored in a new table in the catalog database
Glossary: price band
