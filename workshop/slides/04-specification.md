# Specification

Specification owns one outcome: the work is described well enough to build.

::: notes
Specification starts on ready-for-spec and ends with ready-for-build on a build-ready spec. Specs live on the tracker and close with their ticket. A decision that is hard to reverse gets an ADR in the repository, and a new term goes in the glossary.
:::

## Specification activities

One activity, spec writing. It starts on `ready-for-spec` and sets `ready-for-build`.

Spec depth follows size.

| Size | What gets written |
| --- | --- |
| Small, clear criteria | Nothing. It skipped the lane. |
| Small, unclear criteria | Acceptance criteria, written into the ticket |
| Medium | A short spec in the ticket: the outcome, boundaries and acceptance criteria |
| Large or cross-cutting | A Wayfinder map, whose decision tickets a human answers |

::: notes
Over-specifying small work is a cost, so the depth follows the size label Intake set.

The lane can resize a ticket either way without sending it back to Intake. Every resize joins the predicted-versus-actual log, so a wrong prediction costs no ceremony and still counts.
:::

## The build-ready check

A spec is build-ready when three things hold:

1. A deterministic check passes: the template sections are filled, the spec links to its ticket, and it has at least one acceptance criterion.
2. Every acceptance criterion is verifiable. Checking that is what the critique is mainly for, and it is a human's judgement until graduation.
3. A human approves, unless the category has graduated.

An approved spec is not a commitment to build. Priority stays human.

::: notes
Point out which part is mechanical and which is judgement. A script can tell whether a section is empty. It cannot tell whether "the page loads fast" is verifiable. That is what spec-critic is for.
:::

## Specification maturity steps

The maturity curve is who writes the spec. The critique runs at every maturity step.

| Maturity step | Agent | Human |
| --- | --- | --- |
| 0 Baseline | Nothing | Writes the spec from the template |
| 1 Decoration | `spec-critic` critiques the spec and only comments | Writes the spec and acts on the critique |
| 2 Augmentation | `to-spec` drafts the spec into the ticket, and `spec-critic` reviews the draft | Edits and approves it |
| 3 Graduation | Its draft is build-ready without waiting, for a graduated category | Grants graduation and keeps the right to override |

::: notes
spec-critic checks that every acceptance criterion is verifiable, and whether the change warrants an ADR or a glossary term. That second check is how durable decisions reach the repository and not only the tracker.

Wayfinder maps never graduate. A human answers their decision tickets at every maturity step.
:::

## Specification progression criteria

| From | To | Evidence |
| --- | --- | --- |
| Baseline | Decoration | The template and the deterministic check exist, and `spec-critic` has an output contract |
| Decoration | Augmentation | The critique catches what human reviewers of specs would raise |
| Augmentation | Graduation | For one type and size category, the override rate on approved drafts is low, measured on a ledger of real work |

::: notes
The graduation row is the one the advanced exercise looks at, with a prepared ledger. The category is a type and a size, such as small bugs, never the whole lane.
:::

## In the Specification lab

The checkpoint provides the spec template, the deterministic build-ready check and the predicted-versus-actual log.

1. Author `spec-critic`: what it checks, its output contract and when it runs.
2. Fire it on a seeded vague ticket.
3. Author `to-spec`, so `spec-critic` reviews the drafter's output.
4. Compare the two judgements and decide where you would step in.

::: notes
Step 2 only proves the loop works. Step 4 is the point of the lab: you have a drafter and a critic, and you decide where a human still belongs.

Advanced: with a prepared ledger, judge whether small work has earned graduation and edit the graduation policy to match.
:::

## Not built in the Specification lab

- Graduation itself. The advanced exercise edits the policy from a prepared ledger. Nobody's drafts earn it today.
- The Wayfinder map for large work. The instructor demonstrates a resize to large that hands off to a Wayfinder map.
- The `wayfinder` and `grilling` skills. The lane ships them and the lab does not change them.

::: notes
Show the resize-to-large handoff if there is time. It is the one place in the workshop where work is too big for a short spec, and the answer is decision tickets that a human answers.
:::
