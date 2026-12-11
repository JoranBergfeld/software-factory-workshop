# Triage

You write a triage agent, run it on three seeded tickets and watch their state labels move. A deterministic check, the schema gate, stands between the agent and the labels.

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
| [checks/triage-gate.sh](checks/triage-gate.sh) | The schema gate. It validates an output and then changes the labels. |
| [seed/](seed/) | Three tickets: a clear small bug, a vague feature and a cross-cutting change |
| [samples/triage.agent.md](samples/triage.agent.md) | A sample triage agent, written as a Copilot custom agent |
| [tests/](tests/) | Recorded agent outputs and the test that runs the gate on them |

### The output and the gate

The agent writes one JSON object to `workshop/tracker/runs/<number>-triage.json`:

```json
{
  "type": "bug",
  "clarity": "clear",
  "crossCutting": false,
  "rationale": "The ticket names the endpoint, the input, the actual and expected response, and the file."
}
```

`type`, `clarity` and `crossCutting` are the decision. `question` is required when `clarity` is `needs-info`, and `rationale` is required always. Any other field, such as `priority`, fails the gate.

The gate is run as `bash workshop/intake/triage/checks/triage-gate.sh <number> <output file>`. It exits 0 when it moved the ticket, 1 when it escalated it, and 2 when the command was wrong or the ticket does not carry `needs-triage` or carries `escalate to human`. On exit 2 it changes nothing. `--agent <name>` names the agent in the provenance comment. The default is `triage`.

### The provenance comment

Every run of the gate adds a provenance comment, written by `triage-gate`, whatever the outcome. It is a fenced block with one field per line:

| Field | What it records |
| --- | --- |
| `activity` | `triage` |
| `agent` | The agent whose output was gated |
| `schema-gate` | `passed` or `failed` |
| `decision` | `ready-for-classification`, `needs-info` or `escalated` |
| `labels-before` | The ticket's labels before the gate ran |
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

The human reads each ticket, decides the type, the clarity and the cross-cutting flag, and writes the output file by hand. The gate then moves the labels exactly as it would for an agent. No agent runs.

Progression criteria: the team has written its triage rules down well enough to give them to an agent (what counts as clear, what counts as cross-cutting), and it knows its own two rates for human triage, to compare the agent against.

### 2. Decoration

The agent reads the ticket and writes the output file. The human reads the output, corrects it when it is wrong, and runs the gate. Each correction is noted.

Progression criteria: over a run of tickets of one type, the human rarely corrects the type and rarely calls a ticket unclear that the agent called clear.

### 3. Augmentation

The agent's output goes to the gate without a human reading it first. The human answers the reporters' replies to `needs-info`, deals with `escalate to human`, and spot-checks triaged tickets. A type the human changes on a triaged ticket counts against the agent.

Progression criteria: for a category of tickets, the type change rate and the returned-as-unclear rate stay below limits the team sets, over a period the team sets.

### 4. Graduation

A human grants triage autonomy for a category of tickets. For that category, `needs-triage` starts the agent and the gate with no person involved, through a trigger such as a workflow that runs when a ticket is created. People see only `needs-info` replies and `escalate to human`. The grant is withdrawn when either rate rises past its limit.

Progression criteria: graduation is the last step. The grant is reviewed against the same two rates.

## Lab

Run every command from the repository root in the dev container. The lab works at the decoration step: the agent proposes, and you run the gate.

1. Import the three seeded tickets into the tracker.

   ```bash
   for seed in workshop/intake/triage/seed/*.md; do bash workshop/tracker/tracker.sh import "$seed"; done
   bash workshop/tracker/tracker.sh list
   ```

   You should see the numbers 1, 2 and 3, then three lines, each with `needs-triage`. Three files are in `workshop/tracker/tickets/`.

2. Read the three tickets in `workshop/tracker/tickets/`. Decide for each one its type, whether it is clear and whether it is cross-cutting, and write it down.

   You should see nothing change. Your notes are what you compare the agent against.

3. Activate the sample agent by copying it to where Copilot discovers agents.

   ```bash
   mkdir -p .github/agents
   cp workshop/intake/triage/samples/triage.agent.md .github/agents/triage.agent.md
   ```

   You should see an agent named `triage` in the agent picker of your Copilot surface: `/agent` in Copilot CLI, or the agents list of the chat view in VS Code. Restart Copilot CLI if it was running when you copied the file.

