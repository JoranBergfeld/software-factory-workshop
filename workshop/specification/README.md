# Specification

Specification owns one outcome: work that Intake routed here is described well enough to build, and goes on to Build. A human approves the spec unless its category of work has graduated. An approved spec is not a commitment to build. Priority stays with a person.

To work through the lane, do the labs of the [spec writing guide](spec-writing/README.md#lab) in order: the spec-critic lab, the to-spec lab, and then the advanced graduation lab. Each lab step that runs a script shows the command for bash and then the command for PowerShell 7, so you can work in either shell.

## Activities

Specification has one activity.

| Activity | Starts on | Sets | Lab guide |
| --- | --- | --- | --- |
| Spec writing | `ready-for-spec` | `ready-for-build`, once the spec is build-ready and approved, or build-ready in a graduated category | [spec-writing/](spec-writing/README.md) |

## State labels

Specification consumes `ready-for-spec`, which Classification sets on everything that is not small and clear. It sets `ready-for-build`, the label Build starts on. A person sets it by approving the spec, and approval sets it only when the build-ready check passes. For a category of work a person has graduated, the [graduation command](spec-writing/README.md#graduation) sets it without approval, when the graduation policy grants the category and the ledger is within the policy's thresholds. Neither sets priority.

The lane can resize a ticket either way, by replacing its `size:` label, without sending it back to Intake. A person resizes with [resize.sh or resize.ps1](spec-writing/README.md#resizing), and every resize is appended to the [predicted-versus-actual log](../intake/classification/predicted-vs-actual.tsv) that Classification is measured on.

When an agent in this lane cannot go on, it replaces `ready-for-spec` with `escalate to human` and leaves a record of what happened, what was tried and the decision needed. A person resumes the work by replacing `escalate to human` with `ready-for-spec`. Every lane escalates this way: see [escalation](../escalation/README.md).

## Spec depth follows size

How much gets written depends on the ticket's size label and on how clear its acceptance criteria are.

| The ticket | What gets written | Where |
| --- | --- | --- |
| `size:small`, clear acceptance criteria | Nothing. Classification sent it straight to `ready-for-build`, and it skips this lane. | |
| `size:small`, unclear acceptance criteria | The acceptance criteria | In the ticket |
| `size:medium` | A short spec from the [template](spec-writing/spec-template.md): the outcome, the boundaries and the acceptance criteria | In the ticket |
| `size:large`, or cross-cutting work of any size | A Wayfinder map: decision tickets that a person answers before anyone builds | On the tracker, one ticket per decision |

A resize moves the ticket to another row. A medium ticket resized to large gets a Wayfinder map in place of its short spec. Wayfinder maps never graduate: a person answers their decision tickets at every maturity step.

## Where specs and decisions live

Specs live on the tracker, in the ticket they describe, and close with it. The repository has no folder of specs.

A decision that outlives the ticket goes to the repository. A decision that is hard to reverse, such as a new table or a public API contract, gets an ADR in `docs/adr/`. A new domain term gets an entry in [GLOSSARY.md](../../GLOSSARY.md). Checking whether a spec needs either one is part of the critique that `spec-critic` writes.

## Shared assets

The tickets live in the [Markdown tracker](../tracker/README.md). The lane's skills for large work, `wayfinder` and `grilling`, are samples of the spec writing activity, in [spec-writing/samples/](spec-writing/samples/). The [lab guide](spec-writing/README.md#wayfinder-maps) describes them.

[wayfinder-demo.md](wayfinder-demo.md) is the instructor script of the lane's demonstration: a resize to large hands off to a Wayfinder map. It lists each step and what the room sees.
