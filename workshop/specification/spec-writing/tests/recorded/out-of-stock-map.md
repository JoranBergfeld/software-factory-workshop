## Wayfinder map

### Destination

Enough decided to split the work into short specs: a customer never pays for an order that is rejected for missing stock. They see that an item is out of stock on the catalog page and the item page, and an item in the shopping bag that runs out is caught before checkout.

### Decisions

#### Where checkout learns the stock

Today Ordering asks Catalog to confirm the stock after the order is placed, through the `OrderStatusChangedToAwaitingValidation` integration event, and the customer finds out after paying. Should checkout ask the Catalog API before the order is placed, should the Basket API keep a copy of the stock, or should the order stay as it is and only the message to the customer change?

#### What happens to an item in the shopping bag that runs out

A customer added an item while it was in stock, and its stock is now 0. Is the item removed from the bag, kept and marked, or kept until checkout refuses the order? Who sees what, and when?

#### Whether the Catalog API's contract changes

The web app reads `AvailableStock` from the Catalog API today. If checkout or the Basket API needs a stock check of its own, is that a new endpoint, a new field, or a new integration event? A change to a public contract needs an ADR in `docs/adr/`.

### Out of scope

- Reserving stock while an item sits in the shopping bag.
- Back-in-stock notices.
