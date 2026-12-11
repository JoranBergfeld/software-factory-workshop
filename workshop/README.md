# Workshop materials

This folder holds the workshop: the lab guides, the sample agents and skills, the seeded work and the deterministic checks. The sample application, eShop, sits at the repository root. The words used here are defined in the [glossary](../GLOSSARY.md).

## The arc

A participant builds a software factory around eShop one lane at a time. The workshop does not repeat the whole SDLC at each maturity step, and no lab needs one ticket to pass through every lane. Hands-on automation work is concentrated in Intake, Specification, Build and Review. Deploy and Operate have their maturity curves and shorter labs. Every lab leaves extra work for participants who finish early.

## Time envelope

The core is 150 minutes, with an optional 30 minutes after it. The table is a planning envelope. It is not an agenda.

| Area | Core minutes |
| --- | ---: |
| Setup and orientation | 10 |
| Greenfield introduction | 15 |
| Intake | 25 |
| Specification | 25 |
| Build and Review, including verification of the unit | 35 |
| Deploy and Operate | 25 |
| Wrap-up and next steps | 15 |

## Before the first lab

1. Open the repository in the dev container, or in Codespaces. The definition is in `.devcontainer/` and pulls a prebuilt image that has every tool the labs use. Creating the container loads eShop's container images into the Docker daemon that runs inside the container. [workshop/preflight/README.md](preflight/README.md#before-the-workshop) lists what to do before the day.
2. Run workshop setup: ask Copilot to run workshop setup. The `workshop-setup` skill asks for your tracker, your git remote and your optional lanes, writes `workshop/config.yml` and runs preflight. To accept every default without Copilot, run `bash workshop/setup/setup.sh`. [workshop/setup/README.md](setup/README.md) describes each question and each field of the configuration.
3. Run preflight again whenever you want to check the container: `bash workshop/preflight/preflight.sh`. It prints one line per check and exits 0 when the container is fit for the labs. [workshop/preflight/README.md](preflight/README.md) describes each check and how to read a failure.

To start eShop yourself, run `aspire start` at the repository root. It prints the address of the Aspire dashboard, and the web app is at `http://localhost:5045`. `aspire stop` stops it. The Aspire CLI says that a newer version is available. Leave it as it is: eShop pins Aspire 17.0.0.

## Index of labs

A row gets a link to its lab guide when the guide is added.

| Lane | Lab | Folder |
| --- | --- | --- |
| | Workshop setup | [workshop/setup/](setup/README.md) |
| | Preflight | [workshop/preflight/](preflight/README.md) |
| | Greenfield introduction | [workshop/greenfield/](greenfield/README.md) |
| Intake | Triage | [workshop/intake/triage/](intake/triage/README.md) |
| Intake | Classification | [workshop/intake/classification/](intake/classification/README.md) |
| Specification | Spec writing | [workshop/specification/spec-writing/](specification/spec-writing/README.md) |
| Build | Implementation | [workshop/build/implementation/](build/implementation/README.md) |
| Review | Review | [workshop/review/review/](review/review/README.md) |
| Deploy | Deployment | [workshop/deploy/deployment/](deploy/deployment/README.md) |
| Deploy | Rollout verification | [workshop/deploy/rollout-verification/](deploy/rollout-verification/README.md) |
| Deploy | Release control | [workshop/deploy/release-control/](deploy/release-control/README.md) |
| Operate | Investigation | [workshop/operate/investigation/](operate/investigation/README.md) |
| Operate | Mitigation and recovery verification | [workshop/operate/mitigation/](operate/mitigation/README.md) |
| Operate | Prevention handoff | [workshop/operate/prevention-handoff/](operate/prevention-handoff/README.md) |
| | Escalation | [workshop/escalation/](escalation/README.md) |

## The eShop snapshot

