---
pagetitle: Building a software factory
---

# Building a software factory

A workshop for developers who already use GitHub Copilot.

You build the machinery around an agent, lane by lane, on a pinned copy of eShop.

::: notes
Welcome. Everyone here can already ask Copilot to finish a ticket. Today is about what sits around that request: what the agent needs to know, what it may touch, which checks guard it, how one activity hands work to the next, and what evidence would justify giving it more autonomy.

Preflight runs again in the first ten minutes. Anyone whose preflight fails moves to Codespaces and does not debug on the day.
:::

## A software factory

The end-to-end, agent-assisted SDLC a team runs, from intake of work to operating it in production.

- It works with the tracker you have: local Markdown files, GitHub Issues, Azure DevOps or Jira.
- It works with any git remote, or none.
- The core runs with Copilot, a local checkout, local git and a Markdown tracker.

::: notes
This is the glossary's definition, and we use the glossary's words all day. Hosted trackers, hosted review and Azure are choices you made once in workshop setup. Nothing in the core needs a hosted account beyond Copilot itself.

Copilot uses whatever model your plan gives you. The workshop names no model and asks for no model API key.
:::

## Seven lanes

| Lane | The outcome it owns |
| --- | --- |
| Intake | A new ticket has a type, a size and a route |
| Specification | The work is described well enough to build |
| Build | A runnable candidate with its tests |
| Test | Verification beyond the unit under change |
| Review | A decision to merge or return the change |
| Deploy | The accepted revision is running and its exposure is decided |
| Operate | Incidents are found, mitigated and fed back to Intake |

::: notes
A lane is defined by the outcome it owns, not by when its activities happen. That matters for Operate: it runs on its own cycle, started by an alert, and its output is a new ticket for Intake.

This first iteration teaches six of the seven lanes hands-on. Test has no lab of its own, and we come back to why near the end.
:::

## Activities

An activity is one unit of work within a lane, done by a human or an agent.

- Each activity has its own maturity curve: the maturity steps from fully human to earned agent autonomy.
- Each activity combines deterministic checks with an agent's judgement, its probabilistic check.
- Each activity starts on a state label. Several activities can start on the same label.

Intake has two activities, triage and classification. Deploy has three.

::: notes
The unit of maturity is the activity, not the lane. Triage and classification sit in the same lane and mature at different speeds.

A deterministic check gives the same result whoever wrote the change: tests, coverage, a schema check, a security scan. A probabilistic check is an agent's judgement, and the deterministic checks of its activity guard it.
:::

## State labels are the handoff

| State label | Starts or means |
| --- | --- |
| `needs-triage` | Triage |
| `needs-info` | Waits on the reporter |
| `ready-for-classification` | Classification |
| `size:small`, `size:medium`, `size:large` | Records the size. Not a trigger. |
| `ready-for-spec` | Specification |
| `ready-for-build` | Implementation |
| `ready-for-review` | Review |
| `ready-for-deploy` | Deployment |
| `escalate to human` | Pauses the work until a person relabels it |

::: notes
State labels are the only handoff between activities. They mean the same thing whether your tracker stores them as labels, tags or a field. The workshop never depends on a tracker's own workflow states or board columns.

A successful rollout closes the work ticket. Operate's follow-up is a new ticket that starts on needs-triage.
:::

## You build the machinery

- In each lane you build and progress its agents, skills, checks and policies.
- Then you play the trigger: when a state label appears, you run the next activity by hand.
- You do not do the lane's work by hand. A sample ticket passing through only proves the loop works.

A real trigger can later replace you, and nothing else has to change.

::: notes
This is the one rule for every lab. If you catch yourself writing the spec, the code or the review comment yourself, stop and ask what your agent or check is missing.

Playing the trigger is the only manual part. In the instructor demonstration, GitHub Actions and headless Copilot CLI fire on the same labels, which shows that the label contract survives the swap.

There is no assessment, no completion threshold and no required number of activities. Every lab leaves extra work for whoever finishes early.
:::
