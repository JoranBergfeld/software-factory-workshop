---
title: Put a correlation ID on every log line across the services
---

## What to change

Every request gets a correlation ID at the web app. Catalog, Basket, Ordering, the order processor and the payment processor pass it on, over HTTP, gRPC and the RabbitMQ event bus, and write it on every log line. The setup goes in `src/eShop.ServiceDefaults` so that every service picks it up.

## Why now

Following one checkout through six services' logs takes an hour today, because nothing ties the lines together.

## What must keep working

Every existing endpoint and integration event. Messages already in a queue have no correlation ID and must still be processed.
