# Graduation

An agent earns autonomy in a lane for a category of work. A human grants it, and measured evidence backs it.

::: notes
Graduation is always scoped. Nobody graduates "the agent" or "the lane". What graduates is one activity for one category, and the category is different in every lane. The next slides go lane by lane, each with its own example of what a human delegates and on what evidence.
:::

## Graduation in Specification

- The human delegates drafting for one type and size category, for example small bugs.
- A `to-spec` draft in that category is build-ready without waiting for approval.
- The evidence is the override rate on drafts in that category and predicted versus actual size, from the ledger.
- Wayfinder maps never graduate.

::: notes
This is the category the advanced Specification exercise works with. Given a prepared ledger, the question is whether small work has earned it. The answer is in the numbers on the ledger. One good draft today says nothing about it.
:::

## Graduation in Review

- The human delegates merging by the risk of the diff.
- A human-owned policy merges a change in a graduated category, within its risk, without human approval.
- Changes to risk paths (auth, payments, migrations) count as high risk and never auto-merge.
- The evidence is a low override rate and few escaped problems for that risk. One escaped problem demotes the category.

::: notes
Review keys graduation on the diff, not on the ticket. Two tickets of the same type can produce diffs of very different risk.

No policy can merge past a failed required check. Graduation changes who approves. It does not change what must be green.
:::

## Graduation in Deploy

- The human grants rollback and widening separately.
- Automatic rollback follows a successful rehearsal.
- Automatic widening follows reliable release decisions in both healthy and degraded rollouts.
- Missing or inconclusive evidence holds the current exposure, whatever has been granted.

::: notes
Rollback and widening carry different risk, so they are two grants. A team can let the agent roll back on its own for months before it lets the agent widen traffic.
:::

## Graduation in the other lanes

| Lane | What a human would delegate | On what evidence |
| --- | --- | --- |
| Intake | Routing for a category of tickets, with no human reading it | The returned-as-unclear rate, the type change rate and the size override rate |
| Build | Automatic triggering for an eligible category of work | Supervised runs that respect the limits, escalate when they should and rarely need an override |
| Operate | Automatic rollback for a defined incident class | Rehearsals that pick the right service and revision and verify recovery with the same probe |

::: notes
Intake does not demonstrate graduation in its lab. Build and Operate describe their curves in their own words, and the last step of each is a grant for a category or an incident class.
:::

## A workshop run is not evidence

A workshop run does not produce the evidence graduation needs.

- Today's runs are a handful of seeded tickets and changes.
- The instructor demonstration runs every activity at its highest maturity step, under a policy written for the demonstration.
- Graduation needs override rates and escaped problems measured on real work, over time.

::: notes
Say this plainly before people leave. A demo that worked once has earned nothing. The workshop shows what graduation looks like and what evidence it would need.

How progression criteria are measured belongs to a later metrics segment.
:::