The sample application is a copy of [dotnet/eShop](https://github.com/dotnet/eShop) at one commit. It takes up the repository root: `src/`, `tests/`, `e2e/`, the solution files and the rest of what upstream has there. The commit is:

```
f75cb1d7f56b6a65dbe0eb578a3e8317a542d6bd
```

The commit is dated 2026-11-30. The copy does not follow upstream. Every file is at the path upstream has it, with these exceptions:

- eShop's `README.md` is [README.eshop.md](../README.eshop.md), because this repository has a `README.md` of its own.
- The six files in `.github/workflows/` and `.github/dependabot.yml` are left out. They would run on this repository's pull requests.
- `.gitattributes` has a block of workshop lines at its end. The block starts with a comment that says so. `.gitignore` is eShop's, unchanged.

Two eShop files are changed for the Deployment lab. `aspire.config.json` turns Aspire's watch mode off, and `src/Ordering.API/Apis/OrdersApi.cs` lets `POST /api/orders/draft` answer without a sign-in. The [lab guide](deploy/deployment/README.md#what-the-checkpoint-provides) says why.

Two eShop files are changed for the Review lab. `Directory.Packages.props` and `tests/Catalog.FunctionalTests/Catalog.FunctionalTests.csproj` add `Microsoft.Testing.Extensions.CodeCoverage` 18.12.0 to the Catalog functional tests, so that the diff-coverage check can ask them for Cobertura. The [lab guide](review/review/README.md#the-diff-coverage-check) describes the check.

[LICENSE](../LICENSE) is eShop's MIT licence and covers the snapshot.

eShop pins the .NET SDK in `global.json` (11.0.100, rolling forward to the newest 11.0 feature band) and Aspire 17.0.0 in `aspire.config.json`. The dev container installs both. The host needs a container runtime and an editor that opens dev containers.

Hands-on scope is the Catalog API (`src/Catalog.API`), the Ordering API (`src/Ordering.API`) and the web app (`src/WebApp`). The .NET MAUI client (`src/ClientApp`), the hybrid app (`src/HybridApp`) and the AI chat in the web app are outside it.

## Repository layout

This layout is fixed. A change adds files inside it and adds no top-level folder.

```
GLOSSARY.md
AGENTS.md
codeowners.md
docs/
  agents/
  research/
.devcontainer/
.github/
  agents/              active agents; empty in the checkpoint
  skills/              active skills; workshop-setup is installed from the start
  instructions/        shared review instructions
  workflows/           CI for the workshop materials
workshop/
  README.md            the arc, the time envelope, the index of labs, this layout
  run-tests.sh         runs every test under workshop/
  config.yml           written by workshop setup; see setup/README.md
  setup/               source of the workshop-setup skill
  preflight/
  tracker/             the local Markdown tracker and its tickets; see tracker/README.md
  escalation/
  greenfield/
  intake/
    triage/
    classification/
  specification/
    spec-writing/
  build/
    implementation/
  review/
    review/
  deploy/
    deployment/
    rollout-verification/
    release-control/
  operate/
    investigation/
    mitigation/
    prevention-handoff/
  azure/               provisioning and teardown
  demo/                the instructor demonstration
```

The eShop snapshot's files and folders sit at the root next to these.

Every lane folder has a `README.md` that says what the lane owns, lists its activities, and names the state labels it consumes and sets. An asset that serves several activities of one lane lives in the lane folder.

A folder that would be empty is left out, so a folder appears in the repository when the first file in it does.

### File names that git ignores

eShop's `.gitignore` applies to the whole repository. Among other names, it ignores files named `*.log` or `.env` and folders named `log`, `logs`, `release`, `releases`, `debug`, `bin`, `obj`, `artifacts` or `node_modules`. A workshop file with one of those names, or inside a folder with one, is not committed. `workshop/deploy/release-control/` is not affected. `git check-ignore -v <path>` shows the rule that ignores a path.

### Line endings

Text files under `workshop/` and `.devcontainer/` are checked out with LF line endings on every host. The rule is at the end of `.gitattributes`. Scripts in the Linux dev container read these files, and a carriage return at the end of a line breaks them.

## Activity folder shape

Every activity folder has the same shape:

```
workshop/<lane>/<activity>/
  README.md    the lab guide
  samples/     sample agents and skills
  checks/      the deterministic checks the checkpoint supplies
  seed/        seeded tickets or changes
  tests/       label-contract tests and recorded agent output
```

A folder that would be empty is left out. A sample becomes active when the participant copies it to `.github/agents/` or `.github/skills/`.

## Lab guide layout

Every activity's `README.md` is its lab guide. It has these sections, in this order:

1. What this activity owns
2. State labels: the one it starts on and the ones it sets
3. What the checkpoint provides
4. Maturity steps: one subsection per maturity step, in order. Each says what the human does, what the agent does, and the progression criteria for the next maturity step. Maturity steps the participant does not build are documented too.
5. Lab: numbered steps. Each step says what to do and what the participant should see afterwards.
6. Extra work
7. Optional

## Checks and tests

Deterministic checks and their tests are Bash scripts, and every later lab uses Bash for them too. The dev container has Bash, `jq`, `git` and `curl`, so a check written in Bash runs with nothing added. It also has Python and Node.js, for the tools that need them, but no check depends on them. Checks that read JSON, such as agent output, use `jq`.

Two sample checks in Review call a tool of their own: the diff-coverage check runs diff-cover, which is written in Python, and the security scan runs the CodeQL CLI. The dev container image has both. The test of those checks runs diff-cover and not CodeQL. CI runs the tests on a runner, outside the image, so it installs diff-cover with `pipx` first.

A test is a script in a `tests/` folder. It runs with `bash <path>` from any folder, prints one `FAIL:` line per failure, and exits 0 when every test passes and 1 otherwise. A test asserts what a participant could observe: the state label a ticket ends on, the comment or record left on it, the lines a command prints and its exit code. No test calls a model. An agent's judgement enters a test as recorded output, kept next to the test in `tests/recorded/`.

One command runs every test under `workshop/`:

```bash
bash workshop/run-tests.sh
```

It runs each `*.sh` file directly inside a `tests/` folder, prints `PASS` or `FAIL` and the file name for each, and exits 1 when any of them fails. A new `tests/` folder is picked up with nothing to register. CI runs it, and the document tests, on every pull request and on every push to `main` and the integration branches: see `.github/workflows/workshop-tests.yml`.

| Test | Command |
| --- | --- |
| Every test under `workshop/` | `bash workshop/run-tests.sh` |
| Markdown tracker | `bash workshop/tracker/tests/tracker-test.sh` |
| Tracker commands on GitHub Issues, Azure DevOps and Jira | `bash workshop/tracker/tests/hosted-test.sh` |
| Triage schema gate | `bash workshop/intake/triage/tests/triage-test.sh` |
| Classification schema gate and size override | `bash workshop/intake/classification/tests/classification-test.sh` |
| Triage extra work: keyword override and duplicate detection | `bash workshop/intake/triage/tests/extra-work-test.sh` |
| Optional Foundry classifier tool | `bash workshop/intake/classification/tests/foundry-test.sh` |
| Build-ready check | `bash workshop/specification/spec-writing/tests/build-ready-test.sh` |
| Sample `spec-critic` | `bash workshop/specification/spec-writing/tests/spec-critic-test.sh` |
| Sample `to-spec`, approval and resize | `bash workshop/specification/spec-writing/tests/to-spec-test.sh` |
| Ledger, graduation policy and graduation | `bash workshop/specification/spec-writing/tests/graduation-test.sh` |
| Samples `wayfinder` and `grilling`, the map and the instructor script | `bash workshop/specification/spec-writing/tests/wayfinder-test.sh` |
| Escalation | `bash workshop/escalation/tests/escalation-test.sh` |
| Handoff, escalation and invocation of the implementation agent | `bash workshop/build/implementation/tests/implementation-test.sh` |
| Candidate, checks runner and merge gate | `bash workshop/review/review/tests/review-test.sh` |
| Diff-coverage check and security scan | `bash workshop/review/review/tests/checks-test.sh` |
| Review findings and the merge gate reading them | `bash workshop/review/review/tests/findings-test.sh` |
| Risk assessment and the merge gate's auto-merge rules | `bash workshop/review/review/tests/risk-test.sh` |
| Preflight | `bash workshop/preflight/tests/preflight-test.sh` |
| Dev container definition and tools check | `bash workshop/preflight/tests/devcontainer-test.sh` |
| Workshop setup | `bash workshop/setup/tests/setup-test.sh` |
| Documents | `bash docs/tests/docs-test.sh` |
| Deploy command | `bash workshop/deploy/deployment/tests/deploy-command-test.sh` |
| Starter deployment script for Azure | `bash workshop/deploy/deployment/tests/deploy-revision-test.sh` |
| Evidence collector | `bash workshop/deploy/rollout-verification/tests/collect-evidence-test.sh` |
| Release policy | `bash workshop/deploy/release-control/tests/release-policy-test.sh` |
| Rollout command and the recorded walkthrough runs | `bash workshop/deploy/release-control/tests/rollout-test.sh` |
| Azure provisioning | `bash workshop/azure/tests/azure-test.sh` |
| Greenfield ticket and its check | `bash workshop/greenfield/tests/greenfield-test.sh` |
| Operate: investigation | `bash workshop/operate/investigation/tests/investigation-test.sh` |
| Operate: mitigation | `bash workshop/operate/mitigation/tests/mitigation-test.sh` |
| Operate: prevention handoff | `bash workshop/operate/prevention-handoff/tests/prevention-handoff-test.sh` |
| Instructor demonstration: Intake runner and workflow lint | `bash workshop/demo/tests/demo-test.sh` |
| Instructor demonstration: Specification, Build and Review runner, policies and workflows | `bash workshop/demo/tests/lanes-test.sh` |
