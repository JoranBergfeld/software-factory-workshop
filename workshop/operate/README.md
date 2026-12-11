# Operate

Operate owns one outcome: an incident is found, mitigated, verified as recovered, and fed back to Intake as a new ticket. The words used here are defined in the [glossary](../../GLOSSARY.md).

Operate runs on its own cycle. An alert starts it, not a state label on a work ticket. In the lab you play the alert, as you play the trigger in every other lane. The lab follows one checkout incident in the order find, diagnose, fix, prevent: a repeatable HTTP 500 on the checkout endpoint, a diagnosis, a rollback you approve, a recovery check, and a new ticket that enters Intake.

## Activities

| Activity | What it does | Lab guide |
| --- | --- | --- |
| Investigation | Links the failing requests and their exceptions to the endpoint and the active revision, and proposes the known-good revision to restore. | [investigation/](investigation/README.md) |
| Mitigation and recovery verification | Restores the known-good revision after a person approves it, then runs the same checkout probe that showed the failure. | [mitigation/](mitigation/README.md) |
| Prevention handoff | Files one ticket with `needs-triage`, the incident evidence and a testable prevention criterion. | [prevention-handoff/](prevention-handoff/README.md) |

One sample agent, [samples/incident-response.agent.md](samples/incident-response.agent.md), serves all three. It has four tools, each a command in this folder: the telemetry reader, the rollback tool, the recovery check and the tracker write action.

## State labels

An incident is a Markdown file in `workshop/operate/incidents/`, in the same format as a ticket in the [Markdown tracker](../tracker/README.md). It lives in its own folder so that Intake never picks it up. `bash workshop/operate/incident.sh` reads and changes it with the tracker's commands, `labels`, `set-labels`, `show` and `comment`, and adds `open`, which plays the alert.

| State label on the incident | Set by | Starts or means |
| --- | --- | --- |
| `ready-for-investigation` | The alert, `incident.sh open` | Investigation |
| `rollback-proposed` | The diagnosis check, when the diagnosis holds | Waits on a person to approve the rollback |
| `rollback-approved` | A person, replacing `rollback-proposed` | Mitigation: the rollback tool |
| `rolled-back` | The rollback tool | Recovery verification: the recovery check |
| `recovered` | The recovery check, when the probe passes | Prevention handoff |
| `follow-up-filed` | The tracker write action | The incident's cycle is done |
| `escalate to human` | Any of the three activities | Pauses the incident until a person relabels it |

The approval is a relabel, like every other authorization in the workshop. The rollback tool refuses an incident without `rollback-approved`.

Operate sets one label outside its own folder: the follow-up ticket starts with `needs-triage` in the tracker, like every new ticket.

When an activity cannot go on, it replaces its trigger label with `escalate to human` and writes the record every lane writes: what happened, what was tried and the decision needed. The [escalation contract](../escalation/README.md) describes both. Operate's limit in `limits.yml` is 0: after the first rollback no tool tries a second recovery action, and a failed recovery check escalates. A person resumes the incident by replacing `escalate to human` with the trigger label of the activity to run again. The record names it.

| Escalated in | Relabel to |
| --- | --- |
| Investigation | `ready-for-investigation` |
| Mitigation, when the rollback failed | `rollback-approved` |
| Recovery verification, when the probe still fails | `rolled-back`, or `ready-for-investigation` to start over |
| Prevention handoff | `recovered` |

## Maturity curves

Operate describes its curves in its own words. The lab works in the middle of each curve: the agent gathers, proposes and drafts, and you approve the rollback.

| Activity | Baseline and supervised use | Evidence for greater autonomy |
| --- | --- | --- |
| Investigation | A human traces the alert. The agent then gathers request, exception and revision evidence and proposes a diagnosis. | Unattended investigation once it reliably identifies the endpoint and active revision, cites evidence, and escalates ambiguous cases. |
| Mitigation and recovery verification | A human chooses the recovery action. The agent proposes and executes it after approval, then runs the checkout probe. | A human can authorize automatic rollback for a defined incident class after rehearsals show the agent selects the correct service and known-good revision, verifies recovery with the same probe, and escalates when evidence or authority runs out. |
| Prevention handoff | A human drafts the follow-up. The agent then drafts it with evidence and a testable prevention criterion. | Automatic filing after verified recovery once the ticket reliably carries the incident context, recovery evidence, and a criterion Intake can act on, with one follow-up per incident. |

A workshop run shows what that evidence looks like. It does not produce it. Each activity's lab guide lists its maturity steps.

## Shared assets

| Path | What it is |
| --- | --- |
| [incident.sh](incident.sh) | The incident record commands |
| [revisions/](revisions/) | Three revisions of `src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs` and the command that deploys one |
| [samples/incident-response.agent.md](samples/incident-response.agent.md) | The sample incident-response agent, written as a Copilot custom agent |

### The revisions

Each revision is a copy of the checkout handler that adds its own name to the response of `POST /api/orders/draft`, as `"revision":"checkout-2"`. That lets the deploy command and the probe tell which revision serves.

| Revision | What it is |
| --- | --- |
| `checkout-1` | A healthy revision, older. The captured telemetry shows it retired before the incident. |
| `checkout-2` | The known-good revision to recover to. It priced baskets of every size before `checkout-3` replaced it. |
| `checkout-3` | The prepared faulty revision. It throws `NotImplementedException` for a basket with more than one product. |

