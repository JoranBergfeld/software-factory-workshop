## Wayfinder map

### Destination

Enough decided to split the work into short specs: a customer never pays for an order that is rejected for missing stock. They see that an item is out of stock on the catalog page and the item page, and an item in the shopping bag that runs out is caught before checkout.

### Decisions

#### Where checkout learns the stock

Should checkout read current product stock or use a snapshot from the basket?

#### What happens to an item in the shopping bag that runs out

A customer added an item while it was in stock, and its stock is now 0. Is the item removed from the bag, kept and marked, or kept until checkout refuses the order? Who sees what, and when?

#### How to report missing stock

Show one message per product or one summary?

### Out of scope

- Reserving stock while an item sits in the shopping bag.
- Back-in-stock notices.
