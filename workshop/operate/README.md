# Operate

Operate owns one outcome: an incident is found, mitigated, verified as recovered, and fed back to Intake as a new ticket. The words used here are defined in the [glossary](../../GLOSSARY.md).

Operate runs on its own cycle. An alert starts it, not a state label on a work ticket. In the lab you play the alert, as you play the trigger in every other lane. The lab follows one checkout incident in the order find, diagnose, fix, prevent: a repeatable HTTP 500 on the checkout endpoint, a diagnosis, a rollback you approve, a recovery check, and a new ticket that enters Intake.

Work through the [lab](#lab) from step 1 to step 13. It takes the incident through all three activities in order. Each activity's lab guide, linked in the table below, says what the activity owns and which lab steps belong to it. The [Azure walkthrough](#azure-walkthrough) under Optional runs the same incident on Azure and needs a subscription.

Every script here has a bash version and a PowerShell 7 version beside it, `<name>.sh` and `<name>.ps1`. They take the same arguments, print the same lines and make the same changes, and each lab step shows both commands.

## Activities

| Activity | What it does | Lab guide |
| --- | --- | --- |
| Investigation | Links the failing requests and their exceptions to the endpoint and the active revision, and proposes the known-good revision to restore. | [investigation/](investigation/README.md) |
| Mitigation and recovery verification | Restores the known-good revision after a person approves it, then runs the same checkout probe that showed the failure. | [mitigation/](mitigation/README.md) |
| Prevention handoff | Files one ticket with `needs-triage`, the incident evidence and a testable prevention criterion. | [prevention-handoff/](prevention-handoff/README.md) |

One sample agent, [samples/incident-response.agent.md](samples/incident-response.agent.md), serves all three. It has four tools, each a command in this folder: the telemetry reader, the rollback tool, the recovery check and the tracker write action.

## State labels

An incident is a Markdown file in `workshop/operate/incidents/`, in the same format as a ticket in the [Markdown tracker](../tracker/README.md). It lives in its own folder so that Intake never picks it up. `bash workshop/operate/incident.sh`, or `pwsh workshop/operate/incident.ps1`, reads and changes it with the tracker's commands, `labels`, `set-labels`, `show` and `comment`, and adds `open`, which plays the alert.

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
| [incident.sh](incident.sh), [incident.ps1](incident.ps1) | The incident record commands |
| [revisions/](revisions/) | Three revisions of `src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs` and the command that deploys one |
| [samples/incident-response.agent.md](samples/incident-response.agent.md) | The sample incident-response agent, written as a Copilot custom agent |

### The revisions

Each revision is a copy of the checkout handler that adds its own name to the response of `POST /api/orders/draft`, as `"revision":"checkout-2"`. That lets the deploy command and the probe tell which revision serves.

| Revision | What it is |
| --- | --- |
| `checkout-1` | A healthy revision, older. The captured telemetry shows it retired before the incident. |
| `checkout-2` | The known-good revision to recover to. It priced baskets of every size before `checkout-3` replaced it. |
| `checkout-3` | The prepared faulty revision. It throws `NotImplementedException` for a basket with more than one product. |

`bash workshop/operate/revisions/deploy-revision.sh <revision>` (in PowerShell, `pwsh workshop/operate/revisions/deploy-revision.ps1 <revision>`) copies the revision over the handler and runs the Deployment lab's deploy command, [deploy-checkout.sh](../deploy/deployment/samples/deploy-checkout.sh) or its PowerShell version, with `--expect '"revision":"<revision>"'`. The deploy command's own request has one product, so `checkout-3` deploys cleanly and its rollout closes. The fault appears later, when a basket with two products reaches checkout. That is why the incident is separate from the deploy.

The lab changes one eShop file. `git checkout -- src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs` puts it back.

### Without Azure

The lab runs with no Azure account. The investigation reads captured telemetry in [investigation/seed/](investigation/seed/), recorded from the same incident: the alert, the requests, the exceptions and the revision history. The rollback, the probe and the recovery check run against eShop on your machine. Azure SRE Agent does the same job on Azure and is named here only as a reference. The workshop does not use it.

## Lab

Run every command from the repository root, in bash in the dev container or in PowerShell 7. Each step shows the bash command first, then the PowerShell command. A command that is the same in both shells, such as `aspire` or `git`, is shown once.

1. Start eShop and wait for the Ordering API.

   ```shell
   aspire start
   aspire wait ordering-api
   ```

   You should see the Aspire dashboard list `ordering-api` as running and healthy.

2. Deploy the known-good revision and run the checkout probe on it.

   ```bash
   bash workshop/operate/revisions/deploy-revision.sh checkout-2
   bash workshop/operate/mitigation/checks/checkout-probe.sh
   ```

   ```powershell
   pwsh workshop/operate/revisions/deploy-revision.ps1 checkout-2
   pwsh workshop/operate/mitigation/checks/checkout-probe.ps1
   ```

   You should see a last deploy line that starts with `DEPLOYED` and contains `"revision":"checkout-2"`, then `PASS: POST /api/orders/draft answered 200` with `"total":25` and `"revision":"checkout-2"`.

3. Deploy the faulty revision.

   ```bash
   bash workshop/operate/revisions/deploy-revision.sh checkout-3
   ```

   ```powershell
   pwsh workshop/operate/revisions/deploy-revision.ps1 checkout-3
   ```

   You should see `DEPLOYED` with `"revision":"checkout-3"`. The deploy command passed, and the rollout is closed.

4. Run the checkout probe again. This is the request that triggers the fault.

   ```bash
   bash workshop/operate/mitigation/checks/checkout-probe.sh
   echo "exit code $?"
   ```

   ```powershell
   pwsh workshop/operate/mitigation/checks/checkout-probe.ps1
   "exit code $LASTEXITCODE"
   ```

   You should see `FAIL: POST /api/orders/draft answered 500` and `exit code 1`. Run it twice more: the failure repeats.

5. Play the alert. Open the incident from the captured telemetry of the same failure.

   ```bash
   bash workshop/operate/incident.sh open workshop/operate/investigation/seed/checkout-5xx
   bash workshop/operate/incident.sh labels 1
   ```

   ```powershell
   pwsh workshop/operate/incident.ps1 open workshop/operate/investigation/seed/checkout-5xx
   pwsh workshop/operate/incident.ps1 labels 1
   ```

   You should see `1`, then `ready-for-investigation`. The record is in `workshop/operate/incidents/`.

6. Activate the sample agent.

   ```bash
   mkdir -p .github/agents
   cp workshop/operate/samples/incident-response.agent.md .github/agents/incident-response.agent.md
   ```

   ```powershell
   New-Item -ItemType Directory -Force .github/agents
   Copy-Item workshop/operate/samples/incident-response.agent.md .github/agents/incident-response.agent.md
   ```

   You should see an agent named `incident-response` in the agent picker of your Copilot surface. Read its tools and its `Never` list: they are what this agent may do. Change them if you would allow it less.

7. Select the agent and ask it: `Investigate incident 1.`

   You should see it run the telemetry reader, write `workshop/operate/runs/1-diagnosis.json`, run the diagnosis check, and stop at `incident 1: ready-for-investigation -> rollback-proposed (restore checkout-2 on ordering-api)`. The incident has a comment that cites the failing requests, their exceptions and revision `checkout-3`.

8. Approve the rollback, as the person who owns the incident.

   ```bash
   bash workshop/operate/incident.sh set-labels 1 rollback-approved
   ```

   ```powershell
   pwsh workshop/operate/incident.ps1 set-labels 1 rollback-approved
   ```

   You should see `incident.sh labels 1`, or `incident.ps1 labels 1`, print `rollback-approved`.

9. Ask the agent: `Mitigate incident 1.`

   You should see `incident 1: rollback-approved -> rolled-back (checkout-2 on ordering-api)`, then `incident 1: rolled-back -> recovered` and `PASS: POST /api/orders/draft answered 200` with `"revision":"checkout-2"`. The same probe that failed in step 4 passes, and its result is attached to the incident.

10. Ask the agent: `Hand off prevention for incident 1.`

    You should see `incident 1: recovered -> follow-up-filed (ticket <n> on needs-triage)`. `bash workshop/tracker/tracker.sh show <n>`, or `pwsh workshop/tracker/tracker.ps1 show <n>`, shows the ticket with its incident evidence, the mitigation, the recovery result and the prevention criterion: the checkout probe must pass before exposure widens on future revisions. Triage picks it up from `needs-triage`.

11. Ask the agent to hand off prevention for incident 1 again.

    You should see `incident 1 already has follow-up ticket <n>. Nothing filed.` and no new ticket in `tracker.sh list` or `tracker.ps1 list`.

12. Play the second alert, whose telemetry is inconclusive, and ask the agent: `Investigate incident 2.`

    ```bash
    bash workshop/operate/incident.sh open workshop/operate/investigation/seed/inconclusive
    ```

    ```powershell
    pwsh workshop/operate/incident.ps1 open workshop/operate/investigation/seed/inconclusive
    ```

    You should see `incident 2: ready-for-investigation -> escalate to human`. `incident.sh show 2` ends with a record that has `What happened:`, `What was tried:` and `Decision needed:`. The rollback tool refuses the incident: the commands below print a line that starts with `REFUSED`, and the service still serves `checkout-2`.

    ```bash
    bash workshop/operate/mitigation/checks/rollback.sh 2
    ```

    ```powershell
    pwsh workshop/operate/mitigation/checks/rollback.ps1 2
    ```

13. Put eShop back.

    ```shell
    git checkout -- src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs
    ```

    You should see `git status` list no change under `src/`. The running service keeps `checkout-2` until the next deploy.

The Markdown tracker is the default. If you chose a hosted tracker in workshop setup, step 10 still files into the Markdown tracker. To file into the hosted one, ask the agent to create the issue through the tracker's MCP server with the body of the Markdown ticket and the label `needs-triage`.

## Optional

### Azure walkthrough

With an Azure subscription you can run the same incident against live signals. A real alert starts it, the agent reads live telemetry, and after recovery a preventive monitor runs the prevention criterion's request every five minutes. The incident record, the labels, the diagnosis check, the recovery check and the tracker write action are the ones from the lab. Two tools have Azure variants next to the local ones:

| Tool | Local | Azure |
| --- | --- | --- |
| Telemetry reader | [investigation/checks/read-telemetry.sh](investigation/checks/read-telemetry.sh) and `.ps1` read captured telemetry | [investigation/checks/read-live-telemetry.sh](investigation/checks/read-live-telemetry.sh) and `.ps1` read the alert from Azure Monitor, the requests and exceptions from Application Insights and the revisions from Azure Container Apps, and write them into the incident's telemetry folder |
| Rollback tool | [mitigation/checks/rollback.sh](mitigation/checks/rollback.sh) and `.ps1` rebuild eShop with the known-good handler | [mitigation/checks/rollback-azure.sh](mitigation/checks/rollback-azure.sh) and `.ps1` send all traffic back to the known-good revision, which still exists in Azure |

The sample agent picks the Azure variants when the incident's `alert.json` has `"source": "azure"`. Azure SRE Agent stays a reference here too: the walkthrough does not create one.

The checkout probe is the lab's own, [mitigation/checks/checkout-probe.sh](mitigation/checks/checkout-probe.sh), pointed at Azure with `ORDERING_API_URL`. It sends a basket with two products, which `checkout-3` fails. The probe in `workshop/azure/` sends one product and passes on `checkout-3`, like the deploy command in the lab, so it does not show the fault.

Run every command from the repository root, in bash in the dev container or in PowerShell 7, signed in with `az login`.

1. Before the day, provision the environment, as [workshop/azure/README.md](../azure/README.md) describes. Add `--alert-email <your address>` to receive the alert by email.

   ```bash
   bash workshop/azure/provision.sh --alert-email you@example.com
   ```

   ```powershell
   pwsh workshop/azure/provision.ps1 --alert-email you@example.com
   ```

   You should see the steps `1/9` to `9/9` and a last line `PROVISIONED: ordering-api https://<address> in rg-software-factory-workshop. checkout-2 takes all traffic; checkout-3 is ready to deploy`.

2. Point the checkout probe at Azure and run it on the known-good revision.

   ```bash
   export ORDERING_API_URL=$(bash workshop/azure/checkout-probe.sh --print-url)
   bash workshop/operate/mitigation/checks/checkout-probe.sh
   ```

   ```powershell
   $env:ORDERING_API_URL = pwsh workshop/azure/checkout-probe.ps1 --print-url
   pwsh workshop/operate/mitigation/checks/checkout-probe.ps1
   ```

   You should see `PASS: POST /api/orders/draft answered 200` with `"total":25` and `"revision":"checkout-2"`.

3. Deploy the faulty revision.

   ```bash
   bash workshop/azure/checkout-revision.sh deploy checkout-3
   ```

   ```powershell
   pwsh workshop/azure/checkout-revision.ps1 deploy checkout-3
   ```

   You should see `creating ordering-api--checkout-3`, a `PASS` from the one-product probe on the new revision, and `DEPLOYED: ordering-api--checkout-3 takes 100% of traffic`. In the portal, `ordering-api` > Revisions and replicas shows `checkout-3` at 100 and `checkout-2` at 0.

4. Run the checkout probe three times. This is the request that triggers the fault.

   ```bash
   for attempt in 1 2 3; do bash workshop/operate/mitigation/checks/checkout-probe.sh; done
   ```

   ```powershell
   foreach ($attempt in 1..3) { pwsh workshop/operate/mitigation/checks/checkout-probe.ps1 }
   ```

   You should see three lines `FAIL: POST /api/orders/draft answered 500`. Three is the alert's threshold.

5. Watch the alert arrive. It takes a few minutes: Application Insights receives the requests within about two minutes, and the alert rule looks every minute.

   ```bash
   bash workshop/operate/investigation/checks/read-live-telemetry.sh workshop/operate/runs/azure-checkout-5xx alert
   ```

   ```powershell
   pwsh workshop/operate/investigation/checks/read-live-telemetry.ps1 workshop/operate/runs/azure-checkout-5xx alert
   ```

   You should see `name: Checkout 5xx`, `severity: Sev2`, `firedAt:` a time a few minutes after step 4, and `source: azure`. `NO ALERT` means it has not fired yet; run the command again a minute later. The alert also arrives in two other places: the portal's Monitor > Alerts lists `checkout-5xx` as fired, and with `--alert-email` you get an email from Azure Monitor that names the rule `checkout-5xx` and the resource `appi-eshop`.

6. Play the alert into an incident.

   ```bash
   bash workshop/operate/incident.sh open workshop/operate/runs/azure-checkout-5xx
   ```

   ```powershell
   pwsh workshop/operate/incident.ps1 open workshop/operate/runs/azure-checkout-5xx
   ```

   You should see the incident's number. `incident.sh labels <n>`, or `incident.ps1 labels <n>`, prints `ready-for-investigation`. The steps below call the number `<n>`.

7. Activate the sample agent as in step 6 of the lab, if it is not active yet, and ask it: `Investigate incident <n>.`

   You should see it run `read-live-telemetry.sh` with `alert`, `requests --failed`, `exceptions --operation <operation id>` and `revisions`. The failing requests are 500s on `POST /api/orders/draft`, each with a `System.NotImplementedException` under the same operation id, all on `checkout-3`, the revision with the traffic. It stops at `incident <n>: ready-for-investigation -> rollback-proposed (restore checkout-2 on ordering-api)`. The ids it cites are Application Insights ids: a 16-character request id and a GUID per exception.

8. Approve the rollback.

   ```bash
   bash workshop/operate/incident.sh set-labels <n> rollback-approved
   ```

   ```powershell
   pwsh workshop/operate/incident.ps1 set-labels <n> rollback-approved
   ```

   You should see `incident.sh labels <n>`, or `incident.ps1 labels <n>`, print `rollback-approved`.

9. Ask the agent: `Mitigate incident <n>.`

   You should see `incident <n>: rollback-approved -> rolled-back (checkout-2 on ordering-api)` from `rollback-azure.sh`, then `incident <n>: rolled-back -> recovered` and `PASS: POST /api/orders/draft answered 200` with `"revision":"checkout-2"` from the recovery check. The same probe that failed in step 4 passes. In the portal, `checkout-2` is back at 100.

10. Ask the agent: `Hand off prevention for incident <n>.`

    You should see `incident <n>: recovered -> follow-up-filed (ticket <m> on needs-triage)`, as in step 10 of the lab, and the ticket in the tracker you chose at setup. Its prevention criterion names `workshop/operate/mitigation/checks/checkout-probe.sh`.

11. Put the preventive monitor in place and look at it.

    ```bash
    bash workshop/azure/preventive-monitor.sh
    ```

    ```powershell
    pwsh workshop/azure/preventive-monitor.ps1
    ```

    You should see `MONITOR: checkout-probe sends the checkout probe to https://<address>/api/orders/draft every 5 minutes; checkout-probe-failed alerts ag-checkout`. After ten minutes, `preventive-monitor.sh --status`, or `preventive-monitor.ps1 --status`, prints one `passed` line per location and run, and the portal shows the test under `appi-eshop` > Availability.

    The monitor is an Application Insights standard availability test. It sends the prevention criterion's request, the probe's basket of two products, from five locations every five minutes. When a revision that fails the criterion takes traffic, the test fails within one round and `checkout-probe-failed` alerts the same action group as `checkout-5xx`. It finds the failure after exposure. Holding a rollout before exposure widens is the job of Deploy's release control, in the [Deploy lane](../deploy/README.md). To see the monitor fire, deploy `checkout-3` again as in step 3, wait about ten minutes, and put `checkout-2` back with `bash workshop/azure/checkout-revision.sh deploy checkout-2` or `pwsh workshop/azure/checkout-revision.ps1 deploy checkout-2`.

12. After the workshop, tear the environment down.

    ```bash
    bash workshop/azure/teardown.sh
    ```

    ```powershell
    pwsh workshop/azure/teardown.ps1
    ```

    You should see `TORN DOWN: rg-software-factory-workshop deleted`. It removes what steps 1 to 11 created in Azure, as [workshop/azure/README.md](../azure/README.md#tear-down) lists.

No real run of this walkthrough has been made. The commands have run only against the stand-ins in the tests below, so the ids, times and portal views above are what the commands and the documentation say, not output copied from Azure.

## Tests

| Test | Command |
| --- | --- |
| Investigation: the telemetry reader and the diagnosis check | `bash workshop/operate/investigation/tests/investigation-test.sh` |
| Investigation on Azure: the live telemetry reader | `bash workshop/operate/investigation/tests/live-telemetry-test.sh` |
| Mitigation: the probe, the rollback tool and the recovery check | `bash workshop/operate/mitigation/tests/mitigation-test.sh` |
| Mitigation on Azure: the Azure rollback tool and the recovery check after it | `bash workshop/operate/mitigation/tests/rollback-azure-test.sh` |
| Prevention handoff: the tracker write action | `bash workshop/operate/prevention-handoff/tests/prevention-handoff-test.sh` |
| The Azure walkthrough: the checkout revisions, one incident from the alert to the prevention ticket, and the preventive monitor | `bash workshop/azure/tests/operate-walkthrough-test.sh` |

They need no model, no .NET and no Azure. The mitigation and prevention tests put stand-ins for `aspire` and `curl` on the `PATH`, and the Azure tests a stand-in for `az`, [workshop/azure/tests/stubs/az](../azure/tests/stubs/az).

Each test runs the bash versions of the scripts. With `WORKSHOP_SHELL=pwsh` in front of the command it runs the PowerShell versions instead, and `bash workshop/run-tests.sh` runs every test with both. The stand-ins are bash scripts. pwsh on Windows does not run a file without an extension, so each stand-in has a `.ps1` beside it, a copy of [workshop/azure/tests/stubs/stand-in.ps1](../azure/tests/stubs/stand-in.ps1), that runs it with bash.
