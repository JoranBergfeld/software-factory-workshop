# Deploy

Deploy owns one outcome: the accepted revision is running in its target environment, and its exposure is decided.

::: notes
Deploy starts on ready-for-deploy, which Review sets on merge. A successful rollout closes the work ticket with its final exposure and health evidence. An authorized rollback keeps the ticket with Deploy and records the outcome.
:::

## Deploy activities

Three activities, each with its own maturity curve.

| Activity | What it does |
| --- | --- |
| Deployment | Puts the accepted revision into its target environment |
| Rollout verification | Collects and evaluates health evidence for the deployed revision |
| Release control | Decides how much exposure the revision gets: widen, hold or roll back |

::: notes
These are the glossary's three Deploy terms. Splitting them matters because they earn autonomy separately. An agent that deploys reliably has not shown that it can judge health evidence, and an agent that judges health evidence well has not been trusted to widen traffic.
:::

## Deploy maturity steps

Deploy describes each activity's curve in its own words. Every curve starts at a human baseline.

| Activity | Baseline | Next maturity step | After that |
| --- | --- | --- | --- |
| Deployment | A developer runs the deploy script and checks the resulting revision | The agent deploys on request | Automatic deployment for an eligible class of change |
| Rollout verification | A developer runs the probe and inspects the health data | The agent gathers and summarizes the evidence | Its result drives the release decision |
| Release control | A developer approves each proposed traffic change | Automatic rollback, granted by a human | Automatic widening, granted separately |

::: notes
Read the release control row slowly. Rollback and widening are two grants, and a team can give the first without the second. Rollback needs a successful rehearsal. Widening needs reliable decisions in both healthy and degraded rollouts.
:::

## Deploy progression criteria

| Activity | Evidence |
| --- | --- |
| Deployment | Agent execution on request follows reliable selection of the accepted revision and the intended target. Automatic deployment follows supervised evidence that retries are safe and failures escalate. |
| Rollout verification | The agent can gather evidence once it reliably attributes it to the correct revision. Its result can drive the decision once it tells healthy, failing and inconclusive runs apart. |
| Release control | Automatic rollback after a successful rehearsal. Automatic widening after reliable decisions in healthy and degraded rollouts. |

Missing or inconclusive evidence holds the current exposure.

::: notes
The last line is the default for every maturity step. When the agent cannot tell, nothing widens and nothing rolls back on a guess.
:::

## In the Deploy lab

The core lab runs locally, with eShop running and hot reload off.

1. Edit one file so the Ordering API's checkout endpoint, `POST /api/orders/draft`, returns a visibly different response.
2. Query the running endpoint. It still returns the old response.
3. With Copilot, build one repeatable command that rebuilds and restarts the service, waits for readiness and checks the live endpoint for the expected response.
4. Run it. A stale response or a failed check makes the command fail.

The old response before and the new response after are the evidence.

::: notes
Step 2 is the point of the lab. Changing code and serving it are different events, and only evidence from the live endpoint tells you the second one happened.

The lab covers the Deployment activity. It needs only the running service and one file edit, and it uses no ticket. The edit adds a `note` field to the draft order, and the sample command in the lab folder ends with a `DEPLOYED` or `STALE` line.
:::

## The Azure walkthrough

Optional, for participants who provisioned Azure before the day.

- A starter deployment script and a prepared revision on Azure Container Apps.
- Build a small rollout check with Copilot: a synthetic checkout probe, revision health from Azure Monitor through Azure MCP, and a simple release policy.
- One healthy case advances the canary. One failing case exercises rollback.

::: notes
Azure CLI makes deployment and traffic changes repeatable. Feature flags and A/B testing are guided extensions.

Participants without Azure follow a guided checkpoint of the same walkthrough.
:::

## Not built in the Deploy lab

- Automatic deployment for a class of change.
- Rollout verification driving the release decision without a human.
- Automatic rollback and automatic widening.

::: notes
The Azure walkthrough builds the release policy and runs it on two prepared cases. Two cases are a rehearsal. They are not the record of healthy and degraded rollouts that a widening grant needs.
:::
