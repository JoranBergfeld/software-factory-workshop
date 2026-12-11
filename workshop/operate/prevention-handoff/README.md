# Prevention handoff

In this activity you let the incident-response agent turn a recovered incident into one follow-up ticket. The agent drafts the ticket, and the tracker write action files it with `needs-triage`, so Intake picks it up like any other ticket. You then ask for a second follow-up and see that nothing is filed.

To work through it, read the next three sections for what the handoff owns and what you are given, then do steps 10 and 11 of the [Operate lab](../README.md#lab) in order. Every step that runs a script shows the bash command and then the PowerShell 7 command. This page is the lab guide for the Prevention handoff activity of the [Operate lane](../README.md).

## What this activity owns

Prevention handoff owns the follow-up ticket: one per incident, filed only after the recovery check has passed. The ticket links the incident evidence, the mitigation and the recovery result, and carries one prevention criterion that Intake can test: the checkout probe must pass before exposure widens on future revisions.

The activity does not fix the cause. That is work for the lanes that follow Intake.

## State labels

Prevention handoff starts on `recovered`, which the recovery check sets when the probe passes. It sets `follow-up-filed` on the incident and `needs-triage` on the new ticket.

| Case | What happens | Exit code |
| --- | --- | --- |
| Recovered, no follow-up yet, a valid draft | One ticket filed on `needs-triage`. The incident moves to `follow-up-filed`, and its `follow-up` field holds the ticket number. | 0 |
| The incident already has a follow-up | Nothing filed. The command says which ticket it has. | 0 |
| The recovery check has not passed | Nothing filed. The command prints a line that starts with `REFUSED`. | 1 |
| The draft is malformed | Nothing filed. `recovered` becomes `escalate to human`, with the record. | 1 |

The command reads the `recovery` field as well as the label, so relabelling an incident to `recovered` by hand does not file a ticket for an incident whose recovery check failed. It reads the `follow-up` field, so relabelling cannot file a second ticket either.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [checks/file-follow-up.sh](checks/file-follow-up.sh) | The tracker write action. It checks the draft, builds the ticket body from the draft and the incident record, and files it in the Markdown tracker. |
| [tests/](tests/) | A recorded follow-up draft and the test that files it |

Each script in `checks/` has a PowerShell 7 version beside it, `<name>.ps1`, which takes the same arguments and prints the same lines. Run it with `pwsh` in place of `bash`.

### The draft and the ticket

The agent writes one JSON object to `workshop/operate/runs/<number>-follow-up.json` with three fields: `title`, `summary` and `preventionCriterion`. The criterion must name `workshop/operate/mitigation/checks/checkout-probe.sh`, the check that tests it.

The action is run as `bash workshop/operate/prevention-handoff/checks/file-follow-up.sh <number> <draft file>`, or in PowerShell as `pwsh workshop/operate/prevention-handoff/checks/file-follow-up.ps1 <number> <draft file>`. The ticket it files has these sections:

| Section | Where it comes from |
| --- | --- |
| What happened | The draft's summary |
| Incident evidence | The incident record: a link to it, the alert, the endpoint, the faulty revision, the cited requests and exceptions, the telemetry folder and the diagnosis file |
| Mitigation | The rollback tool's comment |
| Recovery result | The probe line the recovery check attached |
| Prevention criterion | The draft's criterion |

The agent writes the parts a person would judge. The action adds the evidence, so it is complete whatever the agent wrote.

## Maturity steps

Operate describes its curves in its own words.

### Baseline: a human drafts the follow-up

A person writes the follow-up ticket from the incident record and files it with `needs-triage`.

Progression criteria: the team agrees what a follow-up must carry: which evidence, and what makes a prevention criterion testable.

### Supervised: the agent drafts the follow-up

The agent drafts the title, the summary and the criterion, and runs the tracker write action. A person reads the filed ticket. This is the step the lab builds.

Progression criteria: over rehearsed incidents, the filed tickets carry the incident context and recovery evidence, Triage rarely sends them back as unclear, and the criterion is one Intake can act on.

### Automatic filing after verified recovery

`recovered` starts the agent and the action with no person involved. The action's own rules hold: one follow-up per incident, and none before a passing recovery check.

Progression criteria: this is the last step. The grant is withdrawn when a filed ticket lacks its evidence or an incident gets a second ticket.

## Lab

The lab for this activity is steps 10 and 11 of the [Operate lab](../README.md#lab): let the agent file the follow-up, then ask for a second one and see that nothing is filed.

## Extra work

- Run Triage on the follow-up ticket with the triage agent from the [Intake lab](../../intake/triage/README.md) and see where it routes.
- Write a draft whose criterion is "Be more careful with checkout." and run the action on a recovered incident. Read the escalation record.
- Add a check that the ticket's title names the faulty revision.

## Optional

- With a hosted tracker chosen in workshop setup, ask the agent to file the same ticket through the tracker's MCP server, with the label `needs-triage`, and compare it with the Markdown ticket.
- With the Azure lane on, the Azure walkthrough adds the preventive monitor: an availability test that runs the checkout probe against every new revision.
