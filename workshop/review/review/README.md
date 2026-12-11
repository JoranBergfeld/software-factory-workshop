# Review

You play the trigger on a clean change: the checks runner runs its tests, you approve it, and the merge gate merges it and moves the ticket to `ready-for-deploy`. You write the merge-gate policy that the gate applies. The [candidate](../README.md#the-candidate) is the change under review: the branch `candidate/<n>` for ticket `<n>`.

## What this activity owns

Review decides whether a candidate merges into `main`. It joins two kinds of evidence:

- deterministic checks, which the checks runner runs on the candidate's revision and writes to the ticket
- a person's approval of that revision

The merge gate merges a candidate when every check the runner ran passed, every check the policy requires ran, and as many people as the policy asks have approved the revision. A merge sets `ready-for-deploy`. A failed check sends the ticket back to `ready-for-build` with the findings.

No approval and no policy setting merges a candidate with a failed check. The policy can add requirements to a merge and cannot remove one. The gate is written so that this holds whatever the policy file contains.

## State labels

Review starts on `ready-for-review`. Build sets it when it hands over a candidate.

| Outcome | Labels the ticket ends with | Comments added |
| --- | --- | --- |
| Checks passed, policy met | `ready-for-deploy`, which replaces `ready-for-review` | provenance |
| A check failed | `ready-for-build`, which replaces `ready-for-review` | the findings with the check's output, provenance |
| A check failed, and the ticket has come back from Review as many times as the round limit | `escalate to human`, which replaces `ready-for-review` | the escalation record, provenance |
| Checks not run on the current revision, a required check missing, or approvals missing | no change | none |

The checks runner adds one comment per run and changes no label. The other labels on the ticket, such as `type:bug`, stay.

The round limit is the `review` entry in [limits.yml](../../escalation/limits.yml), 3 in the checkpoint: Review may send a ticket back to Build three times, and the fourth failure escalates. The escalation record says what happened, what was tried and the decision needed. A person resumes by replacing `escalate to human` with `ready-for-review`, and the round count starts again. The [escalation contract](../../escalation/README.md) is the same in every lane.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [../candidate.sh](../candidate.sh) | Shows and creates candidates |
| [checks/run-checks.sh](checks/run-checks.sh) | The checks runner. It stands in for a hosted CI run. |
| [checks/required/tests.sh](checks/required/tests.sh) | The one check the runner has: the Catalog functional tests |
| [checks/merge-gate.sh](checks/merge-gate.sh) | The merge gate |
| [checks/approve.sh](checks/approve.sh) | Records your approval of a candidate's revision on the ticket |
| [checks/merge-policy.yml](checks/merge-policy.yml) | The merge-gate policy you write. It starts empty. |
| [samples/merge-policy.yml](samples/merge-policy.yml) | A complete merge-gate policy, to compare yours with |
| [seed/clean-change.md](seed/clean-change.md) | The ticket of the clean seeded change: Catalog API answers 500 for a negative page index |
| [seed/clean-change.patch](seed/clean-change.patch) | The clean change: a 400 for a negative page index in `src/Catalog.API`, with a functional test |
| [tests/review-test.sh](tests/review-test.sh) | The test of the runner and the gate. It uses a throwaway repository and runs no dotnet. |

### The checks runner

`bash workshop/review/review/checks/run-checks.sh <n>` runs on a ticket that carries `ready-for-review` and not `escalate to human`, and that has a candidate. It checks out the candidate's revision in a temporary folder and runs every script in `checks/required/` there, in name order. A check passes when its script exits 0. Every check in the folder is required.

It adds a comment from `checks-runner` with a fenced `checks` block, and the last 40 lines of output of each failed check after it:

````
```checks
candidate: candidate/5
revision: 3f1c2a9...
base: 1481e99...
check tests: passed
at: 2026-12-11T09:00:00Z
```
````

It exits 0 when every check passed, 1 when one failed, and 2 when it ran nothing.

`checks/required/tests.sh` runs `dotnet test --project tests/Catalog.FunctionalTests/Catalog.FunctionalTests.csproj`. The Catalog functional tests start PostgreSQL in a container, so Docker must be running. `REVIEW_TESTS_COMMAND` replaces the command.

### The merge-gate policy

The policy has two rules, one per line:

| Rule | What it says |
| --- | --- |
| `required-checks: tests` | The checks that must have run on the revision and passed. A required check that did not run holds the merge. Checks not named here must pass too. |
| `approvals: 1` | How many people must approve the revision. It must be 1 or more. |

`checks/merge-policy.yml` is the policy the gate reads. It ships with comments only, and the gate exits 2 on it and changes nothing until you write the rules in it in step 4 of the lab. `samples/merge-policy.yml` is a complete policy. The gate reads it only when you name it with `--policy`.

The gate refuses a policy with any other rule, such as `waive: tests`, and changes nothing. A person owns the policy file. An agent reads it and does not edit it.

### The merge gate

`bash workshop/review/review/checks/merge-gate.sh <n>` decides on the ticket's last checks-runner comment and on the approvals of the candidate's current revision. `--policy <file>` names another policy file.

| Exit code | Meaning |
| --- | --- |
| 0 | Merged into `main`, and the ticket is on `ready-for-deploy` |
| 1 | Returned to `ready-for-build` with findings, or escalated |
| 2 | Nothing changed: a wrong command, a ticket not eligible for review, no candidate, or a policy the gate cannot use |
| 3 | Held, and nothing changed: the checks have not run on the current revision, a required check did not run, or approvals are missing. The gate prints which. |

It merges in the folder where `main` is checked out, or in a temporary checkout of `main` when no folder has it. Every decision leaves a provenance comment from `merge-gate` with the decision, the candidate and revision, the check results, the approvers, the SHA-256 digest of the policy, the round, the labels before and after and, on a merge, the merge commit.

### Approval

`bash workshop/review/review/checks/approve.sh <n> <your name>` adds a comment from you that approves the candidate's current revision by its commit. A new commit on the candidate needs a new approval.

## Maturity steps

The override rate is the share of agent findings that the human reviewer dismisses. An escaped problem is a merged change that is later reverted or causes an incident.

### 0. Baseline

A human reviews the change and approves it. The checks runner runs the tests, and the gate merges only when they pass and the human has approved. No agent reviews.

Progression criteria: the developer acts on agent findings and does not dismiss them as noise.

### 1. Decoration

The developer runs their own review agent on the change before setting `ready-for-review`, and a human still reviews. This self-review has no exercise of its own.

Progression criteria: the agent already catches the findings human reviewers raise.

### 2. Augmentation

A review agent reviews every candidate when `ready-for-review` is set, next to the checks. A human reads its findings and approves.

Progression criteria: the override rate is low, and few problems escape for a risk level.

### 3. Graduation

A human-owned policy merges a graduated category of change without human approval. Failed checks still hold the merge.

Progression criteria: graduation is the last step. An escaped problem demotes the category.

## Lab

Run every command from the repository root in the dev container, on `main` with your work committed. Docker must be running for the tests. This lab works at the baseline step: the checks runner runs the tests, and you approve.

1. Load the clean change's ticket and hand it to Review as Build would.

   ```bash
   bash workshop/tracker/tracker.sh import workshop/review/review/seed/clean-change.md
   ```

   It prints the ticket's number. The commands below use `5`. Use your number. Set the label Build would set:

   ```bash
   bash workshop/tracker/tracker.sh set-labels 5 ready-for-review
   ```

   You should see `bash workshop/tracker/tracker.sh list` show the ticket on `ready-for-review`. The ticket skips Intake: the seed stands in for Build's work.

2. Create the candidate from the seeded change.

   ```bash
   bash workshop/review/candidate.sh create 5 workshop/review/review/seed/clean-change.patch
   bash workshop/review/candidate.sh show 5
   ```

   You should see `created candidate/5 at <commit>`, then the branch, revision and base. `git log --oneline main..candidate/5` shows one commit, `Ticket 5: Catalog API returns 500 for a negative page index`. Your working tree is unchanged.

3. Play the trigger: run the checks runner.

   ```bash
   bash workshop/review/review/checks/run-checks.sh 5
   ```

   You should see the test run take a few minutes and end with `ticket 5, candidate/5 at <commit>: tests: passed`. `bash workshop/tracker/tracker.sh show 5` ends with a comment from `checks-runner` with `check tests: passed`. The label is still `ready-for-review`.

4. Run the merge gate on the empty policy, then write the policy.

   ```bash
   bash workshop/review/review/checks/merge-gate.sh 5; echo "exit code $?"
   ```

   You should see that the policy `checks/merge-policy.yml` has no rules, and `exit code 2`. Open `workshop/review/review/checks/merge-policy.yml` and write the two rules under its comments: which checks are required, and how many approvals a merge needs. Compare it with `workshop/review/review/samples/merge-policy.yml` when you are done.

5. Run the gate again.

   ```bash
   bash workshop/review/review/checks/merge-gate.sh 5; echo "exit code $?"
   ```

   You should see `held on ready-for-review: every check passed, and the gate is waiting for 1 approval` and `exit code 3`. Nothing on the ticket changed.

6. See a failed check hold the merge, even with an approval. Approve the candidate, then rerun the checks with a test command that fails, as a broken test would.

   ```bash
   bash workshop/review/review/checks/approve.sh 5 "$(git config user.name)"
   REVIEW_TESTS_COMMAND=false bash workshop/review/review/checks/run-checks.sh 5
   bash workshop/review/review/checks/merge-gate.sh 5; echo "exit code $?"
   ```

   You should see `tests: failed`, then `ticket 5: ready-for-review -> ready-for-build (round 1 of 3)` and `exit code 1`. The ticket has a comment from `merge-gate` that starts `Returned to Build by the merge gate` and lists the failed check with its output. `git log --oneline -1 main` shows that nothing merged.

7. Try to waive the failed check. Set `ready-for-review` again as Build would, delete `tests` from `required-checks` in your policy, and run the gate on the same failed results.

   ```bash
   bash workshop/tracker/tracker.sh set-labels 5 ready-for-review
   bash workshop/review/review/checks/merge-gate.sh 5; echo "exit code $?"
   ```

   You should see `ready-for-review -> ready-for-build (round 2 of 3)` again: every check the runner ran must pass, whatever the policy names. Put `tests` back in your policy. A line such as `waive: tests` makes the gate refuse the policy and change nothing.

8. Hand the candidate back, run the real checks and let the gate merge.

   ```bash
   bash workshop/tracker/tracker.sh set-labels 5 ready-for-review
   bash workshop/review/review/checks/run-checks.sh 5
   bash workshop/review/review/checks/merge-gate.sh 5
   ```

   You should see `tests: passed`, then `ticket 5: ready-for-review -> ready-for-deploy (merged candidate/5 at <commit> into main as <commit>)`. Your approval from step 6 still counts, because the revision has not changed. `git log --oneline -2 main` shows the merge commit, and the ticket ends with a provenance block with `decision: ready-for-deploy`. Deploy starts on that label.

## Extra work

- Reach the round limit. Use a second seeded ticket and a candidate whose test command always fails, and run the runner and the gate four times, setting `ready-for-review` before each run. You should see the fourth run set `escalate to human` with the three-part record. Resume it by replacing `escalate to human` with `ready-for-review`.
- Set `approvals: 2` and see the gate wait for a second person.
- Add a second check to `checks/required/`, for example one that runs `dotnet build` on the solution, and name it in `required-checks`.

## Optional

- Commit a change to `candidate/5` after you approve it, and see the gate hold until the checks run again and someone approves the new revision.
- Read the provenance blocks on the ticket and match the `policy:` digest with `sha256sum workshop/review/review/checks/merge-policy.yml`.
