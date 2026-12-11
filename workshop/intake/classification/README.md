# Classification

You write a classification agent, run it on the three tickets from the [triage lab](../triage/README.md) and watch the size and route labels appear. The agent learns the team's sizes from planning-poker examples. A deterministic check, the schema check, stands between the agent and the labels, as it does in triage.

To work through it, read the next three sections for what classification decides and what you are given, then follow the [Lab](#lab) step by step. Every step that runs a script shows the bash command and then the PowerShell 7 command. Use whichever shell you work in.

## What this activity owns

Classification decides two things about a triaged ticket:

- its size: small, medium or large
- its route: build, for small work that is not cross-cutting and has clear acceptance criteria, or spec, for every other ticket

The size is a prediction. People do not confirm each one. A person who later finds the size wrong replaces the size label, and that size override goes into the predicted-versus-actual log next to the agent's prediction.

Classification only labels and routes. A large or cross-cutting ticket goes to `ready-for-spec` like any other ticket that is not small. Intake never opens a Wayfinder map. Small work whose acceptance criteria are unclear also goes to `ready-for-spec`, where Specification writes the criteria into the ticket.

## State labels

Classification starts on `ready-for-classification`, which triage sets on a clear ticket. It does not run on any other ticket. A ticket on `needs-info` waits on its reporter and is not classified.

| Outcome | Labels the ticket ends with | Comments added |
| --- | --- | --- |
| Small, not cross-cutting, with clear acceptance criteria | `ready-for-build` and `size:small`, with the labels triage set | the agent's prediction, provenance |
| Any other size, cross-cutting, or unclear acceptance criteria | `ready-for-spec` and `size:<size>`, with the labels triage set | the agent's prediction, provenance |
| Malformed agent output | `escalate to human`, which replaces `ready-for-classification`, with the labels triage set | the escalation record, provenance |

`size:small`, `size:medium` and `size:large` record the size. They do not start an activity.

`escalate to human` pauses the ticket until a person deals with it. No state label advances and no size label is set. To run classification again, the person replaces `escalate to human` with `ready-for-classification`. Relabelling is the authorization. The [escalation contract](../../escalation/README.md) is the same in every lane.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [checks/classification-output.schema.json](checks/classification-output.schema.json) | The schema of the classification agent's output |
| [checks/classification-gate.sh](checks/classification-gate.sh) | The schema check. It validates an output and the routing rule, and then changes the labels. |
| [checks/size-override.sh](checks/size-override.sh) | Replaces a ticket's size label and appends the size override to the log |
| [predicted-vs-actual.tsv](predicted-vs-actual.tsv) | The predicted-versus-actual log. It starts empty. |
| [seed/planning-poker.md](seed/planning-poker.md) | Twelve eShop tickets and the sizes a team agreed in planning poker |
| [samples/classification.agent.md](samples/classification.agent.md) | A sample classification agent, written as a Copilot custom agent |
| [samples/classification-foundry.agent.md](samples/classification-foundry.agent.md), [samples/foundry-classify.sh](samples/foundry-classify.sh) and [samples/foundry-classify.tool.json](samples/foundry-classify.tool.json) | For the optional part: the agent that calls a Foundry decision model through a tool, the tool, and its definition |
| [tests/](tests/) | Recorded agent outputs and Foundry responses, the test that runs the schema check and the size override on them, and the test of the Foundry tool |

Each script in `checks/` and `samples/` has a PowerShell 7 version beside it, with the same name ending in `.ps1`. It takes the same arguments and does the same thing.

The seeded tickets are the triage lab's, in [../triage/seed/](../triage/seed/).

### The output and the schema check

The agent writes one JSON object to `workshop/tracker/runs/<number>-classification.json`:

```json
{
  "size": "small",
  "route": "build",
  "examples": ["PP-03"],
  "rationale": "One endpoint in the Catalog API gets an input check and a test, like PP-03, which the team sized small."
}
```

`size` and `route` are the decision, and `rationale` is required. `examples` is optional and lists the planning-poker examples the prediction leans on. `acceptanceCriteria` is optional: `unclear` says the ticket does not yet say how to check the work is done, and leaving it out, or `clear`, says it does. Any other field fails the schema check.

The schema check also applies the routing rule. `route` must be `build` when `size` is `small`, the ticket has no `cross-cutting` label and `acceptanceCriteria` is not `unclear`, and `spec` otherwise. Triage has already held a ticket it could not understand on `needs-info`, so the clarity that matters here is that of the acceptance criteria, which the classification agent judges. An output that breaks the rule escalates like any other malformed output, so a cross-cutting ticket reaches `ready-for-spec` whatever its size.

The schema check is run as `bash workshop/intake/classification/checks/classification-gate.sh <number> <output file>`, or `pwsh workshop/intake/classification/checks/classification-gate.ps1 <number> <output file>` in PowerShell. It exits 0 when it moved the ticket, 1 when it escalated it, and 2 when the command was wrong or the ticket is not eligible for classification: it does not carry `ready-for-classification`, or it carries `escalate to human`. On exit 2 it changes nothing. `--agent <name>` names the agent. The default is `classification`.

### The prediction and the provenance comment

When the output passes, the schema check posts the agent's prediction as a comment in the agent's name: the size, the route, the line `Acceptance criteria: unclear` when the output says so, the examples and the rationale. It then adds a provenance comment, written by `classification-gate`, as triage does. The fields are triage's, with one more: `size`, the predicted size, or `none` when the output failed.

Neither comment changes afterwards. A size override adds its own comment and leaves these two as they were, so the ticket keeps what the agent predicted.

### The size override and the log

A person overrides a size with:

```bash
bash workshop/intake/classification/checks/size-override.sh <number> <small|medium|large> --by <name>
```

```powershell
pwsh workshop/intake/classification/checks/size-override.ps1 <number> <small|medium|large> --by <name>
```

It replaces the `size:<size>` label, adds a comment in the person's name, and appends one line to `predicted-vs-actual.tsv`. The predicted size comes from the last provenance comment of an output that passed. The command does not change the state label: if the new size changes the route, the person replaces the route label too. It changes nothing and exits 2 when the ticket has no prediction or already has that size.

Each line of the log has seven fields, separated by tabs:

| Field | What it records |
| --- | --- |
| at | The time in UTC |
| ticket | The ticket number |
| type | The type from `type:<type>`, or `none` |
| predicted | The size the classification agent predicted |
| actual | The size the person set |
| source | `size-override`. Specification appends its resizes to the same file with the source `spec-resize`: see [resizing](../../specification/spec-writing/README.md#resizing). |
| by | The person |

## Maturity steps

The progression criteria for classification are the size override rate and predicted versus actual, per category of type and size (small bugs, medium features and so on). How these are measured is outside the first iteration of the workshop.

### 1. Baseline

The team sizes each ticket in planning poker, as it does today, and a person writes the output file by hand. The schema check then moves the labels exactly as it would for an agent. No agent runs.

Progression criteria: the team has written down past planning-poker sizes as examples an agent can read, as in `seed/planning-poker.md`, and it knows how often its own sizes turned out wrong.

### 2. Decoration

The agent predicts the size and the route. A person reads the output, corrects the size when it is wrong, and runs the schema check. Each correction is noted.

Progression criteria: for a category, the person rarely corrects the agent's size.

### 3. Augmentation

The agent's output goes to the schema check without a person reading it first. People do not confirm sizes. When a size proves wrong, a person overrides it, and the override goes into the log next to the prediction. People still deal with `escalate to human`.

Progression criteria: for a category, the size override rate stays below a limit the team sets, and the predicted sizes match the actual ones over a period the team sets.

### 4. Graduation

A human grants classification autonomy for a category of tickets. For that category, `ready-for-classification` starts the agent and the schema check with no person involved, through a trigger such as a workflow that runs when the label is set. People see the size overrides they make and `escalate to human`. The grant is withdrawn when the size override rate for the category rises past its limit.

Progression criteria: graduation is the last step. The grant is reviewed against the same two measures.

## Lab

Run every command from the repository root in the dev container. Each step shows the bash command first and then the PowerShell 7 command. The lab works at the augmentation step: you run the schema check on what the agent wrote without correcting it, and you override a size afterwards.

1. Start from the three triaged tickets. The commands delete the tickets in the tracker, import the triage lab's seeded tickets again and triage them with the triage lab's recorded outputs, so every participant starts from the same labels.

   ```bash
   rm -f workshop/tracker/tickets/*.md workshop/tracker/runs/*.json
   for seed in workshop/intake/triage/seed/*.md; do bash workshop/tracker/tracker.sh import "$seed"; done
   recorded=workshop/intake/triage/tests/recorded
   bash workshop/intake/triage/checks/triage-gate.sh 1 $recorded/clear-bug.json
   bash workshop/intake/triage/checks/triage-gate.sh 2 $recorded/vague-feature.json
   bash workshop/intake/triage/checks/triage-gate.sh 3 $recorded/cross-cutting-change.json
   bash workshop/tracker/tracker.sh list
   ```

   ```powershell
   Remove-Item workshop/tracker/tickets/*.md, workshop/tracker/runs/*.json -ErrorAction SilentlyContinue
   foreach ($seed in Get-ChildItem workshop/intake/triage/seed/*.md) { pwsh workshop/tracker/tracker.ps1 import $seed.FullName }
   $recorded = "workshop/intake/triage/tests/recorded"
   pwsh workshop/intake/triage/checks/triage-gate.ps1 1 "$recorded/clear-bug.json"
   pwsh workshop/intake/triage/checks/triage-gate.ps1 2 "$recorded/vague-feature.json"
   pwsh workshop/intake/triage/checks/triage-gate.ps1 3 "$recorded/cross-cutting-change.json"
   pwsh workshop/tracker/tracker.ps1 list
   ```

   You should see ticket 1 on `ready-for-classification, type:bug`, ticket 2 on `needs-info`, and ticket 3 on `ready-for-classification, type:chore, cross-cutting`.

2. Read [seed/planning-poker.md](seed/planning-poker.md). Size tickets 1 and 3 yourself against the examples, pick their routes, and write them down.

   You should see nothing change. Your notes are what you compare the agent against.

3. Activate the sample agent by copying it to where Copilot discovers agents.

   ```bash
   mkdir -p .github/agents
   cp workshop/intake/classification/samples/classification.agent.md .github/agents/classification.agent.md
   ```

   ```powershell
   New-Item -ItemType Directory -Force .github/agents
   Copy-Item workshop/intake/classification/samples/classification.agent.md .github/agents/classification.agent.md
   ```

   You should see an agent named `classification` in the agent picker of your Copilot surface: `/agent` in Copilot CLI, or the agents list of the chat view in VS Code. Restart Copilot CLI if it was running when you copied the file.

4. Make the agent yours. Open `.github/agents/classification.agent.md` and add what your team weighs when it sizes, such as the services it finds slow to change. Keep the output format and the routing rule: the schema check reads both.

   You should see nothing change yet.

5. Select the `classification` agent and ask it: `Classify ticket 1.` Then run the schema check on its output.

   ```bash
   bash workshop/intake/classification/checks/classification-gate.sh 1 workshop/tracker/runs/1-classification.json
   ```

   ```powershell
   pwsh workshop/intake/classification/checks/classification-gate.ps1 1 workshop/tracker/runs/1-classification.json
   ```

   You should see `workshop/tracker/runs/1-classification.json` with `"size": "small"` and `"route": "build"`, and then the line `ticket 1: ready-for-classification -> ready-for-build (size:small)`. The agent's judgement can differ from this. Whatever it decides, the schema check applies an output that passes the schema and the routing rule.

6. Ask the agent to classify ticket 2, the vague feature.

   You should see the agent decline, because ticket 2 is on `needs-info`. If you run the schema check on ticket 2 with any output, such as `workshop/intake/classification/tests/recorded/clear-bug.json`, it prints `classification-gate: ticket 2 is not eligible for classification: it does not carry ready-for-classification. Nothing changed.` and exits 2. Ticket 2 stays on `needs-info`.

7. Ask the agent to classify ticket 3, the cross-cutting change, and run the schema check on `workshop/tracker/runs/3-classification.json`.

   You should see `ticket 3: ready-for-classification -> ready-for-spec (size:large)`. The agent may predict `medium`. The route is `ready-for-spec` either way, because the ticket is cross-cutting.

8. Watch the labels and the comments.

   ```bash
   bash workshop/tracker/tracker.sh list
   bash workshop/tracker/tracker.sh show 1
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 list
   pwsh workshop/tracker/tracker.ps1 show 1
   ```

   You should see ticket 1 on `ready-for-build, type:bug, size:small`, ticket 2 on `needs-info`, and ticket 3 on `ready-for-spec, type:chore, cross-cutting` and a size label. Ticket 1 ends with a comment from `classification` that starts `Size prediction: small`, then a provenance block with `schema-check: passed`, `decision: ready-for-build` and `size: small`.

9. Override a size as the developer who picked up ticket 1 and found the fix also needs a change to the web app's paging.

   ```bash
   bash workshop/intake/classification/checks/size-override.sh 1 medium --by "$USER"
   cat workshop/intake/classification/predicted-vs-actual.tsv
   ```

   ```powershell
   pwsh workshop/intake/classification/checks/size-override.ps1 1 medium --by ([Environment]::UserName)
   Get-Content workshop/intake/classification/predicted-vs-actual.tsv
   ```

   You should see `ticket 1: size:small -> size:medium (size override, predicted small)` and one line in the log with `bug`, `small`, `medium` and `size-override`. `tracker.sh show 1` still has the agent's comment with `Size prediction: small`, followed by a new comment `Size override: small -> medium.` Ticket 1 stays on `ready-for-build`: the override records the size and leaves the route to you.

10. Feed the schema check a malformed output. Create a fourth ticket, triage it by hand as a cross-cutting chore, and run the schema check with a recorded output that routes it to build.

    ```bash
    bash workshop/tracker/tracker.sh create chore "Add request logging to every service"
    bash workshop/tracker/tracker.sh set-labels 4 ready-for-classification type:chore cross-cutting
    bash workshop/intake/classification/checks/classification-gate.sh 4 workshop/intake/classification/tests/recorded/malformed-cross-cutting-to-build.json
    echo "exit code $?"
    ```

    ```powershell
    pwsh workshop/tracker/tracker.ps1 create chore "Add request logging to every service"
    pwsh workshop/tracker/tracker.ps1 set-labels 4 ready-for-classification type:chore cross-cutting
    pwsh workshop/intake/classification/checks/classification-gate.ps1 4 workshop/intake/classification/tests/recorded/malformed-cross-cutting-to-build.json
    "exit code $LASTEXITCODE"
    ```

    You should see `ticket 4: ready-for-classification -> escalate to human (schema check failed)`, the line `route must be spec for a cross-cutting ticket`, and `exit code 1`. `tracker.sh labels 4` prints `escalate to human`, `type:chore` and `cross-cutting`, and no size label. The ticket has a comment with `What happened:`, `What was tried:` and `Decision needed:`.

11. Resume the escalated ticket by replacing `escalate to human` with `ready-for-classification`, and classify it again.

    ```bash
    bash workshop/tracker/tracker.sh set-labels 4 ready-for-classification type:chore cross-cutting
    ```

    ```powershell
    pwsh workshop/tracker/tracker.ps1 set-labels 4 ready-for-classification type:chore cross-cutting
    ```

    `bash workshop/escalation/eligible.sh 4 classification` (in PowerShell, `pwsh workshop/escalation/eligible.ps1 4 classification`) now prints `ticket 4 is eligible for classification: it carries ready-for-classification.` Then ask the agent to classify ticket 4 and run the schema check. You should see the ticket move to `ready-for-spec` with a size label.

## Extra work

- Add a planning-poker example that is close to ticket 1 but was sized medium, and classify ticket 1 again on a fresh copy of the tickets. See whether the agent's prediction or its cited examples change.
- Write a fourth seeded ticket that sits between small and medium, record the output you expect, and add a case for it to `tests/classification-test.sh`. Run `bash workshop/run-tests.sh` and see it pass.
- Duplicate detection is part of the triage lab's [extra work](../triage/README.md#duplicate-detection): triage holds a likely duplicate on `needs-info` before it reaches classification.
- Move further into augmentation: give the agent the `execute` tool and tell it to run the schema check itself on its output.

## Optional

- Classify the same ticket in two Copilot surfaces and compare the two output files.

### A Foundry decision model behind a tool call

This part swaps the inside of the classifier. The Copilot agent stops predicting the size itself. It calls a tool, and the tool asks a decision model deployed in Microsoft Foundry. The label contract does not change: the tool writes the same output format, the same schema check reads it, and the ticket ends on the same labels.

Not run. Nobody with Foundry access has run this path against a live deployment yet. The request follows Microsoft's [v1 chat completions reference](https://learn.microsoft.com/azure/foundry/openai/reference-preview-latest#create-chat-completion) and its [structured outputs](https://learn.microsoft.com/rest/api/microsoft-foundry/azureopenai/chat#create-chat-completion) setting, and the tests run the tool on recorded responses only. Whoever runs it first should replace this paragraph with the date, the model and what they saw.

#### Prerequisites

- An Azure subscription where you can create a Microsoft Foundry resource, or use one that exists. The workshop's [Azure provisioning](../../azure/README.md) does not create one.
- A chat model deployment in that resource that supports structured outputs with a JSON schema, such as `gpt-4.1-mini`. Note the deployment name: requests name the deployment, not the model.
- The resource's endpoint and one of its keys. The endpoint looks like `https://<resource>.services.ai.azure.com`, or `https://<resource>.openai.azure.com` for an Azure OpenAI resource.
- Three environment variables in the dev container: `FOUNDRY_ENDPOINT`, `FOUNDRY_API_KEY` and `FOUNDRY_DEPLOYMENT`. The key lives only in the variable. Do not write it into a file in the repository.
- For the bash tool, `curl` and `jq`, which the dev container has. The PowerShell tool, `foundry-classify.ps1`, needs PowerShell 7 alone.

The deployment bills per token. One classification sends the ticket and the twelve planning-poker examples, fewer than 2,000 tokens in all. Delete the deployment when you are done.

The tool authenticates with the key. A Microsoft Entra ID token (`Authorization: Bearer`) also works with the endpoint, but the sample does not send one.

#### The wiring

| Part | Agent path | Foundry path |
| --- | --- | --- |
| Agent | [samples/classification.agent.md](samples/classification.agent.md), with the `read`, `search` and `edit` tools | [samples/classification-foundry.agent.md](samples/classification-foundry.agent.md), with the `read` and `execute` tools |
| Who predicts the size | The Copilot model | The Foundry deployment |
| Who picks the route | The agent, by the routing rule | The tool, by the routing rule |
| Tool | none | [samples/foundry-classify.sh](samples/foundry-classify.sh), described by [samples/foundry-classify.tool.json](samples/foundry-classify.tool.json) |
| Output | `workshop/tracker/runs/<number>-classification.json` | the same file, in the same format |
| Schema check and labels | `classification-gate.sh` | the same, unchanged |

The tool definition says what the tool takes, a ticket number, and what the model returns: `size`, `examples` and `rationale`, and no route. The tool sends that output schema to Foundry as the response format, so the model has to answer in it. It reads the ticket and its labels, refuses a ticket that does not carry `ready-for-classification`, and adds the route itself: `build` for a small ticket without `cross-cutting`, `spec` for every other. When the model's answer is not a decision, the tool writes it as it is and exits 1, and the schema check escalates the ticket.

#### Steps

Start from the three triaged tickets, as in step 1 of the lab.

1. See the request without sending it.

   ```bash
   FOUNDRY_DEPLOYMENT=my-deployment bash workshop/intake/classification/samples/foundry-classify.sh 1 --request
   ```

   ```powershell
   $env:FOUNDRY_DEPLOYMENT = "my-deployment"
   pwsh workshop/intake/classification/samples/foundry-classify.ps1 1 --request
   ```

   You should see a JSON body with `"model": "my-deployment"`, a system message with the planning-poker examples, a user message with ticket 1 and its labels, and a `response_format` whose schema is the `outputSchema` of the tool definition. No key is in it.

2. Check the labels without Foundry. The tool reads a recorded Foundry response in place of calling.

   ```bash
   bash workshop/intake/classification/samples/foundry-classify.sh 1 --recorded workshop/intake/classification/tests/recorded/foundry-response-clear-bug.json
   bash workshop/intake/classification/checks/classification-gate.sh 1 workshop/tracker/runs/1-classification.json --agent classification-foundry
   ```

   ```powershell
   pwsh workshop/intake/classification/samples/foundry-classify.ps1 1 --recorded workshop/intake/classification/tests/recorded/foundry-response-clear-bug.json
   pwsh workshop/intake/classification/checks/classification-gate.ps1 1 workshop/tracker/runs/1-classification.json --agent classification-foundry
   ```

   You should see `ticket 1: Foundry predicted size:small, route build.` and then `ticket 1: ready-for-classification -> ready-for-build (size:small)`, the line the agent path printed in step 5 of the lab. The provenance comment names `classification-foundry` as the agent. Start from the three triaged tickets again before the next step.

3. Set the three variables and activate the Foundry agent in place of yours.

   ```bash
   export FOUNDRY_ENDPOINT=https://<resource>.services.ai.azure.com
   export FOUNDRY_API_KEY=<key>
   export FOUNDRY_DEPLOYMENT=<deployment name>
   cp .github/agents/classification.agent.md .github/agents/classification.agent.md.mine
   cp workshop/intake/classification/samples/classification-foundry.agent.md .github/agents/classification.agent.md
   ```

   ```powershell
   $env:FOUNDRY_ENDPOINT = "https://<resource>.services.ai.azure.com"
   $env:FOUNDRY_API_KEY = "<key>"
   $env:FOUNDRY_DEPLOYMENT = "<deployment name>"
   Copy-Item .github/agents/classification.agent.md .github/agents/classification.agent.md.mine
   Copy-Item workshop/intake/classification/samples/classification-foundry.agent.md .github/agents/classification.agent.md
   ```

   You should see one agent named `classification` in the agent picker, with the description that names the Foundry classifier tool. Restart Copilot CLI if it was running. Set the variables in the shell Copilot CLI starts from, or the tool will not see them.

4. Ask the agent: `Classify ticket 1.` It runs the tool. Then run the schema check as the agent tells you, with `--agent classification-foundry`.

   You should see `ticket 1: ready-for-classification -> ready-for-build (size:small)` if the deployment predicts small, and `ticket 3: ready-for-classification -> ready-for-spec (size:<size>)` for ticket 3 whatever it predicts. If a variable is missing, the tool names it and writes nothing.

5. Compare the two paths: `tracker.sh show 1` (or `tracker.ps1 show 1`) on each. The labels, the prediction comment and the provenance fields are the same. Only the agent name and the rationale differ.

To go back to your own agent, run `mv .github/agents/classification.agent.md.mine .github/agents/classification.agent.md`, or in PowerShell `Move-Item -Force .github/agents/classification.agent.md.mine .github/agents/classification.agent.md`.
