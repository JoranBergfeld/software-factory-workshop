# Release control

This is the lab guide for the Release control activity of the [Deploy lane](../README.md). It is part of the optional Azure walkthrough, and the lane README has the walkthrough's numbered steps. Without Azure, follow the lane's [guided checkpoint](../README.md#guided-checkpoint).

Steps 1 to 3 of the [lab](#lab) need no Azure, so you can start them at any time. Read [what this activity owns](#what-this-activity-owns) first for the rules the sample policy applies. Each step that runs a script shows the bash command first and the PowerShell 7 command after it.

## What this activity owns

Release control decides how much exposure a deployed revision gets and applies the decision: widen, hold or roll back. It decides from the evidence that [rollout verification](../rollout-verification/README.md) collects, and nothing else.

The release policy turns one evidence file into one decision. It is deterministic: the same evidence always gives the same decision, so it can be tested with recorded evidence. The sample policy's rules, in the order it applies them:

| Evidence | Decision |
| --- | --- |
| No file, or not JSON | Hold |
| Collected for another revision | Hold, and the evidence is rejected |
| No probe result | Hold |
| A probe run failed | Roll back |
| Fewer probe runs than `--min-probes` (default 10) | Hold |
| No request count from Azure Monitor | Hold |
| Fewer requests than `--min-requests` (default 10) | Hold |
| More 5xx than `--max-5xx-percent` of the requests (default 1) | Roll back |
| Anything else | Widen |

Missing or inconclusive evidence holds the current exposure. A hold changes nothing in Azure, so it is the outcome when the policy cannot tell.

## State labels

Release control works on a ticket on `ready-for-deploy`. The rollout ends in one of four ways:

| Outcome | The ticket |
| --- | --- |
| Every step widened | `ready-for-deploy` is removed and the ticket is closed, with a comment that gives the final exposure, the decision at each step and the evidence at the last step. |
| Rolled back | Stays open on `ready-for-deploy`, with a comment that records the decision, who authorized the rollback, the outcome and the evidence. |
| Held | Stays open on `ready-for-deploy`, with a comment that says why. Running the rollout again goes on from the current exposure. |
| A traffic change or rollback still failed after Deploy's retry limit, 1 in `workshop/escalation/limits.yml` | `escalate to human` replaces `ready-for-deploy`, with the record the [escalation contract](../../escalation/README.md) describes: what happened, what was tried and the decision needed. A person resumes the rollout by replacing `escalate to human` with `ready-for-deploy`. |

The Markdown tracker records a closed ticket as `state: closed` in its front matter. `bash workshop/tracker/tracker.sh state <number>` or `pwsh workshop/tracker/tracker.ps1 state <number>` prints it.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| `samples/release-policy.sh`, `samples/release-policy.ps1` | A working release policy, with the rules above, in bash and in PowerShell. |
| `samples/rollout.sh`, `samples/rollout.ps1` | A working rollout command, in bash and in PowerShell. It takes one ticket's revision through the traffic steps (default 10, 50, 100), collects evidence after each change, asks the release policy, applies the decision and records the outcome on the ticket. |
| `tests/release-policy-test.sh` | Tests of both versions of the policy with the recorded evidence in `tests/recorded/`: healthy, failing, missing, inconclusive and another revision's. |
| `tests/rollout-test.sh` | Tests of both versions of the rollout command and the ticket it leaves, with stand-ins for `az`, `dotnet` and `curl`. They also check that the two recorded runs still match. |
| `tests/recorded/healthy-run.txt`, `tests/recorded/failing-run.txt` | The two walkthrough runs, recorded against the stand-ins, for the guided checkpoint. |

## Maturity steps

Release control describes its curve in its own words. Rollback and widening are two separate grants, and a team can give the first without the second.

### Baseline: a developer approves each proposed traffic change

The rollout command proposes every traffic change, a widening or a rollback, and waits for the developer to type `y`. Anything else holds the current exposure. The agent can propose the change and does not apply it.

Progression criteria: a human can authorize automatic rollback after successful rehearsal. A rehearsal deploys a failing revision on purpose, as step 6 of the walkthrough does, and the rollout must propose the rollback, restore the revision that served before, and record the outcome on the ticket.

### Automatic rollback

A human grants automatic rollback: `--auto rollback`. A rollback the policy decides is applied with no one asked, and the ticket comment says it was applied under the standing grant. Every widening still waits for approval.

Progression criteria: automatic widening is authorized separately after reliable release decisions in healthy and degraded rollouts. Over a series of rollouts, the developer approved every widening the policy proposed and would have made no other decision.

### Automatic widening

A human grants automatic widening too: `--auto widen,rollback`. The rollout runs from the first step to closing the ticket with no one asked, and people see the ticket when it is held, rolled back or escalated. Missing or inconclusive evidence still holds.

Progression criteria: this is the last step. The grant is withdrawn when a widened revision turns out to have been failing.

## Lab

These steps are step 4 of the lane's walkthrough, for this activity's part. Steps 1 to 3 need no Azure.

1. Run the sample policy on the recorded evidence:

   ```bash
   policy=workshop/deploy/release-control/samples/release-policy.sh
   recorded=workshop/deploy/release-control/tests/recorded
   bash $policy --revision ordering-api--note $recorded/healthy.json; echo $?
   bash $policy --revision ordering-api--estimate $recorded/failing.json; echo $?
   bash $policy --revision ordering-api--note $recorded/no-metrics.json; echo $?
   ```

   ```powershell
   $policy = 'workshop/deploy/release-control/samples/release-policy.ps1'
   $recorded = 'workshop/deploy/release-control/tests/recorded'
   pwsh $policy --revision ordering-api--note $recorded/healthy.json; $LASTEXITCODE
   pwsh $policy --revision ordering-api--estimate $recorded/failing.json; $LASTEXITCODE
   pwsh $policy --revision ordering-api--note $recorded/no-metrics.json; $LASTEXITCODE
   ```

   You see `WIDEN` with exit code 0, `ROLL BACK` with 2 and `HOLD` with 1.

2. With Copilot, build your own release policy as a Bash script that reads one evidence file with `jq`, or as a PowerShell 7 script that reads it with `ConvertFrom-Json`. Give Copilot the evidence format from the [rollout verification guide](../rollout-verification/README.md#what-this-activity-owns) and the three outcomes with their exit codes, and tell it that missing, inconclusive or another revision's evidence must hold. Decide your own limits. Put it in `workshop/deploy/release-control/` under a name of your choice.

3. Run your policy on every file in `tests/recorded/`, for the revision each one names and for another revision. Compare its decisions with the sample's. Where they differ, decide which one you want.

4. With Copilot, build the rollout command around the three parts: the deployment script's `traffic` and `rollback` commands, your evidence collector and your policy. It must propose each traffic change and wait for approval, and it must change the ticket as the table under [State labels](#state-labels) says, through `workshop/tracker/tracker.sh` or `workshop/tracker/tracker.ps1`. Compare it with `samples/rollout.sh` or `samples/rollout.ps1`.

5. Go on with step 5 of the walkthrough.

## Extra work

- Run the rollout for the second ticket with `--auto rollback`. The rollback is applied without asking, and the comment on the ticket says so. That is the second maturity step.
- Run the tests with `bash workshop/deploy/release-control/tests/release-policy-test.sh` (add `WORKSHOP_SHELL=pwsh` in front to test the PowerShell version) and write the same tests for your policy.
- Make the hold limited: after a set number of holds in a row on one ticket, escalate instead of holding again.

## Optional

- Run the rollout for a new healthy revision with `--auto widen,rollback` and `--steps 25,100`. Ask yourself what evidence your team would want before granting that outside the workshop.
- Turn the rollout command into a Copilot custom agent that runs it on request and reports the last line. Decide what it may do when the command holds or escalates.
