# Build

Build owns one outcome: a runnable candidate with its tests, handed to Review.

::: notes
Build starts on ready-for-build. That label comes from three places: Classification for small, clear work, Specification for a build-ready spec, and Review when it returns findings.
:::

## Build activities

One activity, implementation.

- It starts on `ready-for-build`.
- It writes the change, its unit and integration tests, and contract tests where they apply.
- It hands off a runnable candidate and its PR, or the local equivalent, under `ready-for-review`.

::: notes
The handoff is a contract. Review starts from the label and finds the candidate and its tests where the contract says they are.

The tests Build writes are the evidence Review needs for the unit under change. That is where most of the Test lane's work lands in this iteration.
:::

## Limits the agent works inside

| Category | Examples |
| --- | --- |
| What it may touch | Paths, branches, dependencies |
| What it may invoke | Network, secrets, shell |
| What it must never do silently | Force-push, skip hooks, amend other people's commits |

The agent may fix a failure inside its permissions and retry up to the allowed limit. It escalates when it needs authority it lacks, meets a decision it cannot make, or runs out of retries.

::: notes
These three categories came from the call notes on the Build ticket. Participants fill them in for their own service.

A decision it cannot make is, for example, an acceptance criterion with two reasonable readings. The agent stops and escalates. It does not guess.
:::

## Build maturity steps

Build describes its curve in its own words.

| Maturity step | How it runs |
| --- | --- |
| 1 Baseline | A developer triggers it and supplies the context |
| 2 Reusable agent | A developer triggers a reusable implementation agent |
| 3 Automatic for a category | The state label fires the agent for an eligible category of work |

::: notes
At the first maturity step, the developer types the context into the prompt every time. The starter agent captures that context so nobody types it again.

"Automatically triggered" means exactly that the ready-for-build label fires the agent, with no developer in between.
:::

## Build progression criteria

| From | To | Evidence |
| --- | --- | --- |
| Baseline | Reusable agent | A developer can inspect the agent's configuration and confirm it covers the service's expected work and handoff |
| Reusable agent | Automatic for a category | A human authorizes the category and its boundaries. Supervised runs show the agent respects its limits, escalates when it should and rarely needs a human override |

::: notes
Both rows end in a human decision. The first is a reading of the configuration. The second is a grant for one category of work, backed by supervised runs.
:::

## In the Build lab

The workshop supplies an invocation and a starter implementation agent.

1. Adapt the starter agent to one brownfield eShop service, and choose the context it reads.
2. Set what it may touch, what it may invoke and what it must never do silently.
3. Define the checks it runs and how often it may retry.
4. Configure the handoff: a runnable candidate, its PR or local equivalent, and `ready-for-review`.

::: notes
The custom agent is the packaging. What participants decide is the content: context, tools, permissions, checks and handoff.

Running a sample ticket through is optional, and only proves the loop works.

Optional: give the agent Playwright MCP so it can inspect the running Catalog page. Scripted browser tests are not part of this lab.
:::

## Not built in the Build lab

- The automatic maturity step. The state label does not fire your agent today. You play the trigger.
- The supervised runs that would justify it.

::: notes
The instructor demonstration shows the automatic maturity step: ready-for-build fires headless Copilot CLI in GitHub Actions. That run is a demonstration under a policy written for it. It is not evidence that the category has earned it.
:::