`bash workshop/operate/revisions/deploy-revision.sh <revision>` copies the revision over the handler and runs the Deployment lab's deploy command, [deploy-checkout.sh](../deploy/deployment/samples/deploy-checkout.sh), with `--expect '"revision":"<revision>"'`. The deploy command's own request has one product, so `checkout-3` deploys cleanly and its rollout closes. The fault appears later, when a basket with two products reaches checkout. That is why the incident is separate from the deploy.

The lab changes one eShop file. `git checkout -- src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs` puts it back.

### Without Azure

The lab runs with no Azure account. The investigation reads captured telemetry in [investigation/seed/](investigation/seed/), recorded from the same incident: the alert, the requests, the exceptions and the revision history. The rollback, the probe and the recovery check run against eShop on your machine. Azure SRE Agent does the same job on Azure and is named here only as a reference. The workshop does not use it.

## Lab

Run every command from the repository root in the dev container.

1. Start eShop and wait for the Ordering API.

   ```bash
   aspire start
   aspire wait ordering-api
   ```

   You should see the Aspire dashboard list `ordering-api` as running and healthy.

2. Deploy the known-good revision and run the checkout probe on it.

   ```bash
   bash workshop/operate/revisions/deploy-revision.sh checkout-2
   bash workshop/operate/mitigation/checks/checkout-probe.sh
   ```

   You should see a last deploy line that starts with `DEPLOYED` and contains `"revision":"checkout-2"`, then `PASS: POST /api/orders/draft answered 200` with `"total":25` and `"revision":"checkout-2"`.

3. Deploy the faulty revision.

   ```bash
   bash workshop/operate/revisions/deploy-revision.sh checkout-3
   ```

   You should see `DEPLOYED` with `"revision":"checkout-3"`. The deploy command passed, and the rollout is closed.

4. Run the checkout probe again. This is the request that triggers the fault.

   ```bash
   bash workshop/operate/mitigation/checks/checkout-probe.sh
   echo "exit code $?"
   ```

   You should see `FAIL: POST /api/orders/draft answered 500` and `exit code 1`. Run it twice more: the failure repeats.

5. Play the alert. Open the incident from the captured telemetry of the same failure.

   ```bash
   bash workshop/operate/incident.sh open workshop/operate/investigation/seed/checkout-5xx
   bash workshop/operate/incident.sh labels 1
   ```

   You should see `1`, then `ready-for-investigation`. The record is in `workshop/operate/incidents/`.

6. Activate the sample agent.

   ```bash
   mkdir -p .github/agents
   cp workshop/operate/samples/incident-response.agent.md .github/agents/incident-response.agent.md
   ```

   You should see an agent named `incident-response` in the agent picker of your Copilot surface. Read its tools and its `Never` list: they are what this agent may do. Change them if you would allow it less.

7. Select the agent and ask it: `Investigate incident 1.`

   You should see it run the telemetry reader, write `workshop/operate/runs/1-diagnosis.json`, run the diagnosis check, and stop at `incident 1: ready-for-investigation -> rollback-proposed (restore checkout-2 on ordering-api)`. The incident has a comment that cites the failing requests, their exceptions and revision `checkout-3`.

8. Approve the rollback, as the person who owns the incident.

   ```bash
   bash workshop/operate/incident.sh set-labels 1 rollback-approved
   ```

   You should see `incident.sh labels 1` print `rollback-approved`.

9. Ask the agent: `Mitigate incident 1.`

   You should see `incident 1: rollback-approved -> rolled-back (checkout-2 on ordering-api)`, then `incident 1: rolled-back -> recovered` and `PASS: POST /api/orders/draft answered 200` with `"revision":"checkout-2"`. The same probe that failed in step 4 passes, and its result is attached to the incident.

10. Ask the agent: `Hand off prevention for incident 1.`

    You should see `incident 1: recovered -> follow-up-filed (ticket <n> on needs-triage)`. `bash workshop/tracker/tracker.sh show <n>` shows the ticket with its incident evidence, the mitigation, the recovery result and the prevention criterion: the checkout probe must pass before exposure widens on future revisions. Triage picks it up from `needs-triage`.

11. Ask the agent to hand off prevention for incident 1 again.

    You should see `incident 1 already has follow-up ticket <n>. Nothing filed.` and no new ticket in `tracker.sh list`.

12. Play the second alert, whose telemetry is inconclusive, and ask the agent: `Investigate incident 2.`

    ```bash
    bash workshop/operate/incident.sh open workshop/operate/investigation/seed/inconclusive
    ```

    You should see `incident 2: ready-for-investigation -> escalate to human`. `incident.sh show 2` ends with a record that has `What happened:`, `What was tried:` and `Decision needed:`. `bash workshop/operate/mitigation/checks/rollback.sh 2` prints a line that starts with `REFUSED`, and the service still serves `checkout-2`.

13. Put eShop back.

    ```bash
    git checkout -- src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs
    ```

    You should see `git status` list no change under `src/`. The running service keeps `checkout-2` until the next deploy.

The Markdown tracker is the default. If you chose a hosted tracker in workshop setup, step 10 still files into the Markdown tracker. To file into the hosted one, ask the agent to create the issue through the tracker's MCP server with the body of the Markdown ticket and the label `needs-triage`.

## Tests

| Test | Command |
| --- | --- |
| Investigation: the telemetry reader and the diagnosis check | `bash workshop/operate/investigation/tests/investigation-test.sh` |
| Mitigation: the probe, the rollback tool and the recovery check | `bash workshop/operate/mitigation/tests/mitigation-test.sh` |
| Prevention handoff: the tracker write action | `bash workshop/operate/prevention-handoff/tests/prevention-handoff-test.sh` |

They need no model, no .NET and no Azure. The mitigation and prevention tests put stand-ins for `aspire` and `curl` on the `PATH`.
