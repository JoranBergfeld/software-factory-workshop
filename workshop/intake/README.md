# Intake

Intake owns one outcome: every new ticket ends with a type, a size and a route, or waits on its reporter. Intake never opens a Wayfinder map. Large or cross-cutting work is labelled and routed to Specification.

To work through the lane, do the [triage lab](triage/README.md#lab) and then the [classification lab](classification/README.md#lab). Each lab step that runs a script shows the command for bash and then the command for PowerShell 7, so you can work in either shell.

## Activities

Intake is a chain of two activities.

| Activity | Starts on | Sets | Lab guide |
| --- | --- | --- | --- |
| Triage | `needs-triage` | `ready-for-classification` and `type:<type>`, plus `cross-cutting` when it is; or `needs-info` | [triage/](triage/README.md) |
| Classification | `ready-for-classification` | a size label, then `ready-for-build` or `ready-for-spec` | [classification/](classification/README.md) |

## State labels

Intake consumes `needs-triage`, which every new ticket starts with, including the prevention tickets Operate files.

It sets `needs-info`, `ready-for-classification`, `size:small`, `size:medium` or `size:large`, `ready-for-build` and `ready-for-spec`. `needs-info` waits on the reporter and is not an escalation.

Both activities return structured output, and a schema check reads it before any label changes. When the output fails the schema check, no state label advances: `escalate to human` replaces the trigger label, with a record of what happened, what was tried and the decision needed. That is the escalation every lane uses, and [the escalation contract](../escalation/README.md) describes it: the record, who is told, the limits and how a person resumes the work. Intake has no escalation label of its own.

## Priority

Priority is not part of Intake's output. A person sets it.

## Shared assets

The tickets live in the [Markdown tracker](../tracker/README.md).

The [predicted-versus-actual log](classification/predicted-vs-actual.tsv) is in the classification folder. A size override appends to it, and Specification appends its resizes to the same file.
