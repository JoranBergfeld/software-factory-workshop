# Planning-poker examples

These are twelve eShop tickets a team sized in planning poker before the factory existed. Each person voted in story points, and the team talked until it agreed. The classification agent reads this table and compares a new ticket with it.

Points map to sizes: 1 or 2 points is small, 3 or 5 is medium, and 8 or more is large.

| ID | Ticket | Type | Cross-cutting | Votes | Agreed size | What settled it |
| --- | --- | --- | --- | --- | --- | --- |
| PP-01 | Catalog search returns the same item twice when its name and description both match | bug | no | 1, 2, 2, 3 | small | One query in `Catalog.API` and a test. |
| PP-02 | Filter catalog items by a price range | feature | no | 3, 5, 5, 5 | medium | A new query parameter, a new filter in the web app and paging tests for both. |
| PP-03 | Catalog API returns 500 when `pageSize` is 0 | bug | no | 1, 1, 2, 1 | small | An input check in `Apis/CatalogApi.cs` and one test. The API already answers 400 for other bad values. |
| PP-04 | Update the Npgsql package in the Catalog API | chore | no | 1, 2, 1, 1 | small | No code change beyond the version, and the tests cover the data access. |
| PP-05 | Let a customer save a basket item for later | feature | no | 5, 5, 3, 8 | medium | Basket model, its gRPC contract and the basket page change. The 8 came from a worry about the gRPC contract, and the team kept the old fields to avoid a breaking change. |
| PP-06 | Order stays on Submitted when the stock-confirmed event arrives twice | bug | no | 3, 5, 3, 3 | medium | The fix is in `Ordering.API` alone, but reproducing a duplicate event needs an integration test. |
| PP-07 | Show a paged order history on the user page | feature | no | 3, 3, 5, 3 | medium | The Ordering API already has the query. The work is the web app page and paging. |
| PP-08 | Move every service's health checks into `eShop.ServiceDefaults` | chore | yes | 8, 8, 5, 13 | large | Every service changes, and a mistake takes all of them out of the AppHost's health view. |
| PP-09 | The checkout button submits the order twice on a double click | bug | no | 2, 1, 2, 2 | small | One component in the web app and an end-to-end check. |
| PP-10 | Retry integration events that fail to publish, in every service that uses the outbox | feature | yes | 8, 13, 8, 8 | large | `IntegrationEventLogEF`, the event bus and three services change together, and messages already in the outbox must still go out. |
| PP-11 | Pay with a gift card at checkout | feature | yes | 13, 8, 13, 13 | large | Ordering, the payment processor and the web app change, and nobody had decided where the balance lives. |
| PP-12 | Rename the unclear method names in the basket repository | chore | no | 1, 1, 1, 2 | small | No behaviour changes, and the existing tests cover it. |

Two things showed up when the team compared these sizes with how long the work took. Tickets that changed a contract between services (PP-05, PP-10) took longer than voted. Tickets confined to one endpoint (PP-01, PP-03, PP-09) took about as long as voted.
