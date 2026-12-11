# Triage

You write a triage agent, run it on three seeded tickets and watch their state labels move. A deterministic check, the schema check, stands between the agent and the labels.

To work through it, read the next three sections for what triage decides and what you are given, then follow the [Lab](#lab) step by step. Every step that runs a script shows the bash command and then the PowerShell 7 command. Use whichever shell you work in.

## What this activity owns

Triage decides three things about a new ticket:

- its type: bug, feature or chore
- whether it is clear enough to act on, or needs information from its reporter
- whether it is cross-cutting, which means the change reaches beyond one eShop service or touches code every service shares

Priority is not one of them. A person sets it. Size belongs to the next activity, classification.

## State labels

Triage starts on `needs-triage`. Every new ticket has it.

| Outcome | Labels the ticket ends with | Comments added |
| --- | --- | --- |
| Clear | `ready-for-classification`, `type:<type>`, and `cross-cutting` when it is | provenance |
| Unclear | `needs-info` | the question for the reporter, provenance |
| Malformed agent output | `escalate to human`, which replaces `needs-triage` | the escalation record, provenance |

`needs-info` waits on the reporter. It is not an escalation. When the reporter answers, a person sets `needs-triage` again and triage runs again.

`escalate to human` pauses the ticket until a person deals with it. No state label advances: the ticket never gets `ready-for-classification` from malformed output. The escalation record says what happened, what was tried and the decision needed. To run triage again, the person replaces `escalate to human` with `needs-triage`, the trigger label of triage. Relabelling is the authorization. The [escalation contract](../../escalation/README.md) is the same in every lane.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [../../tracker/](../../tracker/README.md) | The Markdown tracker, its commands and the bug, feature and chore issue forms |
| [checks/triage-output.schema.json](checks/triage-output.schema.json) | The schema of the triage agent's output |
| [checks/triage-gate.sh](checks/triage-gate.sh) | The schema check. It validates an output and then changes the labels. |
| [seed/](seed/) | Three tickets: a clear small bug, a vague feature and a cross-cutting change |
| [samples/triage.agent.md](samples/triage.agent.md) | A sample triage agent, written as a Copilot custom agent |
| [checks/keyword-override.sh](checks/keyword-override.sh) and [checks/risk-words.txt](checks/risk-words.txt) | For the extra work: the keyword override and the list of risk words it reads, which a person owns |
| [seed/extra-work/](seed/extra-work/) | For the extra work: a ticket that names a risk word, and a duplicate of the clear bug |
| [samples/triage-duplicates.agent.md](samples/triage-duplicates.agent.md) | For the extra work: the triage agent with duplicate detection |
| [tests/](tests/) | Recorded agent outputs, the test that runs the schema check on them, and the test of the extra work |

Each script in `checks/` has a PowerShell 7 version beside it, with the same name ending in `.ps1`. It takes the same arguments and does the same thing.

### The output and the schema check

The agent writes one JSON object to `workshop/tracker/runs/<number>-triage.json`:

```json
{
  "type": "bug",
  "clarity": "clear",
  "crossCutting": false,
  "rationale": "The ticket names the endpoint, the input, the actual and expected response, and the file."
}
```

`type`, `clarity` and `crossCutting` are the decision. `question` is required when `clarity` is `needs-info`, and `rationale` is required always. Any other field, such as `priority`, fails the schema check.

The schema check is run as `bash workshop/intake/triage/checks/triage-gate.sh <number> <output file>`, or `pwsh workshop/intake/triage/checks/triage-gate.ps1 <number> <output file>` in PowerShell. It exits 0 when it moved the ticket, 1 when it escalated it, and 2 when the command was wrong or the ticket does not carry `needs-triage` or carries `escalate to human`. On exit 2 it changes nothing. `--agent <name>` names the agent in the provenance comment. The default is `triage`.

### The provenance comment

Every run of the schema check adds a provenance comment, written by `triage-gate`, whatever the outcome. It is a fenced block with one field per line:

| Field | What it records |
| --- | --- |
| `activity` | `triage` |
| `agent` | The agent whose output was checked |
| `schema-check` | `passed` or `failed` |
| `decision` | `ready-for-classification`, `needs-info` or `escalated` |
| `labels-before` | The ticket's labels before the schema check ran |
| `labels-after` | The ticket's labels after it ran |
| `output` | The SHA-256 digest of the output file, so the decision can be matched to the exact output |
| `rationale` | The agent's rationale, or the rules the output broke |
| `at` | The time in UTC |

When a person later changes `type:<type>` by hand, the provenance comment still shows what the agent decided. That difference is what the progression criteria count.

## Maturity steps

Two numbers decide progression for triage:

- The returned-as-unclear rate is the share of tickets triage called clear that a later activity, or a developer, sends back because something is missing.
- The type change rate is the share of triaged tickets whose `type:<type>` label a person replaces.

The workshop shows what each step needs. It does not measure these rates. Measuring them belongs to a later part of the workshop.

### 1. Baseline

The human reads each ticket, decides the type, the clarity and the cross-cutting flag, and writes the output file by hand. The schema check then moves the labels exactly as it would for an agent. No agent runs.

Progression criteria: the team has written its triage rules down well enough to give them to an agent (what counts as clear, what counts as cross-cutting), and it knows its own two rates for human triage, to compare the agent against.

### 2. Decoration

The agent reads the ticket and writes the output file. The human reads the output, corrects it when it is wrong, and runs the schema check. Each correction is noted.

Progression criteria: over a run of tickets of one type, the human rarely corrects the type and rarely calls a ticket unclear that the agent called clear.

### 3. Augmentation

The agent's output goes to the schema check without a human reading it first. The human answers the reporters' replies to `needs-info`, deals with `escalate to human`, and spot-checks triaged tickets. A type the human changes on a triaged ticket counts against the agent.

Progression criteria: for a category of tickets, the type change rate and the returned-as-unclear rate stay below limits the team sets, over a period the team sets.

### 4. Graduation

A human grants triage autonomy for a category of tickets. For that category, `needs-triage` starts the agent and the schema check with no person involved, through a trigger such as a workflow that runs when a ticket is created. People see only `needs-info` replies and `escalate to human`. The grant is withdrawn when either rate rises past its limit.

Progression criteria: graduation is the last step. The grant is reviewed against the same two rates.

## Lab

Run every command from the repository root in the dev container. Each step shows the bash command first and then the PowerShell 7 command. The lab works at the decoration step: the agent proposes, and you run the schema check.

1. Import the three seeded tickets into the tracker.

   ```bash
   for seed in workshop/intake/triage/seed/*.md; do bash workshop/tracker/tracker.sh import "$seed"; done
   bash workshop/tracker/tracker.sh list
   ```

   ```powershell
   foreach ($seed in Get-ChildItem workshop/intake/triage/seed/*.md) { pwsh workshop/tracker/tracker.ps1 import $seed.FullName }
   pwsh workshop/tracker/tracker.ps1 list
   ```

   You should see the numbers 1, 2 and 3, then three lines, each with `needs-triage`. Three files are in `workshop/tracker/tickets/`.

2. Read the three tickets in `workshop/tracker/tickets/`. Decide for each one its type, whether it is clear and whether it is cross-cutting, and write it down.

   You should see nothing change. Your notes are what you compare the agent against.

3. Activate the sample agent by copying it to where Copilot discovers agents.

   ```bash
   mkdir -p .github/agents
   cp workshop/intake/triage/samples/triage.agent.md .github/agents/triage.agent.md
   ```

   ```powershell
   New-Item -ItemType Directory -Force .github/agents
   Copy-Item workshop/intake/triage/samples/triage.agent.md .github/agents/triage.agent.md
   ```

   You should see an agent named `triage` in the agent picker of your Copilot surface: `/agent` in Copilot CLI, or the agents list of the chat view in VS Code. Restart Copilot CLI if it was running when you copied the file.

4. Make the agent yours. Open `.github/agents/triage.agent.md` and change the rules for clear and cross-cutting to match your notes from step 2. Keep the output format: the schema check reads it.

   You should see nothing change yet.

5. Select the `triage` agent and ask it: `Triage ticket 1.` Then run the schema check on its output.

   ```bash
   bash workshop/intake/triage/checks/triage-gate.sh 1 workshop/tracker/runs/1-triage.json
   ```

   ```powershell
   pwsh workshop/intake/triage/checks/triage-gate.ps1 1 workshop/tracker/runs/1-triage.json
   ```

   You should see `workshop/tracker/runs/1-triage.json` with `"type": "bug"`, `"clarity": "clear"` and `"crossCutting": false`, and then the line `ticket 1: needs-triage -> ready-for-classification (type:bug)`. The agent's judgement can differ from this. Whatever it decides, the schema check applies an output that passes the schema.

6. Do the same for ticket 2, the vague feature.

   You should see `ticket 2: needs-triage -> needs-info`. `bash workshop/tracker/tracker.sh show 2` (in PowerShell, `pwsh workshop/tracker/tracker.ps1 show 2`) ends with a comment from `triage` that starts `Question for the reporter:`, then the provenance comment.

7. Do the same for ticket 3, the cross-cutting change.

   You should see `ticket 3: needs-triage -> ready-for-classification (type:chore, cross-cutting)`.

8. Watch the labels.

   ```bash
   bash workshop/tracker/tracker.sh list
   bash workshop/tracker/tracker.sh show 1
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 list
   pwsh workshop/tracker/tracker.ps1 show 1
   ```

   You should see ticket 1 on `ready-for-classification, type:bug`, ticket 2 on `needs-info`, and ticket 3 on `ready-for-classification, type:chore, cross-cutting`. Ticket 1 ends with a provenance block that has `schema-check: passed` and `decision: ready-for-classification`.

9. Feed the schema check a malformed output. Create a fourth ticket and run the schema check with a recorded output that has a wrong type, a wrong flag and a priority.

   ```bash
   bash workshop/tracker/tracker.sh create bug "Basket badge shows the wrong count"
   bash workshop/intake/triage/checks/triage-gate.sh 4 workshop/intake/triage/tests/recorded/malformed-bad-values.json
   echo "exit code $?"
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 create bug "Basket badge shows the wrong count"
   pwsh workshop/intake/triage/checks/triage-gate.ps1 4 workshop/intake/triage/tests/recorded/malformed-bad-values.json
   "exit code $LASTEXITCODE"
   ```

   You should see `ticket 4: needs-triage -> escalate to human (schema check failed)`, three lines naming the broken rules, and `exit code 1`. `tracker.sh labels 4` prints `escalate to human` alone. The ticket has a comment with `What happened:`, `What was tried:` and `Decision needed:`, and a provenance block with `schema-check: failed`.

10. Resume the escalated ticket as the human who owns it, by replacing `escalate to human` with `needs-triage`.

    ```bash
    bash workshop/tracker/tracker.sh set-labels 4 needs-triage
    ```

    ```powershell
    pwsh workshop/tracker/tracker.ps1 set-labels 4 needs-triage
    ```

    You should see `tracker.sh list` show ticket 4 on `needs-triage` alone. Triage can run on it again: `bash workshop/escalation/eligible.sh 4 triage` (in PowerShell, `pwsh workshop/escalation/eligible.ps1 4 triage`) prints `ticket 4 is eligible for triage: it carries needs-triage.` Before the relabel it said the ticket carries `escalate to human`, and the schema check refused to run on it.

11. Answer the question on ticket 2 as its reporter, and send the ticket back to triage.

    ```bash
    echo "Remember the basket between visits for a signed-in customer. A customer who signs in on another device sees the same basket." | bash workshop/tracker/tracker.sh comment 2 reporter
    bash workshop/tracker/tracker.sh set-labels 2 needs-triage
    ```

    ```powershell
    "Remember the basket between visits for a signed-in customer. A customer who signs in on another device sees the same basket." | pwsh workshop/tracker/tracker.ps1 comment 2 reporter
    pwsh workshop/tracker/tracker.ps1 set-labels 2 needs-triage
    ```

    Then ask the agent to triage ticket 2 again and run the schema check. You should see the ticket move to `ready-for-classification` if the agent now finds it clear, or stay on `needs-info` with a new question if it does not.

## Extra work

- Write a fourth seeded ticket that sits on the line between two types, record the output you expect, and add a case for it to `tests/triage-test.sh`. Run `bash workshop/run-tests.sh` and see it pass.
- Move to augmentation: give the agent the `execute` tool and tell it to run the keyword override and the schema check itself on its output. Compare what you check before and after.

The two parts below start where the lab ends, with tickets 1 to 4 in the tracker. `tracker.sh import` prints the number of the ticket it creates, and the commands of both shells keep it in `$n`.

### Keyword override

Some words mark work the team never wants routed as a change to one service, whatever the agent thinks. The keyword override is a deterministic check that runs after the agent writes its output and before the schema check moves any label. When the ticket's title or body names a risk word, the override sets `crossCutting` to `true` in the output. The schema check then adds `cross-cutting`, and classification routes the ticket to `ready-for-spec`.

The risk words are in [checks/risk-words.txt](checks/risk-words.txt): `auth`, `payment` and `schema migration` to start with. A person owns the file: an agent reads it and never edits it. Matching ignores case, and a word matches at the start of a longer word, so `auth` matches `authentication`. Words in comments do not count. The override changes nothing when no risk word appears or the output already says `true`, and it leaves output that is not a triage output for the schema check to escalate.

1. Import the seeded ticket about the order page. It names the payment status and changes only the web app.

   ```bash
   n=$(bash workshop/tracker/tracker.sh import workshop/intake/triage/seed/extra-work/payment-status-page.md); echo "$n"
   ```

   ```powershell
   $n = pwsh workshop/tracker/tracker.ps1 import workshop/intake/triage/seed/extra-work/payment-status-page.md; $n
   ```

   You should see `5`, and ticket 5 on `needs-triage` in `tracker.sh list`.

2. Ask the `triage` agent: `Triage ticket 5.` To skip the agent, copy the recorded output: `cp workshop/intake/triage/tests/recorded/payment-status-page.json workshop/tracker/runs/$n-triage.json`, or in PowerShell `Copy-Item workshop/intake/triage/tests/recorded/payment-status-page.json "workshop/tracker/runs/$n-triage.json"`.

   You should see an output with `"type": "feature"` and, most likely, `"crossCutting": false`: only the web app changes.

3. Run the keyword override on the output, then the schema check.

   ```bash
   bash workshop/intake/triage/checks/keyword-override.sh $n workshop/tracker/runs/$n-triage.json
   bash workshop/intake/triage/checks/triage-gate.sh $n workshop/tracker/runs/$n-triage.json
   ```

   ```powershell
   pwsh workshop/intake/triage/checks/keyword-override.ps1 $n "workshop/tracker/runs/$n-triage.json"
   pwsh workshop/intake/triage/checks/triage-gate.ps1 $n "workshop/tracker/runs/$n-triage.json"
   ```

   You should see `ticket 5: keyword override: crossCutting false -> true (risk word: payment)` and then `ticket 5: needs-triage -> ready-for-classification (type:feature, cross-cutting)`. `tracker.sh show 5` has a comment from `keyword-override` that names `payment`, says the agent's output said `crossCutting: false`, and gives the SHA-256 digest of the output before the override. The provenance comment from `triage-gate` follows it. If the agent already said `true`, the override prints that the output already says `crossCutting true` and changes nothing.

4. Add a word your team treats as risky, such as `checkout`, on a line of its own in `risk-words.txt`. Run the override on ticket 1's output again: `bash workshop/intake/triage/checks/keyword-override.sh 1 workshop/tracker/runs/1-triage.json`, or `pwsh workshop/intake/triage/checks/keyword-override.ps1 1 workshop/tracker/runs/1-triage.json`.

   You should see `ticket 1: no risk word; the output is unchanged`, because ticket 1 is about the catalog. A line with anything but lower-case letters, digits, spaces and hyphens makes the override exit 2 and change nothing.

### Duplicate detection

[samples/triage-duplicates.agent.md](samples/triage-duplicates.agent.md) is a version of the triage agent that compares the ticket with the open tickets in `workshop/tracker/tickets/` before it decides. When it finds a likely duplicate, it holds the ticket on `needs-info` and asks the reporter whether it is the same problem as the other ticket. The reporter decides. The agent closes and merges nothing, and the output format does not change.

1. Activate the sample in place of your triage agent. Keep a copy of yours first: Copilot only discovers files that end in `.agent.md`.

   ```bash
   cp .github/agents/triage.agent.md .github/agents/triage.agent.md.mine
   cp workshop/intake/triage/samples/triage-duplicates.agent.md .github/agents/triage.agent.md
   ```

   ```powershell
   Copy-Item .github/agents/triage.agent.md .github/agents/triage.agent.md.mine
   Copy-Item workshop/intake/triage/samples/triage-duplicates.agent.md .github/agents/triage.agent.md
   ```

   You should see one agent named `triage` in the agent picker, with the new description. Restart Copilot CLI if it was running.

2. Import the seeded duplicate. It reports ticket 1's bug again from the web app: the previous-page link on the catalog page leads to `pageIndex=-1`, and the Catalog API answers 500.

   ```bash
   n=$(bash workshop/tracker/tracker.sh import workshop/intake/triage/seed/extra-work/duplicate-catalog-paging.md); echo "$n"
   ```

   ```powershell
   $n = pwsh workshop/tracker/tracker.ps1 import workshop/intake/triage/seed/extra-work/duplicate-catalog-paging.md; $n
   ```

   You should see the next ticket number: `6` if you did the keyword override first.

3. Ask the agent to triage the new ticket, and run the schema check on its output. To skip the agent, copy `workshop/intake/triage/tests/recorded/duplicate-of-1.json` to `workshop/tracker/runs/$n-triage.json` first.

   ```bash
   bash workshop/intake/triage/checks/triage-gate.sh $n workshop/tracker/runs/$n-triage.json
   ```

   ```powershell
   pwsh workshop/intake/triage/checks/triage-gate.ps1 $n "workshop/tracker/runs/$n-triage.json"
   ```

   You should see `ticket 6: needs-triage -> needs-info`. `tracker.sh show $n` ends with a question for the reporter that names ticket 1 and asks whether this is the same problem, and a provenance comment whose rationale starts `Likely a duplicate of ticket 1:`. Ticket 1 keeps its labels.

4. Ask the agent to triage ticket 5 again after setting it back with `bash workshop/tracker/tracker.sh set-labels 5 needs-triage` (in PowerShell, `pwsh workshop/tracker/tracker.ps1 set-labels 5 needs-triage`).

   You should see an output whose rationale says no open ticket reports the same thing. Two tickets about the same service that ask for different changes are not duplicates.

To go back to your own agent, run `mv .github/agents/triage.agent.md.mine .github/agents/triage.agent.md`, or in PowerShell `Move-Item -Force .github/agents/triage.agent.md.mine .github/agents/triage.agent.md`.

## Optional

- Run the same agent on the same three tickets in a second Copilot surface, such as VS Code after Copilot CLI, and compare the two output files.
- Ask the agent to triage a ticket with a deliberately missing title or empty body, and see whether it returns `needs-info` or something the schema check rejects.
