# Deploy

Deploy owns getting an accepted revision in front of users and deciding how much exposure it gets. The words used here are defined in the [glossary](../../GLOSSARY.md).

Start with the local [Deployment lab](deployment/README.md). If your team provisioned Azure, go on with the [Azure walkthrough](#azure-walkthrough); without Azure, read the [guided checkpoint](#guided-checkpoint). Every script runs from bash and from PowerShell 7: each step shows the bash command first and the PowerShell command after it.

## Activities

Deploy has three activities, and each has its own maturity curve.

| Activity | What it does | Folder |
| --- | --- | --- |
| Deployment | Puts the accepted revision into its target environment. | [deployment/](deployment/README.md) |
| Rollout verification | Collects and evaluates health evidence for the deployed revision. | [rollout-verification/](rollout-verification/README.md) |
| Release control | Decides whether exposure widens, holds or rolls back, and applies it. | [release-control/](release-control/README.md) |

The local lab covers Deployment. Rollout verification and release control are taught in the optional Azure walkthrough below, which needs a provisioned environment where two revisions can split traffic. [workshop/azure/](../azure/README.md) provisions it before the workshop and tears it down after. Without Azure, follow the [guided checkpoint](#guided-checkpoint).

## State labels

Deploy starts on `ready-for-deploy`, which Review sets when it merges a change. A successful rollout closes the work ticket with its final exposure and health evidence. An authorized rollback keeps the ticket with Deploy and records the outcome. An activity that cannot go on sets `escalate to human`, and the work waits until a person relabels it.

The local Deployment lab uses no ticket. It needs only the running service and one file edit.

## Maturity curves

Deploy describes its curves in its own words. Each row gives the activity's baseline and the evidence that justifies the next maturity step.

| Activity | Baseline | Progression criteria |
| --- | --- | --- |
| Deployment | A developer runs the starter script and checks the resulting revision. | Agent execution on request follows reliable selection of the accepted revision and intended target. Automatic deployment for an eligible class follows supervised evidence that retries are safe and failures escalate. |
| Rollout verification | A developer runs the probe and inspects the health data. | The agent can gather and summarize evidence once it reliably attributes it to the correct revision. The result can drive the release decision once it correctly distinguishes healthy, failing and inconclusive runs. |
| Release control | A developer approves each proposed traffic change. | A human can authorize automatic rollback after successful rehearsal. Automatic widening is authorized separately after reliable release decisions in healthy and degraded rollouts. Missing or inconclusive evidence holds the current exposure. |

Graduation in Deploy is granted separately for rollback and for widening. A workshop run shows what that evidence looks like. It does not produce it.

## Azure walkthrough

The walkthrough is optional and needs the Azure lane. On Azure Static Web Apps Free the gate is the Playwright smoke against the pull-request preview. The smoke must pass before the merge to `main`, which is the production deploy. Free does not split traffic by percentage. The sample rollout command below is the local simulation of that decision: a healthy revision is approved through to production, and a failing revision is rolled back. The rollout command covers all three activities:

| Part | Activity | Sample |
| --- | --- | --- |
| Deploy a prepared revision with no traffic, change traffic, roll back | Deployment | [deployment/samples/deploy-revision.sh](deployment/samples/deploy-revision.sh), [.ps1](deployment/samples/deploy-revision.ps1) |
| Probe the revision and collect its health from Azure Monitor | Rollout verification | [rollout-verification/samples/collect-evidence.sh](rollout-verification/samples/collect-evidence.sh), [.ps1](rollout-verification/samples/collect-evidence.ps1) |
| Decide widen, hold or roll back from the evidence | Release control | [release-control/samples/release-policy.sh](release-control/samples/release-policy.sh), [.ps1](release-control/samples/release-policy.ps1) |
| Take one ticket through the steps and record the outcome on it | Release control | [release-control/samples/rollout.sh](release-control/samples/rollout.sh), [.ps1](release-control/samples/rollout.ps1) |

The starter deployment script is given to you as it is. You build the other three parts with Copilot. Each activity's lab guide has the steps for its part, and each sample is a working version to compare with yours or to use if you run out of time.

Before the day, provision the environment with `bash workshop/azure/provision.sh` or `pwsh workshop/azure/provision.ps1` (see [workshop/azure/](../azure/README.md)). Each of the steps below runs from the repository root, in the dev container or in PowerShell 7 on your own machine.

1. Check that you are signed in and the environment answers:

   ```bash
   az account show --query name --output tsv
   bash workshop/azure/checkout-probe.sh
   ```

   ```powershell
   az account show --query name --output tsv
   pwsh workshop/azure/checkout-probe.ps1
   ```

   The probe prints a line that starts with `PASS:` and shows `"total":10`.

2. Put the two prepared work tickets in the tracker and play Review's merge on each:

   ```bash
   bash workshop/tracker/tracker.sh import workshop/deploy/deployment/seed/1-free-delivery-note.md
   bash workshop/tracker/tracker.sh import workshop/deploy/deployment/seed/2-delivery-estimate.md
   bash workshop/tracker/tracker.sh set-labels <first number> ready-for-deploy
   bash workshop/tracker/tracker.sh set-labels <second number> ready-for-deploy
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 import workshop/deploy/deployment/seed/1-free-delivery-note.md
   pwsh workshop/tracker/tracker.ps1 import workshop/deploy/deployment/seed/2-delivery-estimate.md
   pwsh workshop/tracker/tracker.ps1 set-labels <first number> ready-for-deploy
   pwsh workshop/tracker/tracker.ps1 set-labels <second number> ready-for-deploy
   ```

   `import` prints each ticket's number. `bash workshop/tracker/tracker.sh list` or `pwsh workshop/tracker/tracker.ps1 list` shows both on `ready-for-deploy`. The first ticket's accepted change adds a free delivery note to the draft order. The second adds a delivery estimate, and its code throws on every draft order.

3. Deploy the first ticket's revision:

   ```bash
   bash workshop/deploy/deployment/samples/deploy-revision.sh deploy --suffix note --change workshop/deploy/deployment/seed/free-delivery-note.patch
   ```

   ```powershell
   pwsh workshop/deploy/deployment/samples/deploy-revision.ps1 deploy --suffix note --change workshop/deploy/deployment/seed/free-delivery-note.patch
   ```

   It takes a few minutes to build and push the image. The last line is `DEPLOYED: ordering-api--note, ... 0% of traffic; ordering-api--<first revision> keeps 100%`. Nobody is sent to the new revision yet.

4. Build the parts of your rollout command with Copilot, in this order: the evidence collector ([rollout-verification lab](rollout-verification/README.md#lab)), the release policy and the rollout command ([release-control lab](release-control/README.md#lab)). Test each part on its own before you join them.

5. Run the rollout for the first ticket. With the sample:

   ```bash
   bash workshop/deploy/release-control/samples/rollout.sh --ticket <first number> --revision ordering-api--note
   ```

   ```powershell
   pwsh workshop/deploy/release-control/samples/rollout.ps1 --ticket <first number> --revision ordering-api--note
   ```

   Each traffic change is proposed with `Approve? [y/N]`. Type `y` each time. After each change the command probes the revision, waits two minutes for Azure Monitor and prints the evidence and the release policy's decision. You see `WIDEN` at 10%, 50% and 100%, and the last line is `ROLLED OUT: ordering-api--note has 100% of the traffic. Ticket <first number> is closed.` `bash workshop/tracker/tracker.sh show <first number>` or `pwsh workshop/tracker/tracker.ps1 show <first number>` shows `state: closed` and a comment with the final exposure, the decision at each step and the evidence at 100%.

6. Deploy the second ticket's revision:

   ```bash
   bash workshop/deploy/deployment/samples/deploy-revision.sh deploy --suffix estimate --change workshop/deploy/deployment/seed/delivery-estimate.patch
   ```

   ```powershell
   pwsh workshop/deploy/deployment/samples/deploy-revision.ps1 deploy --suffix estimate --change workshop/deploy/deployment/seed/delivery-estimate.patch
   ```

   The last line is `DEPLOYED: ordering-api--estimate, ... 0% of traffic; ordering-api--note keeps 100%`. The revision starts, because only the draft order endpoint throws and the health endpoint answers.

7. Run the rollout for the second ticket:

   ```bash
   bash workshop/deploy/release-control/samples/rollout.sh --ticket <second number> --revision ordering-api--estimate
   ```

   ```powershell
   pwsh workshop/deploy/release-control/samples/rollout.ps1 --ticket <second number> --revision ordering-api--estimate
   ```

   Approve the change to 10%. The evidence shows `0 of 10 probes passed` and only 5xx requests, and the release policy says `ROLL BACK`. Approve the rollback. The last line is `ROLLED BACK: ordering-api--estimate has no traffic and is deactivated. Ticket <second number> stays with Deploy.` The ticket is still open on `ready-for-deploy`, with a comment that records the decision, who authorized the rollback, the outcome and the evidence.

8. Check the traffic:

   ```bash
   az containerapp ingress traffic show --name ordering-api --resource-group rg-software-factory-workshop --output table
   bash workshop/azure/checkout-probe.sh
   ```

   ```powershell
   az containerapp ingress traffic show --name ordering-api --resource-group rg-software-factory-workshop --output table
   pwsh workshop/azure/checkout-probe.ps1
   ```

   `ordering-api--note` has 100%, and the probe passes.

A revision suffix can be used once. To run the walkthrough again, deploy with other suffixes.

## Guided checkpoint

Without Azure, follow both runs from their recorded output:

- [release-control/tests/recorded/healthy-run.txt](release-control/tests/recorded/healthy-run.txt): steps 3 and 5, and the closed ticket.
- [release-control/tests/recorded/failing-run.txt](release-control/tests/recorded/failing-run.txt): steps 6 and 7, and the ticket that stays with Deploy.

The recordings were made with the samples against the stand-ins for `az`, `dotnet` and `curl` in `release-control/tests/rollout-test.sh`, with `--settle 0` so the command does not wait for Azure Monitor. The PowerShell versions print the same lines, and the test checks both against the recordings. No run against a real Azure subscription has been recorded yet. The test fails when a sample's output no longer matches a recording. The revision that served before the walkthrough is called `ordering-api--first` in them.

What to look at in the healthy run:

- The `DEPLOYED` line: the new revision starts with 0% of the traffic. The deployment script gave the revision that served 100% first, so the new revision does not take the traffic the moment it exists.
- Every `EVIDENCE` line names `ordering-api--note`. The probe asked that revision through its own address, and Azure Monitor was asked for that revision's requests only.
- Each `PROPOSED` line waits for `y`. That is the baseline of release control: a person approves each traffic change.
- The comment on the closed ticket. Its table has one decision per step, and the evidence at 100% is in it. `ordering-api--first` keeps 0% and stays active, as the revision to recover to.

What to look at in the failing run:

- `ordering-api--note keeps 100%` in the `DEPLOYED` line: the healthy revision from the first run is now the one that serves.
- `probe: 0 of 10 passed` and `48 of 48 requests 5xx`. The probe and Azure Monitor agree here. Either one alone is enough for the policy to roll back.
- The rollback is proposed and approved like a widening. With `--auto rollback` it would be applied without asking; that grant is the second maturity step of release control.
- The ticket keeps `ready-for-deploy` and stays open. The comment records the decision, `approved at the terminal`, the outcome line and the evidence.

Two outcomes are not in the recordings. Evidence that is missing or inconclusive, for example when Azure Monitor has not counted the requests yet, makes the policy say `HOLD`: the exposure stays where it is and the ticket gets a comment saying why. A traffic change that fails sets `escalate to human` in place of `ready-for-deploy`. `release-control/tests/rollout-test.sh` covers both.

## Optional

These are described here and not built.

- Feature flags. The revision ships with the new behaviour switched off, and a flag in Azure App Configuration turns it on for a share of buyers. Exposure is then decided per request instead of per revision, and rolling back means switching the flag off, with no traffic change. The rollout evidence has to be split by flag state instead of by revision.
- A/B testing. Two revisions, or two flag states, run side by side at a fixed split while a business measure, such as the share of draft orders that become orders, is compared. The release policy then decides on that measure, and it needs enough requests on each side to tell the two apart. A canary step of a few minutes is too short for that.
