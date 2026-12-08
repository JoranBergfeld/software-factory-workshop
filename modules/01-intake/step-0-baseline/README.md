# Step 0 — Baseline

No agents. A human classifies and sizes every issue. A workflow files the queue and reminds you when something sits in it. This is the "before" picture, and it is the clock you will compare later steps against.

## Goal

Leave the lab with a working intake queue, a shared label language, and a number for time-to-triage that does not depend on a model.

## Concepts

- An issue form structures the report. Picking "Bug report" is a hint. The `type:*` label is the decision, and a human applies it.
- `needs-triage` means "a human still owes that decision."
- CODEOWNERS names the rotation. GitHub will not enforce it until a ruleset requires a code owner review. Until the review lane, you follow the file by hand.
- The stale reminder is deterministic. It does not read the issue and decide it is important. It only notices age.

## What the agent does / what the gate decides / what the human owns

| | |
|---|---|
| Agent | Nothing. There is no model call. |
| Gate | On a new issue, add `needs-triage`. On weekday mornings (08:15 UTC), comment on issues that have carried that label for at least `stale_days` (3 by default), and do not comment again until `reminder_gap_days` (3) have passed. |
| Human | Apply one `type:*` label and one `size:*` label. Remove `needs-triage` when that is done. Decide priority, and whether to do the work at all. |

The baseline workflow runs while `INTAKE_STEP` is unset or `0`. Issues opened by `github-actions[bot]` (decision maps, the ledger) are skipped, so the queue stays human work. That login list is `agent_logins` in [`intake.json`](../config/intake.json).

## Before you start

- Actions is enabled on the repository.
- You can open issues and run workflows.
- You have not set `INTAKE_STEP`, or you have set it to `0`.

## Steps

1. Replace the `@YOUR-ORG/...` owners in [`.github/CODEOWNERS`](../../../.github/CODEOWNERS) with people or teams who actually exist, in a pull request. Until you do, treat the file as documentation of the rotation.
2. Open **Actions → Intake 00 - baseline report → Run workflow**. The first run creates the labels from [`labels.json`](../config/labels.json). The report will say the queue is empty. Read the job summary.
3. Open three issues, one from each form: [bug](../../../.github/ISSUE_TEMPLATE/bug_report.yml), [feature](../../../.github/ISSUE_TEMPLATE/feature_request.yml), and [chore](../../../.github/ISSUE_TEMPLATE/chore.yml). Blank issues stay available for later labs.
4. Wait for `needs-triage` on each issue. The [baseline workflow](../../../.github/workflows/intake-00-baseline.yml) adds it. The form does not.
5. On each issue, add the matching `type:*` label and a `size:*` label yourself. Then remove `needs-triage`. Write down the rough minutes from open to that moment. That is your manual time-to-triage.
6. Run **Intake 00 - baseline report** again. It now has completed items. Time-to-triage in the report is the median hours from creation to the first `type:*` label on the timeline, for up to 20 recent triaged issues.
7. Read the [stale workflow](../../../.github/workflows/intake-00-stale.yml). It runs on weekday mornings. You can also run it by hand. It will only comment when an open `needs-triage` issue is old enough, and a second run the same day stays quiet because of the reminder gap.

## Exercises

1. File a bug, leave it in `needs-triage`, and run the stale workflow once. With the default of 3 days you should see no reminder. On a branch, set `stale_days` to `0` in `intake.json`, run the workflow, confirm a single reminder comment, run it again and confirm it does not double-post, then set `stale_days` back to `3`.
2. Change a label color in the GitHub UI, then run the baseline report again. Colors and descriptions in `labels.json` are written back. A label you invent in the UI and never add to that file is left alone; delete it yourself if you do not want it.
3. Note two baseline numbers you will want later: median time-to-triage, and how often the type you eventually wanted matched the form you picked. Label accuracy against an agent does not exist yet. That comparison starts in step 1.

## What you should see

- New human issues carry `needs-triage` within a minute.
- The report lists the open queue, the oldest age, how many are missing a type or a size, and the median hours to the first type label.
- A reminder comment contains `Requested-By: intake-baseline` and an HTML marker so the next run can see it.

## Discussion

- When is an issue triaged on your team: type only, type and size, or type, size, and a priority?
- Who is on rotation this week, and what happens when CODEOWNERS is not enforced yet?
- Which of these labels would you rename before you invited the rest of the team? Change `labels.json` in a pull request rather than clicking labels one by one.
