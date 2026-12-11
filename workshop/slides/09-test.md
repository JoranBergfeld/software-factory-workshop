# Test

Test is the seventh lane. This first iteration has no Test lab.

::: notes
Participants will ask where Test went, usually around the Build lab. The next two slides are the answer.
:::

## Why there is no Test lab

- Cross-unit end-to-end testing usually lives in a separate repository, with its own environments and its own owners.
- Building it would need a second codebase and a second story. The workshop keeps one.
- What remains for this repository is verification of the unit under change, and Build and Review already own that.

::: notes
The Test lane exists in the model. Its first-iteration content is folded into the lanes that touch the unit under change. A later iteration can give it a lab of its own.
:::

## Where the unit under change is verified

| Lane | What it does |
| --- | --- |
| Build | Writes unit and integration tests, and contract tests where they apply, and hands them off with the candidate |
| Review | Runs the tests, requires 100% diff coverage and runs a security scan, before any merge |

::: notes
Diff coverage is the link between the two lanes. Build's agent writes the tests, and Review's checks refuse a change whose new lines no test exercises. The longer-term aim is 100% coverage of the unit under change.
:::
