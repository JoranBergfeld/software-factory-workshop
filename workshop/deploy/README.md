# Deploy

Deploy owns getting an accepted revision in front of users and deciding how much exposure it gets. The words used here are defined in the [glossary](../../GLOSSARY.md).

## Activities

Deploy has three activities, and each has its own maturity curve.

| Activity | What it does | Folder |
| --- | --- | --- |
| Deployment | Puts the accepted revision into its target environment. | [deployment/](deployment/README.md) |
| Rollout verification | Collects and evaluates health evidence for the deployed revision. | `rollout-verification/` |
| Release control | Decides whether exposure widens, holds or rolls back, and applies it. | `release-control/` |

The local lab covers Deployment. Rollout verification and release control are taught in the optional Azure walkthrough, which needs a provisioned environment where two revisions can split traffic. [workshop/azure/](../azure/README.md) provisions it before the workshop and tears it down after.

## State labels

Deploy starts on `ready-for-deploy`, which Review sets when it merges a change. A successful rollout closes the work ticket with its final exposure and health evidence. An authorized rollback keeps the ticket with Deploy and records the outcome. An activity that cannot go on sets `escalate to human`, and the work waits until a person relabels it.

The local Deployment lab uses no ticket. It needs only the running service and one file edit.

## Maturity curves

Deploy describes its curves in its own words. Each row gives the activity's baseline and the evidence that justifies the next maturity step.

| Activity | Baseline | Progression criteria |
| --- | --- | --- |
| Deployment | A developer runs the starter script and checks the resulting revision. | Agent execution on request follows reliable selection of the accepted revision and intended target. Automatic deployment for an eligible class follows supervised evidence that retries are safe and failures escalate. |
| Rollout verification | A developer runs the probe and inspects the health data. | The agent can gather and summarize evidence once it reliably attributes it to the correct revision. The result can drive the gate once it correctly distinguishes healthy, failing and inconclusive runs. |
| Release control | A developer approves each proposed traffic change. | A human can authorize automatic rollback after successful rehearsal. Automatic widening is authorized separately after reliable gate decisions in healthy and degraded rollouts. Missing or inconclusive evidence holds the current exposure. |

Graduation in Deploy is granted separately for rollback and for widening. A workshop run shows what that evidence looks like. It does not produce it.
