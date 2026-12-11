Resolution of #2, Where checkout learns the stock

Decided by: ana

Checkout asks the Catalog API for the stock of every item in the shopping bag before the order is placed. When an item has too little stock, checkout stops and names the item. Ordering's check after the order is placed stays as it is, for the stock that changes between the two checks.

What this rules out: a copy of the stock in the Basket API.
What it needs: an ADR for the stock check that checkout calls. #4 decides its shape.

Questions asked: 4. The person took the recommended answer on 3 of them and changed the answer on where the check runs.
