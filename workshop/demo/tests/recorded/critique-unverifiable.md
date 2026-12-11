Spec critique of #7

| Criterion | Verifiable | What is missing |
| --- | --- | --- |
| `sort=price-asc` returns items in ascending price, `sort=price-desc` in descending price | yes | |
| `sort=name` returns 400 with a problem details body | yes | |
| Every page with `sort=price-asc` and page size 5 returns each item once | yes | |
| Without `sort`, the response is the same as before | no | "the same as before" names no response. Rewrite: the response equals the one recorded on `main` for the same request. |
| Choosing "Price: low to high" on the catalog page sorts by price and survives a reload | yes | |

Verifiable criteria: 4 of 5
ADR: not needed
Glossary: none
