# Mitigation and recovery verification

In this activity you approve a rollback and watch the incident-response agent carry it out. The agent restores the known-good revision with the rollback tool, then runs the same checkout probe that showed the failure and attaches the result to the incident. A passing probe, not the agent's word, is what makes the incident recovered.

To work through it, read the next three sections for what mitigation owns and what you are given, then do steps 2 to 4 and steps 8 and 9 of the [Operate lab](../README.md#lab) in order. Every step that runs a script shows the bash command and then the PowerShell 7 command. This page is the lab guide for the Mitigation and recovery verification activity of the [Operate lane](../README.md).

## What this activity owns

Mitigation owns the recovery action and the evidence that it worked. "Recovered" is the result of the checkout probe after the rollback, not a claim. The probe is the request that showed the failure: a basket with two products sent to `POST /api/orders/draft`.

The activity restores only a revision the checkpoint has, and only the one the diagnosis check recorded. It does not choose another recovery action when the first one fails. It escalates.

## State labels

Mitigation starts on `rollback-approved`. A person sets it by replacing `rollback-proposed`, which the diagnosis check set. Recovery verification starts on `rolled-back`.

| Command | Starts on | Success | Failure |
| --- | --- | --- | --- |
| Rollback tool | `rollback-approved` | `rolled-back`, and the `active-revision` field names the restored revision | `escalate to human` when the revision is unknown or its deploy fails |
| Recovery check | `rolled-back` | `recovered`, and the `recovery` field is `passed` | `escalate to human`, and the `recovery` field is `failed`, when the probe still fails |

Both commands refuse an incident that is not on their starting label, exit 2 and change nothing. Without `rollback-approved` the rollback tool prints a line that starts with `REFUSED`.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [checks/checkout-probe.sh](checks/checkout-probe.sh) | The checkout probe. It prints `PASS` or `FAIL` with the status and the response, and exits 0 or 1. |
| [checks/rollback.sh](checks/rollback.sh) | The rollback tool. It deploys the incident's known-good revision with [../revisions/deploy-revision.sh](../revisions/deploy-revision.sh). |
| [checks/rollback-azure.sh](checks/rollback-azure.sh) | The Azure rollback tool, for the Azure walkthrough. It sends all traffic of `ordering-api` back to the known-good revision with `workshop/azure/checkout-revision.sh deploy`, after the same approval. |
| [checks/recovery-check.sh](checks/recovery-check.sh) | The recovery check. It runs the probe once and records the result on the incident. With `ORDERING_API_URL` set to the Azure address it checks Azure. |
| [tests/](tests/) | The tests of the four commands, with stand-ins for `aspire` and `curl` in `tests/stubs/` and for `az` in `workshop/azure/tests/stubs/` |

Each script in `checks/` has a PowerShell 7 version beside it, `<name>.ps1`, which takes the same arguments and prints the same lines. Run it with `pwsh` in place of `bash`.

The revisions and the deploy command are shared by the lane and described in the [lane README](../README.md#the-revisions).

## Maturity steps

Operate describes its curves in its own words.

### Baseline: a human chooses the recovery action

A person reads the diagnosis, picks the revision, runs `deploy-revision.sh` and then the probe, and writes the result on the incident.

Progression criteria: the team has a written recovery procedure for the incident class: which revision counts as known-good and which probe proves recovery.

### Supervised: the agent executes after approval

The agent proposes the rollback through the diagnosis. A person approves it by relabelling the incident to `rollback-approved`. The agent then runs the rollback tool and the recovery check. This is the step the lab builds.

Progression criteria: rehearsals show the agent restores the correct service and known-good revision, verifies recovery with the same probe, and escalates when the evidence or its authority runs out instead of trying something else.

### Automatic rollback for an incident class

A human authorizes automatic rollback for a defined incident class, such as a 5xx on the checkout endpoint right after a revision change. For that class, the diagnosis check's proposal goes straight to the rollback tool with no approval step. The recovery check still decides whether the incident is recovered.

Progression criteria: this is the last step. The grant is withdrawn when an automatic rollback restores the wrong revision or a failed recovery does not escalate.

## Lab

The lab for this activity is steps 2 to 4 and steps 8 and 9 of the [Operate lab](../README.md#lab): see the probe pass and fail, approve the rollback, and let the agent run it and the recovery check.

## Extra work

- Make the recovery check fail. After step 9, deploy `checkout-3` again with `deploy-revision.sh`, set the incident back to `rolled-back` and run the recovery check. Read the escalation record it writes.
- Add a rollback policy: a file that lists the revisions the rollback tool may restore. Make `rollback.sh` escalate for a revision outside it, and add a case to `tests/mitigation-test.sh`.
- Give the probe a second request, one product, and decide whether recovery needs both to pass.

## Optional

- With the Azure lane on, the [Azure walkthrough](../README.md#azure-walkthrough) restores the known-good revision by moving traffic between two Azure Container Apps revisions with `rollback-azure.sh`, and runs the same probe against the public endpoint.
