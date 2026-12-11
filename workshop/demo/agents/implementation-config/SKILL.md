---
name: implementation-config
description: The configuration of the implementation agent in the instructor demonstration. The service context it reads, the limits on what it may touch and invoke, the checks it runs before handing over, and how it hands over. Read it before implementing any ticket. A person owns this file; an agent never edits it.
---

# Implementation agent configuration for the demonstration

The implementation agent reads this file before every ticket and does only what it allows. This is a filled-in copy of the Build lab's starter configuration, `workshop/build/implementation/samples/implementation-config/SKILL.md`, for the demonstration's category: a medium feature in the Catalog API and the catalog page of the web app. The demonstration installs it as `.github/skills/implementation-config/SKILL.md`. When something you need is not written here, stop and escalate.

## Service context

- The Catalog API is in `src/Catalog.API`. Its routes are in `Apis/CatalogApi.cs`, under two API versions, 1.0 and 2.0. `GetAllItems` serves `GET /api/catalog/items` and takes its filters and its paging from the query string.
- It reads and writes PostgreSQL through Entity Framework Core. A query has to translate to SQL: a string comparison or an ordering that EF Core cannot translate fails at run time, not at build time.
- Bad input to a route returns 400 with a problem details body. The routes already declare it with `[ProducesResponseType<ProblemDetails>(StatusCodes.Status400BadRequest, "application/problem+json")]`. A route that returns it gets a `Results<Ok<...>, ProblemHttpResult>` return type and returns `TypedResults.Problem(...)` with status 400.
- Its tests are the functional tests in `tests/Catalog.FunctionalTests`. They start the API with a PostgreSQL container, so Docker must be running. They are the Catalog API's integration tests: eShop has no unit test project for it. A new route behaviour gets a test there that calls the route through the test's `HttpClient` and checks the response.
- The web app's catalog page is `src/WebApp/Components/Pages/Catalog/Catalog.razor`. It reads its filters from the query string with `[SupplyParameterFromQuery]` and calls the API through `src/WebAppComponents/Services/CatalogService.cs`. The web app has no test project.
- The web app and the Ordering API call the Catalog API. A new optional query parameter on a version 2.0 route is an addition to the contract. A changed or removed parameter, or a changed response, is a breaking change: stop and escalate.

## Limits

What it can touch:

- `src/Catalog.API/`, `src/WebApp/Components/Pages/Catalog/`, `src/WebAppComponents/Services/` and `tests/Catalog.FunctionalTests/`. No other path. Never `workshop/`, `.github/` or a file named in `workshop/review/review/checks/risk-paths.txt`.
- The branch `candidate/<n>` only. Never commit to `main`.
- No new package and no upgrade of a package. No database migration.

What it can invoke:

- Shell commands: `git`, `dotnet` and the workshop's `bash` scripts. The invocation, `workshop/build/implementation/samples/implement.sh`, allows these and denies the rest of its list.
- No network beyond restoring the packages the projects already reference. No URL fetch.
- No secret and no environment variable that holds one.

What it must never do silently:

- Push, force-push, or rebase. The workflow pushes `candidate/<n>` after the handoff command accepts it.
- Skip a hook with `--no-verify`, or amend a commit.
- Change a label other than through the handoff command and the escalation command.
- Edit `workshop/review/coverage.yml`, the diff-coverage threshold.

## Checks

Run these from the repository root on `candidate/<n>`, in this order. Each passes when it exits 0.

```
dotnet build src/Catalog.API/Catalog.API.csproj
dotnet build src/WebApp/WebApp.csproj
dotnet test --project tests/Catalog.FunctionalTests/Catalog.FunctionalTests.csproj
```

Every line you add or change in `src/Catalog.API` must be run by a test in `tests/Catalog.FunctionalTests`: Review requires 100% diff coverage. The number of retries is `bash workshop/escalation/limit.sh build`.

## Handoff

- Hand over the branch `candidate/<n>`, made from `main`, with the change and its tests, in commits whose messages start `Ticket <n>:`.
- Switch back to `main` and run `bash workshop/build/implementation/checks/handoff.sh <n>`. It sets `ready-for-review` when the candidate has commits of its own and changes a file under `tests/`.
- Then say in a few lines which branch and revision you handed over, which checks ran, and which tests you added. The workflow pushes the branch and opens the pull request, which links to the issue.
