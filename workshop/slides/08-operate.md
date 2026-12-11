# Operate

Operate owns one outcome: an incident is found, mitigated, verified as recovered, and fed back to Intake.

::: notes
Operate runs on its own cycle. An alert starts it, not a state label on a work ticket. In the lab you play the trigger, as everywhere else. The lab follows one checkout incident in the order find, diagnose, fix, prevent.
:::

## Operate activities

| Activity | What it does |
| --- | --- |
| Investigation | Links the failing request and exception to the endpoint and the active revision |
| Mitigation and recovery verification | Restores the known-good revision, then runs the same probe that showed the failure |
| Prevention handoff | Files one new ticket with `needs-triage`, the incident evidence and a testable prevention criterion |

::: notes
Recovery is verified with the same probe that showed the failure, so "recovered" rests on a probe result.

The prevention ticket enters Intake like any other ticket. That is where the factory becomes a loop.
:::

## Operate maturity steps

Operate describes each activity's curve in its own words.

| Activity | Baseline | Supervised use |
| --- | --- | --- |
| Investigation | A human traces the alert | The agent gathers request, exception and revision evidence and proposes a diagnosis |
| Mitigation and recovery verification | A human chooses the recovery action | The agent proposes it and executes it after approval, then runs the checkout probe |
| Prevention handoff | A human drafts the follow-up | The agent drafts it with evidence and a testable prevention criterion |

::: notes
The lab works at the supervised column. In the supervised run you approve the rollback before the agent executes it. You supervise mitigation before you delegate it.
:::

## Operate progression criteria

| Activity | Evidence for greater autonomy |
| --- | --- |
| Investigation | Unattended investigation once it reliably identifies the endpoint and active revision, cites evidence and escalates ambiguous cases |
| Mitigation and recovery verification | Automatic rollback for a defined incident class, once rehearsals show it picks the correct service and known-good revision, verifies recovery with the same probe, and escalates when evidence or authority runs out |
| Prevention handoff | Automatic filing after verified recovery, once the ticket reliably carries the incident context, recovery evidence and a criterion Intake can act on, with one follow-up per incident |

::: notes
The grant in the middle row is for an incident class, the Operate equivalent of a category of work.
:::

## In the Operate lab

The checkpoint provides a healthy revision, a known-good recovery target, a prepared revision that throws on one checkout endpoint, a deploy command and a repeatable checkout probe.

1. Configure the incident-response agent with a telemetry reader, a rollback tool, a recovery check and the tracker write action.
2. Play the trigger on the checkout incident. The agent links the failure to the endpoint and the active revision.
3. Approve the proposed rollback. The agent executes it and the probe runs again.
4. The agent files one prevention ticket with `needs-triage` in your tracker.

::: notes
The prevention criterion on that ticket is that the checkout probe must pass before exposure widens on future revisions. Verified recovery is the condition for filing it, and there is one follow-up per incident.

A prepared case exercises escalation: the evidence is inconclusive, rollback is outside policy, or the recovery probe still fails.

Without Azure the lab uses captured telemetry and a runnable local recovery check. With Azure, a walkthrough shows live alert routing and the preventive monitor. Azure SRE Agent is a reference only.
:::

## Not built in the Operate lab

- Unattended investigation.
- Automatic rollback for an incident class.
- Automatic filing of prevention tickets.

::: notes
The instructor demonstration runs Operate under a pre-authorized rollback policy, so participants can see the automatic version. That policy was written for the demonstration and no rehearsal record backs it.
:::
