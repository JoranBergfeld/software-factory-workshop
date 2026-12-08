# Software factory workshop

A workshop for building your own software factory on GitHub. The factory is a set of agentic workflows that take work from intake to production, with a gate on every step and a named human who owns the outcome.

It is inspired by the Dark Software Factory idea, and it is deliberately less opinionated. You assemble the stages, gates, and agents that fit your team. Nothing here assumes one fixed pipeline.

The factory is GitHub-native: Actions, the Copilot coding agent, rulesets and branch protection, CODEOWNERS, environments, labels, issue forms, and the GitHub API. The one call that leaves GitHub is the model call. That call uses an Actions secret named `LLM_API_KEY` (OpenAI, Azure OpenAI, or Anthropic) or, if you prefer a GitHub-hosted model, Copilot CLI through [`actions/ai-inference`](https://github.com/actions/ai-inference).

## The pattern

Every stage uses the same split.

| | |
|---|---|
| The agent does | The work: classify, draft, implement, score |
| The gate decides | Whether that work is allowed to stand: allow-lists, required checks, rulesets, environment reviewers |
| The human owns | The outcome: priority, scope, the merge, production, the incident |

Agents work below the merge line. A named human approves across it. An agent never approves its own work. GitHub already refuses a self-approval; rulesets are how you keep that true once more than one identity can write to the repo.

An advisory signal (a risk score, a review comment, a drift note) becomes real when a human wraps it in a deterministic check. The agent does not promote its own advice into policy.

## How the workshop is laid out

Each SDLC stage is a module under [`modules/`](modules/01-intake/README.md). Intake is the worked example, with four labs you can run. The other lanes have a short brief so the map is visible. Their labs are not written yet.

| Module | Stage | Status |
|---|---|---|
| [01 Intake](modules/01-intake/README.md) | Triage and sizing | Steps 0–3, ready to run |
| [02 Spec](modules/02-spec/README.md) | Spec and acceptance | Coming soon |
| [03 Build](modules/03-build/README.md) | Copilot coding agent | Coming soon |
| [04 Test](modules/04-test/README.md) | Tests and coverage | Coming soon |
| [05 Review](modules/05-review/README.md) | Risk-tiered review | Coming soon |
| [06 Deploy](modules/06-deploy/README.md) | Release and deploy | Coming soon |
| [07 Operate](modules/07-operate/README.md) | Alerts and incidents | Coming soon |

Intake comes first because every later lane reads its labels. A wrong type or a wrong size sends the wrong work to spec, to a coding agent, or to a planning pass.

Workflows live in [`.github/workflows/`](.github/workflows) because that is the only place GitHub Actions runs them. Each lab links to the workflow it turns on. Reference config and the graduation policy live next to the lab that owns them.

## Maturity progression

Turn autonomy on one step at a time, and keep the numbers from the previous step.

| Step | Name | What changes |
|---|---|---|
| 0 | Baseline | Humans classify and size. Automation only files the queue (`needs-triage`) and reminds you when it goes stale. You measure time-to-triage before any model is involved. |
| 1 | Decoration | The agent adds information and decides nothing. It suggests a type, a size, and a rationale. Humans still apply the real labels. Suggestions and decisions are logged so you can measure agreement. |
| 2 | Augmentation | The agent applies the real type and size labels. An allow-list rejects anything unexpected and routes it to `needs-human`. A human confirms or overrides. Large or cross-cutting work goes to a wayfinder (a decision-map issue and child decision tickets) before any build. Small items can be marked `agent-ready` only after that confirmation. |
| 3 | Graduation | A category earns autonomy only when a human grants it in a policy file and the measured override rate stays inside a threshold that the same file sets. Small bugs in a graduated category can reach `agent-ready` without confirmation. If the override rate climbs, or someone marks a bad outcome, the gate sends that category back to human confirmation. The agent cannot edit the policy. |

The later lanes are meant to grow in the same shape. Review, for example, starts with a human on every risk tier. A low tier earns auto-merge only after the scores prove calibrated, and a low-tier incident sends that tier back. This repo's review module will pick that up. Intake graduates classification. It does not merge a pull request.

## Prerequisites

- A GitHub repository you can administer, with Actions enabled. Create it from this template, or fork it, into a place your team can experiment. The workflows comment on issues and add labels.
- Permission to create labels, set an Actions variable, and (from step 1) set a secret.
- Python 3.11 or newer if you want to run the intake scripts on your own machine. GitHub-hosted runners already have a new enough Python.
- For steps 1–3, a model API key stored as the Actions secret `LLM_API_KEY`. The default provider is an OpenAI-compatible chat completions endpoint. Azure OpenAI and Anthropic are selected with variables, described in the [intake guide](modules/01-intake/README.md). The Copilot path is a separate workflow and uses `COPILOT_GITHUB_TOKEN`.
- No extra vendors. Branch protection, CODEOWNERS enforcement, and environments show up in later lanes. Step 0 needs issues, labels, and Actions.

## How to use it

1. Create a repository from this template, or fork it.
2. Read [Intake](modules/01-intake/README.md) and do the steps in order. Step 0 is the baseline. Skipping it means you have nothing to compare the agent against.
3. Leave the Actions variable `INTAKE_STEP` unset until you finish step 0. The agent workflows stay idle until you set it to `1`, `2`, `3`, or `1-copilot`.
4. When a lab says to set a variable or a secret, do it under **Settings → Secrets and variables → Actions**. Variables are not secrets: `INTAKE_STEP`, and optionally `LLM_PROVIDER`, `LLM_MODEL`, `LLM_API_BASE`, `LLM_AZURE_API_VERSION`, `LLM_JSON_MODE`, and `COPILOT_MODEL`. The model secret is `LLM_API_KEY`.
5. Keep the graduation policy human-owned. Changes to [`graduation-policy.json`](modules/01-intake/step-3-graduation/graduation-policy.json) belong in a pull request a person reviews. The intake workflows only read that file.

Replace the owners in [`.github/CODEOWNERS`](.github/CODEOWNERS) with your own teams before you treat the file as a rotation. GitHub enforces CODEOWNERS only after a ruleset requires a code owner review. Until the review lane, the file is the rotation you follow by hand.

## Security and accountability

These rules are already applied in the intake workflows. Copy them into every later lane.

- **Least privilege.** Every workflow sets a `permissions:` block. Intake asks for `contents: read` and, when it labels or comments, `issues: write`. The calibration report only reads issues. Workflows do not request pull request, administration, or token-minting permissions.
- **Untrusted issue text stays in the environment.** Title and body are passed as `env:` values and read by Python. They are not interpolated into `run:` scripts. Anyone who can open an issue can otherwise inject shell into the runner.
- **Model output is checked against an allow-list.** Type must be `bug`, `feature`, or `chore`. Size must be `small`, `medium`, or `large`. `cross_cutting` must be a JSON boolean. Anything else is a rejected gate. In steps 2 and 3 the issue is labeled `needs-human` and no type or size label is taken from the model.
- **The secret is named `LLM_API_KEY`.** Point `LLM_PROVIDER` and `LLM_API_BASE` at the endpoint when you switch vendors, so the workflows stay stable.
- **The agent needs its own identity.** These workflows run as `github-actions[bot]` because that is what `GITHUB_TOKEN` can do. That is a stand-in. In a real factory, run the agent as a GitHub App or a machine user installed only where it should act, so an audit log can tell the agent from you. Do not run it as the repository owner's personal account. A personal token that creates issues shows the owner as the actor, and GitHub cannot separate the two. When you switch identity, add that login to `agent_logins` in [`intake.json`](modules/01-intake/config/intake.json) so the agent cannot confirm its own labels.
- **Attribution on every model action.** Decision comments carry the agent name, model, prompt version, a short hash of the prompt, the run URL, and `Requested-By` (the person who opened the issue, or who confirmed it).
- **Humans own policy.** [`graduation-policy.json`](modules/01-intake/step-3-graduation/graduation-policy.json) is the grant of autonomy. The workflow can withhold that grant when the numbers go bad. It never writes the file, and it never sets `graduated` on its own.
- **Hard gates and advice.** Required checks, rulesets, CODEOWNERS, push protection, secret scanning, and environment reviewers are hard gates. Review comments and model rationales are advice. Intake's allow-list, the keyword list in `intake.json`, and the graduation thresholds are hard gates: deterministic code a human can read.

Turn on push protection and secret scanning in every repository you build from this workshop. They are repository settings, so they are not checked in here.

## What the later lanes keep holding

A short version of the design the other modules will implement. Each placeholder repeats the part that belongs to that stage.

- **Triage versus sizing.** Classification (bug, feature, chore) is a small, bounded decision. Sizing at intake is a heuristic: small, medium, large. A wayfinder pass, with a decision map, happens for large or cross-cutting work. Small and medium work goes on toward spec or build. The decision travels as labels, so routing stays auditable.
- **Risk-tiered review.** After a pull request opens, a review agent reads the diff, not the issue text, and scores blast radius. The tier changes review depth. There is always one human gate. Low can later earn auto-merge through a policy a human owns, the same graduation shape as intake. An agent still never approves its own work.
- **Security alerts.** Critical and high Dependabot or CodeQL findings keep the bot's pull request, get an agent pre-check, and then a hard human review. They do not auto-merge. Medium and low enter the normal intake queue so they are prioritised with other work.
- **Operate.** Alerts and incidents can be triaged by an agent. Severity rules and escalation are the gate. A human owns the response and the postmortem.

## Open choices, left open on purpose

- **Which identity creates repositories.** Prefer a GitHub App installed only where it should act, with administration scoped to that installation, so new repos show the app as the actor. A fine-grained personal access token is quicker to try and shows the token's owner as the creator. This workshop does not create repositories.
- **Which signals feed a review risk score, and the weights.** That measurement belongs to the review lane. Intake records a simpler calibration: did a human override the type or the size, and did anyone mark the outcome bad?
- **Which model.** Copilot's coding agent runs on GitHub-hosted models. The intake classifier can be any LLM API, or Copilot CLI via `actions/ai-inference`. Pick with `LLM_PROVIDER` or by setting `INTAKE_STEP` to `1-copilot`. Write the choice down for your team.

## Maintainer checks

[Workshop checks](.github/workflows/workshop-checks.yml) runs the intake unit tests on every push and pull request. Locally:

```bash
python3 -m unittest discover -s modules/01-intake/scripts -p 'test_*.py'
```

Workflow files are checked with [actionlint](https://github.com/rhysd/actionlint). The tests also refuse a workflow that interpolates `${{ }}` into a `run:` script, or that references a secret other than `LLM_API_KEY` and `COPILOT_GITHUB_TOKEN`.

## License

TODO: no license has been chosen yet. Do not assume you can reuse this material beyond what GitHub's default copyright allows until a license file lands.
