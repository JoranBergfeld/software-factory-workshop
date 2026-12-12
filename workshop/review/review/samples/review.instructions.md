---
applyTo: "src/**,tests/**"
---

# Review instructions

These instructions say what a review of a change to the shop looks for and what blocks a merge. Every Copilot surface reads them from `.github/instructions/`: the `candidate-review` agent, Copilot CLI's review commands, Copilot code review on a hosted pull request, and the agent that writes the change. A person owns this file. An agent reads it and does not edit it.

A review judges two dimensions, quality and security. The checks runner already runs the tests, measures diff coverage and runs a security scan, so a review does not repeat what they report. It judges what a check cannot.

## Quality

- The change does what the ticket's acceptance criteria say, and nothing the ticket does not ask for.
- A new or changed behaviour has a test that would fail without the change. A test that only calls the code and asserts nothing does not count.
- An API that returns an error uses `TypedResults` with `ProblemDetails`, as the rest of `src/Catalog.API/Apis/CatalogApi.cs` does, and declares the response with `ProducesResponseType`.
- A limit or a magic number has a name, such as `MaxItemsPerBatch`.
- Names follow the code around them. Comments say why, not what.

## Security

- Input from a request never becomes part of a SQL string. EF Core queries use LINQ, or `FromSql` with interpolated parameters. `FromSqlRaw` with text built from input is SQL injection.
- An endpoint that changes data requires authorization, as the routes for modifying catalog items do.
- No secret, connection string or token is committed. Configuration comes from the AppHost or the environment.
- An error response does not include a stack trace, an exception message or a SQL statement.
- A new package is one the team already uses, or the ticket names it.

## What blocks a merge

A finding blocks the merge when the candidate must not reach `main` until it is fixed:

- any security finding from the list above
- a change that does not do what an acceptance criterion says
- a change outside what the ticket asks for, such as an edit to `workshop/review/coverage.yml` or to a service the ticket does not name

Everything else is a finding that does not block: a missing test case, a name, a comment, a style point. The developer reads it, and the human who approves decides whether it matters.

When you are not sure whether a finding blocks, it does not, and the message says what you were not sure of.
