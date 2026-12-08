# Step 3 — Graduation

A category earns the right to skip confirmation when two things are both true: a human has granted it in [`graduation-policy.json`](graduation-policy.json), and the live ledger is inside the thresholds that same file sets. The workflow can withhold the grant. It cannot give the grant, and it cannot edit the file.

Small bugs are the only route that becomes `agent-ready` with no confirmation, and only when `bug` is actually autonomous. Large and cross-cutting work still goes to a wayfinder. Graduation does not skip the planning pass, and it does not merge anything.

## Goal

Read a calibration report, understand why the shipped policy grants nothing, preview the fixture, and see a demotion send a category back to `confirm` without anyone flipping `graduated` back to false first.

## How calibration is measured

The ledger holds one outcome per human decision. Step 3 scores **the type the agent suggested** (`bug`, `feature`, or `chore`). Grouping by the human's final type would move overrides out of the category and hide them.

One issue, one vote. A later edit replaces the earlier outcome for that issue.

An override is any configured field that disagreed. The shipped list is:

| Field | Counts as an override when |
|---|---|
| `type` | The human's `type:*` label differs from the agent's |
| `size` | The human's `size:*` label differs |
| `bad_outcome` | The issue has `outcome:bad` |

The `override` label is applied whenever the type, the size, or a bad outcome disagrees, so the board shows it. `override_fields` is what decides which of those disagreements move the rate.

The **window** is the last `window` votes in that category (default 30). The **sample gate** requires at least `min_decisions` votes (default 20) before autonomy can turn on. An empty ledger never qualifies, even if you set `min_decisions` to 1 and `graduated` to true.

The **grant** is `categories.<name>.graduated`. A human sets it in a pull request. This workflow never does.

**Demotion** is automatic, and it does not wait for someone to edit the file:

- If the override rate is **above** `max_override_rate` (default 0.15), the category behaves like step 2. A rate **equal** to the threshold stays inside the policy.
- If `bad_outcome_demotes` is true (the default) and any vote in the window has `bad_outcome`, the category is demoted even when the rate is otherwise low. One bad outcome in twenty is 5%, which is under 15%, and it still demotes.

While the grant is still `true` and the window later becomes healthy again, autonomy returns on its own. A bad outcome stays in the window until it ages out of the last N votes. To keep a category demoted for longer, set `graduated` to false. That is the human revoking the grant. The gate's withhold is the immediate safety stop.

**Automatic `agent-ready`** is narrower than a final classification. When a category is autonomous, type and size are final and `needs-triage` comes off. `agent-ready` is added with no confirmation only if the size is listed in `auto_agent_ready_sizes`. The shipped file lists `small` for bugs and lists nothing for features and chores. A human who wants small chores to auto-route adds `"small"` there, in a reviewed pull request.

Size is in the default override list because a model that calls large work "small" is how a coding agent receives the wrong job. If sizing noise is blocking a category whose types are solid, remove `"size"` from `override_fields` on purpose and write down why. The report still shows the rate that remains.

## What the agent does / what the gate decides / what the human owns

| | |
|---|---|
| Agent | Same classification as step 2. |
| Gate | Reads the policy and the live ledger. If the category is autonomous, labels are final and the route runs immediately (including opening a wayfinder for large or cross-cutting work). Otherwise the issue waits for `confirm`. If the policy says granted and the numbers do not, the comment says the gate is withholding autonomy and names the reason. Invalid policy fails the job before the model is called, and the issue still has `needs-triage`. |
| Human | Owns `graduation-policy.json`. Adds `outcome:bad` when a classification caused real harm. Can still override labels; that vote re-enters the window. Priority. |

## The fixture versus the live ledger

[`example-outcomes.json`](example-outcomes.json) is sample data for the local command. The workflow does not read it.

| Category | Votes in the fixture | Overrides | Rate |
|---|---|---|---|
| bug | 20 | 1 type | 5% |
| feature | 20 | 8 size | 40% |
| chore | 5 | 0 | 0% |

With the shipped policy every category is withheld, because `graduated` is false. If you turned the three grants on in memory, bug would pass, feature would fail the rate, and chore would fail the sample size. Check that locally:

```bash
python3 modules/01-intake/scripts/intake.py policy-check
python3 modules/01-intake/scripts/intake.py evaluate-example
```

The command prints `EXAMPLE DATA` at the top. **Actions → Intake calibration report** is the live ledger. Those two numbers are different on purpose. Setting `graduated` to true while the live ledger is empty does not auto-route real issues, because the sample is still zero.

## Before you start

- `INTAKE_STEP` is `3`.
- `LLM_API_KEY` is set.
- You would rather have real step 1 and step 2 outcomes in the ledger before you grant anything. The fixture is not a substitute for that.

## Steps

1. Run `evaluate-example` and the live calibration report. Say out loud which source each number came from.
2. Open a small bug. With the shipped policy the comment should say the category is not graduated, and the issue should wait for `confirm`, the same as step 2.
3. On a branch, set `categories.bug.graduated` to `true` and open another small bug. If your live ledger has fewer than 20 votes, the comment should say there are not enough decisions yet, and `agent-ready` should not appear. Put `graduated` back to `false` before you merge, unless the **live** report is the one that earned it.
4. Add `outcome:bad` to an issue the agent classified as a bug. Run the calibration report again. If bug was granted and that vote is inside the window, the next bug waits for `confirm` and the comment cites a bad outcome. The policy file is unchanged.
5. Change a size label on an issue that step 3 had marked `agent-ready`. The human gate removes `agent-ready` when the size is no longer small, and it records the override.

## Exercises

1. In a scratch copy of the policy (do not merge it), set `min_decisions` to `20` and `graduated` to true for bug, then run `evaluate-example`. Bug in the **fixture** becomes autonomous. Run the live report and confirm the ledger did not. This is the easiest way to see the two sources apart.
2. Remove `"size"` from `override_fields`, run `evaluate-example` again, and watch the feature rate. The eight size disagreements stop counting. Decide as a team whether that edit is honest.
3. Open the pull request that changes the policy and name a human reviewer in the description. [CODEOWNERS](../../../.github/CODEOWNERS) already points at this file. Enforcement waits for the review lane; the habit starts now.

## What you should see

- A decision comment that says either that the category is not graduated, that the sample is too small, that autonomy is withheld (rate or bad outcome), or that autonomy was granted and the policy file was not modified.
- `agent-ready` without `confirm` only for an autonomous category whose size is listed, on a small item that is not cross-cutting.
- A wayfinder opened immediately when an autonomous classification is large or cross-cutting.
- No commit, pull request, or push from these workflows. They only have `contents: read` and `issues: write`.

## Discussion

- Is 20 decisions enough for your team, or do you want a higher bar for bugs that become `agent-ready` on their own?
- One bad outcome outweighs a low override rate in the shipped policy. Would you rather demote only after two, and where is that knob (`bad_outcome_demotes` versus the rate)?
- Who is allowed to set `graduated` to true? What do you do if the agent identity can push to the branch that contains the policy file?
- When a low-risk review tier earns auto-merge later, which of these rules do you copy unchanged?
