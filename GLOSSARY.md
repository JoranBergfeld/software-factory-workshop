# Software Factory Workshop

A hands-on workshop where a developer with GitHub Copilot builds a software factory: an agent-assisted path through every stage of the SDLC, regardless of which tracker or git provider they use.

## Language

**Software factory**:
The end-to-end, agent-assisted SDLC a team runs, from intake of work to operating it in production.
_Avoid_: Pipeline, platform, dark factory

**Lane**:
A part of the software factory defined by the outcome it owns, not when its activities happen. The workshop has seven lanes: intake, specification, build, test, review, deploy, and operate.
_Avoid_: Module, phase, stage

**Activity**:
One unit of work within a lane, such as triage, classification or review, done by a human or an agent, with its own maturity curve. It combines deterministic and probabilistic checks as guardrails. It starts on a state label, and several activities can start on the same one.
_Avoid_: Step, task, job

**Deployment**:
Putting an accepted revision into its target environment so it can be verified and released.

**Rollout verification**:
Collecting and evaluating health evidence for a deployed revision while Deploy owns the rollout.

**Release control**:
Deciding and applying how much exposure a deployed revision gets, including whether to widen exposure, hold, or roll back.

**Workshop setup**:
The one-time step where a participant chooses their tracker, git remote and optional lanes. Later exercises reuse those choices without asking again.
_Avoid_: Onboarding, Step 0 (informal alias only)

**Preflight**:
The deterministic checks that prove a participant's environment can run the exercises. It runs before the workshop and again at its start, and needs no model.
_Avoid_: Smoke test, health check

**Deterministic check**:
A mechanical pass/fail check within an activity, such as tests, coverage or a security scan, whose result is the same whoever wrote the change.
_Avoid_: Activity, gate

**Probabilistic check**:
An agent's judgment within an activity, such as a code review, guarded by the activity's deterministic checks.
_Avoid_: Activity, AI check

**State label**:
A label on a ticket that marks where it is in the software factory and signals that the next activity can start.
_Avoid_: Status, stage label

**Maturity curve**:
The ordered progression of maturity steps an activity moves through, from fully human to earned agent autonomy.
_Avoid_: Roadmap, levels

**Maturity step**:
One numbered level of agent involvement within an activity's maturity curve (e.g. baseline, decoration, augmentation, graduation).
_Avoid_: Stage, phase, tier

**Graduation**:
An agent earning autonomy in a lane for a category of work (a type and size, such as small bugs), granted by a human and gated on its measured override rate.
_Avoid_: Promotion, auto-approval

**Progression criteria**:
The evidence that justifies an activity's progression from one maturity step to the next.
_Avoid_: Level-up, promotion criteria

**Size**:
The provisional estimate of a ticket's effort (small, medium, or large), set at intake and revisable in specification.
_Avoid_: Tier, estimate class, effort

**Size override**:
A human replacing a ticket's predicted size after the fact; it counts against the classification's calibration.
_Avoid_: Correction

**Short spec**:
The specification for medium work, written in its ticket: the outcome, boundaries, and acceptance criteria.
_Avoid_: Design doc, PRD

**Wayfinder map**:
The decision map for large or cross-cutting work, whose decision tickets a human answers before anyone builds it.
_Avoid_: Epic, roadmap
