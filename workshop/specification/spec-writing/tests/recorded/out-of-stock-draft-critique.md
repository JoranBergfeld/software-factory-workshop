Spec critique of #1

| Criterion | Verifiable | What is missing |
| --- | --- | --- |
| On the item page of an item whose `AvailableStock` is 0, the page shows "Out of stock" and no "Add to shopping bag" button. | yes | Checkable as written. |
| On the catalog page, an item whose `AvailableStock` is 0 shows "Out of stock" under its price. | yes | Checkable as written. |
| An item whose `AvailableStock` is 1 or more shows the "Add to shopping bag" button, as it does today. | yes | Checkable as written. |
| The stock shown is current. | no | "Current" names no time. Rewrite: "After an order takes the last unit of an item, reloading its item page shows "Out of stock"." |

Verifiable criteria: 3 of 4
ADR: not needed
Glossary: none
