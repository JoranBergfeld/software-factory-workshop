---
title: Add a Reviews API to eShop
---

## The problem

eShop has no product reviews. A customer who wants to know what other buyers thought of a product has nothing to read, and the catalog has nowhere to keep a review.

## The outcome you want

A new service, the Reviews API, that stores product reviews and returns them by product. It runs under the eShop AppHost next to the other services and starts with them on `aspire start`.

- The project is `src/Reviews.API`, an ASP.NET Core minimal API on `net11.0` that references `src/eShop.ServiceDefaults` and calls `AddServiceDefaults()` and `MapDefaultEndpoints()`.
- The AppHost registers it as `reviews-api` in `src/eShop.AppHost/AppHost.cs`, with an HTTP health check on `/health`.
- It listens on `http://localhost:5250`, set in its `Properties/launchSettings.json`.
- `POST /api/reviews` takes `{ "productId": 1, "rating": 5, "text": "..." }` and answers 201 Created with the stored review, which has an `id`.
- `GET /api/reviews?productId=<id>` answers 200 OK with a JSON array of that product's reviews, and an empty array when there are none.
- A rating outside 1 to 5 is answered with 400 Bad Request, and nothing is stored.

Reviews are kept in memory and are lost when the service stops. A database, sign-in, the web app and the Catalog API are outside this ticket.

## How you will know it works

Start eShop with `aspire start` at the repository root, then run `bash workshop/greenfield/checks/reviews-api-check.sh`, or `pwsh workshop/greenfield/checks/reviews-api-check.ps1` from PowerShell. The check prints one line for each criterion below except the first, which you check in the dashboard.

- [ ] The Aspire dashboard lists `reviews-api` with the other resources, and it reaches the Running state.
- [ ] `GET http://localhost:5250/health` answers 200.
- [ ] `POST http://localhost:5250/api/reviews` with a rating of 5 answers 201, and the response holds an `id`.
- [ ] `GET http://localhost:5250/api/reviews?productId=1` answers 200 with a JSON array that holds the review just posted.
- [ ] `POST http://localhost:5250/api/reviews` with a rating of 9 answers 400.
