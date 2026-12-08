# 01 — Intake

Intake turns a new issue into a type, a size, and a route. Classification is a small decision: bug, feature, or chore. Size is a heuristic: small, medium, or large. Large or cross-cutting work goes to a wayfinder (a decision map) before anyone builds it. Small work can later be marked `agent-ready` for the Copilot coding agent. The build lane that consumes that label is not in this workshop yet.

Priority, and whether to do the work at all, stays with a human at every step.

## The four labs

Do them in order. Each one leaves you something to measure.

| Step | Lab | Workflows |
|---|---|---|
| 0 | [Baseline](step-0-baseline/README.md) | [queue](../../.github/workflows/intake-00-baseline.yml), [stale reminder](../../.github/workflows/intake-00-stale.yml), [baseline report](../../.github/workflows/intake-00-report.yml) |
| 1 | [Decoration](step-1-decoration/README.md) | [suggest](../../.github/workflows/intake-01-decoration.yml), optional [Copilot](../../.github/workflows/intake-01-decoration-copilot.yml) |
| 2 | [Augmentation](step-2-augmentation/README.md) | [classify](../../.github/workflows/intake-02-augmentation.yml) |
| 3 | [Graduation](step-3-graduation/README.md) | [classify under policy](../../.github/workflows/intake-03-graduation.yml) |

From step 1 onward, the [human gate](../../.github/workflows/intake-human-gate.yml) records what the human decided, and the [calibration report](../../.github/workflows/intake-calibration-report.yml) reads those records. Step 2 and step 3 also use the human gate to honor the `confirm` label.

## Switch

The Actions variable `INTAKE_STEP` chooses which agent behavior runs. Leave it unset for step 0.

| Value | What runs on a new issue |
|---|---|
| unset or `0` | `needs-triage` only |
| `1` | A suggestion comment and `suggested:*` labels. Real type and size labels stay with the human. |
| `1-copilot` | The same suggestion, using Copilot CLI instead of `LLM_API_KEY` |
| `2` | Real type and size labels, then a human `confirm` before `agent-ready` |
| `3` | The same as step 2, unless the graduation policy and the live ledger both allow autonomy |

Only one of these values is active at a time. The baseline queue workflow turns off when the variable is `1` or higher, and the classifier adds `needs-triage` itself, so the two writers do not race.

## Labels

The taxonomy is [`config/labels.json`](config/labels.json). The next workflow run creates or updates the labels in the repository.

| Label | Who applies it | Meaning |
|---|---|---|
| `needs-triage` | Workflow | A human still owes a classification, or a confirmation |
| `type:bug` `type:feature` `type:chore` | Human, or a graduated agent | The classification |
| `size:small` `size:medium` `size:large` | Human, or a graduated agent | The heuristic size |
| `suggested:*` | Step 1 agent | Information only |
| `needs-human` | Gate, steps 2–3 | The model output failed the allow-list |
| `cross-cutting` | Agent, removable by a human | The change spans systems, auth, data, or a public API |
| `confirm` | Human | Accept the labels currently on the issue |
| `triaged` | Gate, after accept | Type and size are accepted |
| `agent-ready` | Gate | Eligible for the coding agent |
| `wayfinder` | Gate | Needs a decision map before build |
| `decision-map` `decision` | Wayfinder | The map and its child tickets |
| `outcome:bad` | Human | This classification caused a bad outcome. Demotion signal. |
| `override` | Gate | The human disagreed with the agent's type or size |
| `calibration-ledger` | Gate | The append-only log of outcomes. Leave it open. |

## What the agent does, what the gate decides, what the human owns

| | Step 0 | Step 1 | Step 2 | Step 3 |
|---|---|---|---|---|
| Agent | Nothing | Suggests type, size, rationale | Applies type and size | Applies type and size, and may route without waiting |
| Gate | Queue label, stale reminder | Allow-list. Rejected output gets a comment and no suggested labels | Allow-list, keyword list, one type and one size. Unexpected output becomes `needs-human` | The same gates, plus the graduation policy against the live ledger |
| Human | Classification, size, priority | The real labels | `confirm` or an override. Priority. | The policy file. Overrides and `outcome:bad`. Priority. |

