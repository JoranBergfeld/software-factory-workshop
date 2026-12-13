Spec critique of #7

| Criterion | Verifiable | What is missing |
| --- | --- | --- |
| Default preserves catalog order. Ascending and descending sort by price, breaking ties by ascending ID. | yes | |
| Changing order retains existing filters and leaves the source array intact. | yes | |
| Reload restores the selection. Invalid or unavailable storage defaults safely and sorting still works. | yes | |
| Opening app/index.html directly supports all three choices. | no | Specify the fallback. |
| Node tests cover ties and Playwright covers filters, storage and reload. | yes | |

Verifiable criteria: 4 of 5
ADR: not needed
Glossary: none
