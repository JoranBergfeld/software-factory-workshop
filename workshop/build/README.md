# Build

Build owns one outcome: a ticket that is ready to build ends as a candidate with its tests, handed to Review, or with a person who has the decision Build could not make. The words used here are defined in the [glossary](../../GLOSSARY.md).

To work through Build, follow the [Implementation lab guide](implementation/README.md). It takes you from a seeded ticket to an implementation agent of your own, and every command in it is shown for bash and for PowerShell 7.

## Activities

Build is one activity.

| Activity | Starts on | Sets | Lab guide |
| --- | --- | --- | --- |
| Implementation | `ready-for-build` | `ready-for-review`, or `escalate to human` | [implementation/](implementation/README.md) |

## State labels

Build consumes `ready-for-build`. Classification sets it on small work, and Specification sets it when a spec is ready. Review sets it again when it sends a candidate back with findings, and Build then adds commits to the same candidate.

Build sets `ready-for-review` when it hands over a candidate: the branch `candidate/<n>` with the change and its tests, as [Review defines it](../review/README.md#the-candidate). Only the handoff command sets it, and only when the candidate exists.

Build sets `escalate to human` when the implementation agent lacks an authority, meets a decision it cannot make, or uses up its retries. The retry limit is the `build` entry in [limits.yml](../escalation/limits.yml). That is the escalation every lane uses, and [the escalation contract](../escalation/README.md) describes the record, who is told and how a person resumes the work by setting `ready-for-build` again.

Both labels replace `ready-for-build`. The ticket's other labels, such as `size:small` and `type:bug`, stay.

## Shared assets

The tickets live in the [Markdown tracker](../tracker/README.md). The candidate and [candidate.sh](../review/candidate.sh), with its PowerShell version [candidate.ps1](../review/candidate.ps1), belong to Review, and Build creates the candidate that Review judges.
