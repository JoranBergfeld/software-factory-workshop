# Escalation

One label, one record, and a relabel to resume. The same in every lane.

::: notes
Participants meet escalation in several labs: the schema check in Intake, Build running out of retries, Review hitting its round limit, Operate with inconclusive evidence. It is the same contract every time.
:::

## One label

- When an activity runs out of retries, or needs a decision or authority beyond its limits, automation stops and applies `escalate to human`.
- Retry limits are configurable per lane.
- The email addresses in the shared code owners file are the recipients for every lane.

`needs-info` is not an escalation. It waits on the reporter.

::: notes
On the Markdown tracker the label sits in the labels field. On a hosted tracker, an optional workflow can email the code owners a link when the label is applied, so escalations do not sit unseen.
:::

## One record

Every escalation records three things on the ticket:

1. What happened.
2. What the activity tried.
3. The decision needed.

::: notes
The third item is the one people leave out. A record that says "it failed" makes the human start over. A record that names the decision lets them make it.
:::

## Resume by relabel

A person with ordinary tracker edit rights replaces `escalate to human` with the lane's trigger label.

| Escalated in | Relabel to |
| --- | --- |
| Triage | `needs-triage` |
| Classification | `ready-for-classification` |
| Specification | `ready-for-spec` |
| Build | `ready-for-build` |
| Review | `ready-for-review` |
| Deployment | `ready-for-deploy` |

The relabel is the authorization.

::: notes
There is no separate approval step and no special permission. Changing the label is the decision, and the tracker's history records who made it.
:::
