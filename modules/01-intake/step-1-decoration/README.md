# Step 1 — Decoration

The agent adds information and decides nothing. On a new issue it suggests a type, a heuristic size, and a one-sentence rationale. You still apply `type:*` and `size:*`. The point of the lab is the log: suggestion versus what a human finally did, so you can measure agreement before you let the agent touch the real labels.

## Goal

Run the suggester on a handful of issues, disagree with it at least once on purpose, and find the outcome record that shows the disagreement.

## Concepts

- A suggestion is not a decision. The labels are `suggested:*`, and the workflow does not add `type:*` or `size:*`.
- The allow-list runs even here. A reply of `"epic"` or a string `"false"` produces a comment and no suggested labels. Decoration also does not add `needs-human`, because that would be a decision.
- Issue title and body reach the model as environment variables, then as a JSON string in the API body. They are not interpolated into `run:`.
- Every suggestion comment carries the agent name (`intake-agent`), the model, `prompt_version`, a short hash of the prompt, the Actions run URL, and `Requested-By`.

## What the agent does / what the gate decides / what the human owns

| | |
|---|---|
| Agent | Reads the title and body. Posts a suggestion comment and `suggested:*` labels. |
| Gate | Accepts the reply only when type, size, and `cross_cutting` are on the allow-list. A keyword in [`intake.json`](../config/intake.json) can force `suggested:cross-cutting`. The [human gate](../../../.github/workflows/intake-human-gate.yml) writes an outcome when a person has applied both a type and a size. |
| Human | Applies the real type and size. Priority. Whether the work happens. |

## Before you start

- Step 0 is in place, and you have a baseline time-to-triage written down.
- Create the Actions secret `LLM_API_KEY`.
- Set the Actions variable `INTAKE_STEP` to `1`.
- Optionally set `LLM_PROVIDER`, `LLM_MODEL`, and `LLM_API_BASE`. Defaults are in the [intake guide](../README.md).

If you want Copilot CLI instead of an external API, set `INTAKE_STEP` to `1-copilot`, set the secret `COPILOT_GITHUB_TOKEN`, and install nothing else yourself. The [Copilot workflow](../../../.github/workflows/intake-01-decoration-copilot.yml) installs the CLI, writes the prompt to files from the environment, and runs the same allow-list on the reply. Leave `COPILOT_MODEL` empty to let the CLI pick, or set it to a model Copilot currently accepts. Do not set both `1` and `1-copilot`; the variable has one value.

## Steps

1. Try the allow-list on your machine before you spend a token:

   ```bash
   python3 modules/01-intake/scripts/intake.py parse --text '{"type":"bug","size":"small","cross_cutting":false,"rationale":"save crashes"}'
   python3 modules/01-intake/scripts/intake.py parse --text '{"type":"epic","size":"small","cross_cutting":"false","rationale":"nope"}'
   ```

   The first command prints the accepted object. The second exits non-zero.

2. Open a bug with the form, and a blank issue whose title is only "it's broken again". Read the suggestion comment on each.
3. Apply the real `type:*` and `size:*` labels yourself. Leave `needs-triage` until you are done, then remove it, the same way as step 0.
4. Open the **Intake calibration ledger** issue that appears after the first human labeling. Each outcome is a comment there and on the work item. Run **Actions → Intake calibration report** and read the job summary.
5. On one issue, apply a type or size you disagree with the suggestion on purpose. The issue gets `override`. The outcome comment shows `type_match` or `size_match` as `false`. The category in that JSON is the type the agent suggested, even if you changed it.

## Exercises

1. Open an issue whose body contains the word `migration`. The keyword list should add `suggested:cross-cutting` even when the model says `false`.
2. Re-run a failed suggestion job from the Actions tab after you fix the secret. The decision comment is updated in place rather than stacked.
3. If you change `SYSTEM_PROMPT` in [`gate.py`](../scripts/gate.py), bump `prompt_version` in [`intake.json`](../config/intake.json) in the same pull request. The comment's `prompt_sha256_12` changes either way. Find both fields on a new suggestion.

## What you should see

- `suggested:bug` (or feature, or chore) and a `suggested:*` size. No `type:*` label from the workflow.
- A comment whose table includes Agent, Model, Prompt version, Prompt sha256, Run, Requested-By, Step, and Gate (`suggested`).
- After you label, an outcome comment. A second labeling that does not change the comparison does not add a second ledger row.
- Label events from `github-actions[bot]` do not create outcomes. The workflow ignores `agent_logins`, so the suggester cannot mark its own guess as a human agreement.

## Discussion

- If the suggestion is usually right, where did the time go compared with your step 0 baseline?
- A confident rationale can be wrong. What do you want a teammate to do with a suggestion they did not check?
- Should the form's `[Bug]:` title prefix count as the human's classification, or do you still want a separate label? This workshop keeps the label as the decision.