4. Make the agent yours. Open `.github/agents/triage.agent.md` and change the rules for clear and cross-cutting to match your notes from step 2. Keep the output format: the gate checks it.

   You should see nothing change yet.

5. Select the `triage` agent and ask it: `Triage ticket 1.` Then run the gate on its output.

   ```bash
   bash workshop/intake/triage/checks/triage-gate.sh 1 workshop/tracker/runs/1-triage.json
   ```

   You should see `workshop/tracker/runs/1-triage.json` with `"type": "bug"`, `"clarity": "clear"` and `"crossCutting": false`, and then the line `ticket 1: needs-triage -> ready-for-classification (type:bug)`. The agent's judgement can differ from this. Whatever it decides, the gate applies an output that passes the schema.

6. Do the same for ticket 2, the vague feature.

   You should see `ticket 2: needs-triage -> needs-info`. `bash workshop/tracker/tracker.sh show 2` ends with a comment from `triage` that starts `Question for the reporter:`, then the provenance comment.

7. Do the same for ticket 3, the cross-cutting change.

   You should see `ticket 3: needs-triage -> ready-for-classification (type:chore, cross-cutting)`.

8. Watch the labels.

   ```bash
   bash workshop/tracker/tracker.sh list
   bash workshop/tracker/tracker.sh show 1
   ```

   You should see ticket 1 on `ready-for-classification, type:bug`, ticket 2 on `needs-info`, and ticket 3 on `ready-for-classification, type:chore, cross-cutting`. Ticket 1 ends with a provenance block that has `schema-gate: passed` and `decision: ready-for-classification`.

9. Feed the gate a malformed output. Create a fourth ticket and run the gate with a recorded output that has a wrong type, a wrong flag and a priority.

   ```bash
   bash workshop/tracker/tracker.sh create bug "Basket badge shows the wrong count"
   bash workshop/intake/triage/checks/triage-gate.sh 4 workshop/intake/triage/tests/recorded/malformed-bad-values.json
   echo "exit code $?"
   ```

   You should see `ticket 4: needs-triage -> escalate to human (schema gate failed)`, three lines naming the broken rules, and `exit code 1`. `tracker.sh labels 4` prints `escalate to human` alone. The ticket has a comment with `What happened:`, `What was tried:` and `Decision needed:`, and a provenance block with `schema-gate: failed`.

10. Resume the escalated ticket as the human who owns it, by replacing `escalate to human` with `needs-triage`.

    ```bash
    bash workshop/tracker/tracker.sh set-labels 4 needs-triage
    ```

    You should see `tracker.sh list` show ticket 4 on `needs-triage` alone. Triage can run on it again: `bash workshop/escalation/eligible.sh 4 triage` prints `ticket 4 is eligible for triage: it carries needs-triage.` Before the relabel it said the ticket carries `escalate to human`, and the gate refused to run on it.

11. Answer the question on ticket 2 as its reporter, and send the ticket back to triage.

    ```bash
    echo "Remember the basket between visits for a signed-in customer. A customer who signs in on another device sees the same basket." | bash workshop/tracker/tracker.sh comment 2 reporter
    bash workshop/tracker/tracker.sh set-labels 2 needs-triage
    ```

    Then ask the agent to triage ticket 2 again and run the gate. You should see the ticket move to `ready-for-classification` if the agent now finds it clear, or stay on `needs-info` with a new question if it does not.

## Extra work

- Write a fourth seeded ticket that sits on the line between two types, record the output you expect, and add a case for it to `tests/triage-test.sh`. Run `bash workshop/run-tests.sh` and see it pass.
- Move to augmentation: give the agent the `execute` tool and tell it to run the gate itself on its output. Compare what you check before and after.
- Add a deterministic keyword check that runs before the gate and forces `cross-cutting` when a ticket names a risk word such as `authentication`, `payment` or `migration`, whatever the agent says.

## Optional

- Run the same agent on the same three tickets in a second Copilot surface, such as VS Code after Copilot CLI, and compare the two output files.
- Ask the agent to triage a ticket with a deliberately missing title or empty body, and see whether it returns `needs-info` or something the gate rejects.
