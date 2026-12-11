# Rollout verification

This is the lab guide for the Rollout verification activity of the [Deploy lane](../README.md). It is part of the optional Azure walkthrough, and the lane README has the walkthrough's numbered steps. Without Azure, follow the lane's [guided checkpoint](../README.md#guided-checkpoint).

With Azure, read [what this activity owns](#what-this-activity-owns) for the evidence format, then work through the [lab](#lab) when the walkthrough's step 4 sends you here. Each step that runs a script shows the bash command first and the PowerShell 7 command after it.

## What this activity owns

Rollout verification collects and evaluates health evidence for a deployed revision while Deploy owns the rollout. It produces the evidence. [Release control](../release-control/README.md) decides what to do with it.

Evidence counts only when it is tied to the revision it came from. In the canary, two revisions of `ordering-api` share the traffic, and a request to the app's address can land on either. The evidence for one revision therefore comes from three places that name it:

- The synthetic checkout probe, `workshop/azure/checkout-probe.sh --revision <name>` (or `checkout-probe.ps1`), asks the revision through its own address. Container Apps gives each revision of an app with external ingress an address of its own, and the traffic split does not apply to it. The probe sends the same `POST /api/orders/draft` as the local Deployment lab and passes on a 200 with a priced order.
- The `Requests` metric in Azure Monitor has the dimensions `revisionName` and `statusCodeCategory`. The query filters on the revision's name, and only time series labelled with that name are counted.
- The evidence file names the revision. The release policy rejects evidence that names another one.

The evidence for one revision at one traffic step is one JSON object:

```json
{
  "app": "ordering-api",
  "revision": "ordering-api--note",
  "trafficWeight": 10,
  "collectedAt": "2026-12-11T10:06:00Z",
  "probe": { "runs": 10, "passed": 10 },
  "requests": { "from": "2026-12-11T09:56:00Z", "to": "2026-12-11T10:06:00Z", "total": 48, "2xx": 48, "4xx": 0, "5xx": 0 }
}
```

| Field | What it holds |
| --- | --- |
| `revision` | The revision the evidence was collected for. |
| `trafficWeight` | The revision's share of the traffic, in percent, when the evidence was collected. |
| `probe` | How many times the checkout probe ran against the revision, and how many runs passed. |
| `requests` | The revision's requests in Azure Monitor between `from` and `to`, in total and per status code category. `null` when Azure Monitor returned nothing for the revision, which happens in the first minutes after it gets traffic. |

The evidence files go in `workshop/tracker/runs/`, named `<ticket>-<revision>-<weight>.json`.

## State labels

Rollout verification runs during a rollout of a work ticket on `ready-for-deploy`, after each traffic change. It sets no label. Release control acts on its evidence and changes the ticket.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| `workshop/azure/checkout-probe.sh`, `workshop/azure/checkout-probe.ps1` | The synthetic checkout probe. `--revision <name>` asks one revision, `--timeout 0` asks once. |
| `samples/collect-evidence.sh`, `samples/collect-evidence.ps1` | A working evidence collector, in bash and in PowerShell: it runs the probe, waits for Azure Monitor, queries the revision's requests and writes the evidence file. Compare yours with it. |
| `samples/rollout-evidence.agent.md` | A Copilot custom agent that collects the same evidence through the Azure MCP server's monitor tools. |
| `tests/collect-evidence-test.sh` | Tests of both versions of the sample collector, with stand-ins for `az` and `curl`. They hand its evidence to the release policy. |
| `tests/recorded/metrics-*.json` | Recorded answers of `az monitor metrics list` for a healthy revision, a failing revision and a revision with no data yet. |

## Maturity steps

Rollout verification describes its curve in its own words.

### Baseline: a developer runs the probe and inspects the health data

The developer runs the checkout probe against the revision and reads its `Requests` metric in Azure Monitor, in the portal or with `az monitor metrics list`, and judges the revision healthy or not. The agent can help write the commands and does not run them.

Progression criteria: the agent can gather and summarize evidence once it reliably attributes it to the correct revision. The developer checks, over a series of rollouts, that every number in the agent's evidence comes from the revision it names and from no other.

### The agent gathers and summarizes evidence

The agent collects the evidence on request, through Azure MCP or the Azure CLI, and writes the evidence file. The developer reads the file before release control uses it.

Progression criteria: the result can drive the release decision once it correctly distinguishes healthy, failing and inconclusive runs. Over rehearsed rollouts with a healthy revision, a failing revision and a revision with no data yet, the evidence leads the release policy to widen, roll back and hold, and the developer agrees each time.

### The evidence drives the release decision

The evidence goes to the release policy with no person reading it first. The developer reads it when the policy holds, when it rolls back, and when the work escalates.

Progression criteria: this is the last step. It is withdrawn when evidence turns out to be attributed to the wrong revision, or when a failing revision was widened.

## Lab

These steps are step 4 of the lane's walkthrough, for this activity's part. They need the revision `ordering-api--note` deployed with some traffic. If it has none yet, give it 10%:

```bash
bash workshop/deploy/deployment/samples/deploy-revision.sh traffic --revision ordering-api--note --weight 10
```

```powershell
pwsh workshop/deploy/deployment/samples/deploy-revision.ps1 traffic --revision ordering-api--note --weight 10
```

1. Probe the revision through its own address, then through the app's address:

   ```bash
   bash workshop/azure/checkout-probe.sh --revision ordering-api--note
   bash workshop/azure/checkout-probe.sh
   ```

   ```powershell
   pwsh workshop/azure/checkout-probe.ps1 --revision ordering-api--note
   pwsh workshop/azure/checkout-probe.ps1
   ```

   Both print `PASS:`. The first line shows an address that starts with `ordering-api--note.`, the second the app's address. Only the first is evidence about `ordering-api--note`.

2. Read the revision's requests in Azure Monitor:

   ```bash
   app_id=$(az containerapp show --name ordering-api --resource-group rg-software-factory-workshop --query id --output tsv)
   az monitor metrics list --resource "$app_id" --metric Requests --aggregation Total --interval PT1M --offset 1h \
     --filter "revisionName eq 'ordering-api--note' and statusCodeCategory eq '*'" --output table
   ```

   ```powershell
   $appId = az containerapp show --name ordering-api --resource-group rg-software-factory-workshop --query id --output tsv
   az monitor metrics list --resource $appId --metric Requests --aggregation Total --interval PT1M --offset 1h `
     --filter "revisionName eq 'ordering-api--note' and statusCodeCategory eq '*'" --output table
   ```

   The table has rows for `ordering-api--note` with status code category `2xx`. Requests show a minute or more after they were served.

3. With Copilot, build a command that collects the evidence for one revision and writes it in the format above. Tell Copilot that it must:

   - run the probe a set number of times with `--revision` and `--timeout 0`, and count the runs that pass;
   - wait before it asks Azure Monitor, and ask for this revision's requests only;
   - count only time series whose `revisionName` is the revision, because the answer can hold others;
   - write `"requests": null` when Azure Monitor has nothing, never a guessed number;
   - write it in Bash with `jq` to read and write JSON, or in PowerShell 7 with `ConvertFrom-Json` and `ConvertTo-Json`.

   Put it in `workshop/deploy/rollout-verification/` under a name of your choice.

4. Run your command for `ordering-api--note` and write the evidence to `workshop/tracker/runs/`. Then run the sample and compare the two files:

   ```bash
   bash workshop/deploy/rollout-verification/samples/collect-evidence.sh --revision ordering-api--note --output workshop/tracker/runs/sample-evidence.json
   ```

   ```powershell
   pwsh workshop/deploy/rollout-verification/samples/collect-evidence.ps1 --revision ordering-api--note --output workshop/tracker/runs/sample-evidence.json
   ```

   The last line starts with `EVIDENCE: ordering-api--note:` and gives the probe count and the 5xx count. The counts in the two files can differ by the requests that came in between the runs, and the revision must be the same.

5. Offer the evidence to the release policy for the revision it came from, then for another one:

   ```bash
   bash workshop/deploy/release-control/samples/release-policy.sh --revision ordering-api--note workshop/tracker/runs/sample-evidence.json
   bash workshop/deploy/release-control/samples/release-policy.sh --revision ordering-api--estimate workshop/tracker/runs/sample-evidence.json
   ```

   ```powershell
   pwsh workshop/deploy/release-control/samples/release-policy.ps1 --revision ordering-api--note workshop/tracker/runs/sample-evidence.json
   pwsh workshop/deploy/release-control/samples/release-policy.ps1 --revision ordering-api--estimate workshop/tracker/runs/sample-evidence.json
   ```

   The first says `WIDEN`. The second says `HOLD: ordering-api--estimate: evidence rejected: it was collected for ordering-api--note`.

## Extra work

- Copy `samples/rollout-evidence.agent.md` to `.github/agents/`, ask the agent for the evidence of `ordering-api--note` and compare its file with the sample's. That is the second maturity step. Check every number against the Azure Monitor table from step 2.
- Run the tests of the sample with `bash workshop/deploy/rollout-verification/tests/collect-evidence-test.sh` (add `WORKSHOP_SHELL=pwsh` in front to test the PowerShell version), and write the same tests for your command with the recorded answers in `tests/recorded/`.
- Add the revision's replica restarts (the `RestartCount` metric) to the evidence, and decide with the release control lab whether a restart should hold the rollout.

## Optional

- Add the revision's exceptions from the Log Analytics workspace to the evidence. The container logs carry the revision name in `RevisionName_s` of the `ContainerAppConsoleLogs_CL` table. The Operate lane uses the same link between a failure and the revision that served it.
- Run the probe from outside Azure as an availability test in Application Insights, so the evidence also covers the path a buyer's request takes.