## Routes

After a classification is accepted (a human adds `confirm`, or step 3 is autonomous for that category):

- **Small**, and not cross-cutting: `agent-ready` in step 2 for every type. In step 3, automatic `agent-ready` only when that category's `auto_agent_ready_sizes` lists the size. The shipped policy lists `small` for bugs only.
- **Medium**: `triaged`. It waits for the spec lane.
- **Large**, or `cross-cutting`: a wayfinder. The workflow opens one decision-map issue and three child tickets (scope, approach, rollout). The ticket text is a fixed template. The model does not write it.

A keyword list in [`intake.json`](config/intake.json) forces `cross-cutting` when the title or body contains it, even if the model says `false`. Keywords are matched as substrings. On `confirm`, the route is recomputed from the labels a human left in place, so removing `cross-cutting` and changing the size is the override.

## Calibration, in one paragraph

Every accepted comparison is an outcome comment on the issue and on the **Intake calibration ledger**. The category is the type the agent suggested, so a human changing `feature` to `bug` still counts against `feature`. If the human edits the decision, the latest outcome for that issue replaces the earlier vote. Step 3 reads the ledger. It does not read [`example-outcomes.json`](step-3-graduation/example-outcomes.json). That file is a lab fixture.

The full measurement rules are in the [graduation lab](step-3-graduation/README.md).

## Model setup

Set the secret `LLM_API_KEY`. Optional variables:

| Variable | Default | Purpose |
|---|---|---|
| `LLM_PROVIDER` | `openai` | `openai`, `azure`, or `anthropic` |
| `LLM_MODEL` | from `intake.json` | Model id, or the Azure deployment name |
| `LLM_API_BASE` | provider default | OpenAI-compatible base, Azure resource URL, or a full Anthropic messages URL |
| `LLM_AZURE_API_VERSION` | `2024-10-21` | Azure query parameter |
| `LLM_JSON_MODE` | `true` for OpenAI | Set to `false` if the endpoint rejects `response_format` |

Azure needs `LLM_API_BASE` (for example `https://YOUR_RESOURCE.openai.azure.com`) and `LLM_MODEL` set to the deployment name. The key stays `LLM_API_KEY` for every provider.

The prompt text is `SYSTEM_PROMPT` in [`scripts/gate.py`](scripts/gate.py). The version string is `prompt_version` in `intake.json`. Bump the version when you change the prompt. Decision comments also store a 12-character hash of the prompt bytes, so a forgotten version bump is still visible in the log.

## Reference files

| File | Role |
|---|---|
| [`scripts/gate.py`](scripts/gate.py) | Allow-list, routing, graduation math. Start here if you want the rules. |
| [`scripts/actions.py`](scripts/actions.py) | Labels, comments, wayfinder issues, ledger. |
| [`scripts/github_api.py`](scripts/github_api.py) | REST calls. |
| [`scripts/intake.py`](scripts/intake.py) | Commands the workflows run. |
| [`scripts/test_intake.py`](scripts/test_intake.py) | Unit tests, including the workflow safety checks. |
| [`config/intake.json`](config/intake.json) | Agent name, prompt version, keywords, stale timing, agent logins. |
| [`config/labels.json`](config/labels.json) | Label taxonomy. |
| [`step-3-graduation/graduation-policy.json`](step-3-graduation/graduation-policy.json) | Human-owned autonomy grant. |

Local commands that do not need GitHub:

```bash
python3 modules/01-intake/scripts/intake.py parse --text '{"type":"bug","size":"small","cross_cutting":false,"rationale":"save crashes"}'
python3 modules/01-intake/scripts/intake.py policy-check
python3 modules/01-intake/scripts/intake.py evaluate-example
python3 -m unittest discover -s modules/01-intake/scripts -p 'test_*.py'
```

## Identity

`GITHUB_TOKEN` acts as `github-actions[bot]`. Treat that as a teaching stand-in. A production factory runs this lane as a GitHub App or a machine user, and lists that login in `agent_logins`. The human-gate workflow ignores label events from those logins, so the agent cannot add `confirm` and have it count as a person.
