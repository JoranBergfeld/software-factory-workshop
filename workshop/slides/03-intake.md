# Intake

Intake owns one outcome: a new ticket has a type, a size and a route.

::: notes
Every ticket enters here, including the prevention tickets Operate files. Intake labels and routes work. It never writes a spec and never opens a Wayfinder map, even for large or cross-cutting work.
:::

## Intake activities

| Activity | Starts on | Decides | Sets |
| --- | --- | --- | --- |
| Triage | `needs-triage` | Type (bug, feature, chore), cross-cutting or not, clear enough or not | `ready-for-classification`, or `needs-info` |
| Classification | `ready-for-classification` | Size and route | A size label, then `ready-for-build` or `ready-for-spec` |

Priority stays with a person.

::: notes
The two activities form a chain. Triage holds an unclear ticket on needs-info and asks the reporter. That is waiting on the reporter, which is different from waiting on a human decision, so it is not an escalation.

Classification sends small, clear work straight to ready-for-build and everything else to ready-for-spec.

Priority is a decision the factory deliberately does not automate. Point that out: some decisions in a lane stay with a person at every maturity step.
:::

## The schema check

- Both agents return structured output. Triage returns the type, clear or `needs-info`, and cross-cutting. Classification returns the size and the route.
- A supplied deterministic check validates that output before any label changes.
- When the check fails, no state label moves and the ticket escalates.
- Every agent decision leaves a provenance comment on the ticket.

::: notes
This is the first place participants see a deterministic check guard a probabilistic one. The agent can say anything it likes. Only output that passes the schema moves a label.

Malformed output stops safely: the ticket keeps its state label, gets escalate to human, and the record says what happened.
:::

## Intake maturity steps

| Maturity step | Agent | Human |
| --- | --- | --- |
| 0 Baseline | Nothing | Triages and sizes every ticket by hand |
| 1 Decoration | Suggests a type and a size in a comment | Sets the labels |
| 2 Augmentation | Sets the labels behind the schema check | Overrides a size or a type after the fact |
| 3 Graduation | Routes a category of tickets that no human looks at | Grants it and keeps the right to override |

::: notes
Classification starts at augmentation from day one: it sets the size and the route, and humans do not confirm each size. A human can replace the size label afterwards. The agent's prediction stays recorded in its comment, and that size override joins the predicted-versus-actual log.

Large or cross-cutting work is only labelled and routed, at every maturity step.
:::

## Intake progression criteria

| Activity | Evidence for the next maturity step |
| --- | --- |
| Triage | The rate of tickets returned as unclear, and the rate at which a human changes the type |
| Classification | The size override rate, and predicted versus actual size per type and size category |

::: notes
Size is a calibrated prediction. Each size override is a data point against the classifier, and the predicted-versus-actual log collects them, together with every resize Specification makes later.

Measuring these numbers belongs to a later metrics segment. Today we name the evidence and set up the log that would collect it.
:::

## In the Intake lab

The checkpoint provides the issue forms, the state labels, the schema and its check, and an empty predicted-versus-actual log.

1. Author the triage agent as a Copilot custom agent.
2. Author the classification agent, seeded with examples from planning-poker history.
3. Play the trigger on three seeded tickets.

| Seeded ticket | Ends on |
| --- | --- |
| A clear small bug | `ready-for-build` |
| A vague feature | `needs-info` |
| A cross-cutting change | `ready-for-spec` |

::: notes
Watch the labels move. The three tickets show how clarity, size and cross-cutting impact change a ticket's route.

Then replace one size by hand and look at what is left behind: the agent's prediction in its comment and a new line in the log.

Extra work: duplicate detection, and a deterministic keyword override that forces cross-cutting for risk words such as auth, payments or schema migration, whatever the agent says.

Optional: swap the classifier's insides for a Foundry decision model behind a tool call. The label contract does not change.
:::

## Not built in the Intake lab

- Graduation of triage or classification. The lab does not demonstrate it.
- A real trigger on `needs-triage`. You play the trigger.
- Any automation of priority.

::: notes
Graduation for Intake would mean a category of tickets routed with no human looking. The evidence for that is the override rates from the previous slide, collected over real work. A workshop run does not produce it.

The instructor demonstration runs Intake on a real trigger, from the moment the issue is created.
:::
