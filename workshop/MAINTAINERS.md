# Maintaining the workshop

This page is for people who change the workshop materials. Participants start at the [workshop README](README.md). The words used here are defined in the [glossary](../GLOSSARY.md).

## The sample application

The sample application is the shop in `app/`. `app/index.html` is the page. `app/js/` holds the modules: catalog, basket, checkout, orders and the visual-fault flag. `node --test app/js/catalog.test.js app/js/basket.test.js app/js/checkout.test.js app/js/orders.test.js` runs the logic tests. There is no build and no transpilation.

`node app/serve.mjs` copies `app/` into `.shop-publish` and serves that copy at `http://localhost:5045/`. An edit is not visible until `node app/publish.mjs` refreshes the copy. That is the deploy step. `SHOP_SNAPSHOT=0` serves `app/` directly. Opening `app/index.html` in a browser does not use the server and needs no Node.

`app/js/fault.js` exports `visualFault`. It ships `false`. A deployed revision sets it to `true`, or a shopper opens the page with `?fault=checkout`. Either one blanks the checkout panel and writes a console error. The Operate probe is `workshop/operate/mitigation/checks/visual-smoke.sh`, which runs Playwright against `SHOP_URL` when `npm install` has put Playwright in `node_modules`. The same failure is also `POST /api/orders/draft` on the static server: `checkout-3` throws for a basket with more than one product, and the server answers 500. GitHub Pages deploys `app/` with no build step, in `.github/workflows/pages.yml`. Pages does not run `serve.mjs`, so the draft route exists only on `serve.mjs`. The visual smoke is the check that works against Pages. Azure Static Web Apps Free is the optional shared host: `.github/workflows/azure-static-web-apps.yml` uploads the same `app/` files with `skip_app_build: true`. A pull request gets a preview. The smoke job sets `SHOP_URL` to that preview and must pass before the merge to `main`. Free includes three preview environments and does not split traffic by percentage. Labs that stay on localhost do not need the workflow.

The Operate revisions are `workshop/operate/revisions/checkout-1.js`, `checkout-2.js` and `checkout-3.js`. `deploy-revision.sh` copies one over `app/js/checkout.js` and publishes the snapshot.

[LICENSE](../LICENSE) is the MIT licence for this repository.

The dev container has Node.js, PowerShell 7, the CodeQL CLI with its JavaScript queries, and Playwright's Chromium. It does not install a .NET SDK. The host needs an editor that opens dev containers.

The [workshop README](README.md#shop-the-sample-application) gives participants the hands-on scope.

## Repository layout

This layout is fixed. A change adds files inside it and adds no top-level folder.

```
GLOSSARY.md
AGENTS.md
codeowners.md
docs/
  agents/
  research/
  tests/               the document tests, docs-test.sh
.devcontainer/
.github/
  agents/              active agents; empty in the checkpoint
  skills/              active skills; workshop-setup is installed from the start
  instructions/        shared review instructions
  workflows/           CI for the workshop materials, and GitHub Pages for the shop
app/                   the shop: index.html, styles.css and js/
workshop/
  README.md            for participants: the aim, how to work through it, the index of labs, the time envelope
  MAINTAINERS.md       for maintainers: the shop, this layout, the checks and tests
  run-tests.sh         runs every test under workshop/, once with each shell
  test-helpers.sh      ws_run, which runs a script's bash or PowerShell version
  config.yml           written by workshop setup; see setup/README.md
  setup/               source of the workshop-setup skill, and config.sh and config.ps1, the one reader of config.yml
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

The shop's files sit in `app/` next to these.

Every lane folder has a `README.md` that says what the lane owns, lists its activities, and names the state labels it consumes and sets. An asset that serves several activities of one lane lives in the lane folder.

A folder that would be empty is left out, so a folder appears in the repository when the first file in it does.

`demo/` does not follow the activity folder shape: it has no lab. It holds the instructor demonstration's prepared issue, its workflows, its policies, the runners the workflows call (`run-activity.sh` for the issue and pull request workflows, `run-operate.sh` for the Operate workflow), and the scripts that set up and reset its environment. The runners call the labs' own commands and add none of their own decisions. Three Deploy samples take settings only the demonstration uses: `DEPLOY_APP` and `DEPLOY_PROBE` choose another container app and probe in `deploy-revision.sh`, `collect-evidence.sh` and `rollout.sh`, and `deploy-revision.sh deploy` takes `--source` and `--project` to build another commit and project. Without them the samples behave as the Deploy lab describes.

### File names that git ignores

`.gitignore` ignores `node_modules/`, `.shop-publish/`, `.env`, `playwright-report/` and `test-results/`. `git check-ignore -v <path>` shows the rule that ignores a path.

### Line endings

Text files under `workshop/` and `.devcontainer/` are checked out with LF line endings on every host, `.ps1` files included. The rule is at the end of `.gitattributes`. Scripts in the Linux dev container read these files, and a carriage return at the end of a line breaks them.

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

Five files sit in an activity folder outside these subfolders. Each is one a participant opens or a script writes as part of the lab, and a lab guide links to it at that path. Labs running from `main` use these paths, so they stay where they are:

| File | Why it is at the activity folder's top |
| --- | --- |
| `workshop/intake/classification/predicted-vs-actual.tsv` | The predicted-versus-actual log. The size override and the resize in Specification append to it, and it is the lab's output, not a seed or a check. |
| `workshop/specification/spec-writing/graduation-policy.yml` | The graduation policy. A person owns and edits it in the graduation lab, as with `limits.yml` in `workshop/escalation/`. |
| `workshop/specification/spec-writing/spec-template.md` | The short spec template. A participant pastes it into a ticket, and `to-spec` drafts from it. |
| `workshop/review/review/hosted-github.md` | A guide to the hosted review on GitHub, an optional lane. It is a second document beside the lab guide, not a sample. |
| `workshop/review/review/hosted-azure-repos.md` | The same guide for Azure Repos. |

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

### Bash and PowerShell versions

Every script under `workshop/` and `.devcontainer/` has two versions in the same folder: `<name>.sh` for Bash and `<name>.ps1` for PowerShell 7. A participant on Windows who works from PowerShell runs every lab with the `.ps1` versions. A new script needs both. The two versions:

- take the same arguments, print the same lines to standard output and standard error, exit with the same codes, and make the same changes to files and to the tracker;
- need no tool that the other does not also need. The PowerShell version reads JSON with `ConvertFrom-Json` and writes it with `ConvertTo-Json`, so it does not need `jq`;
- write UTF-8 without a byte order mark and end lines with LF. PowerShell on Windows ends the lines it writes to the console with CRLF, so a `.ps1` writes each line with an explicit LF, such as ``[Console]::Out.Write("$line`n")``;
- call other workshop scripts through the version in their own shell: a `.ps1` runs `tracker.ps1`, never `bash tracker.sh`.

A `.ps1` starts with `#Requires -Version 7`. When a tool it needs is missing, such as Node or the CodeQL CLI, it fails with a line that names the tool. Preflight's checks do the same on a Windows host.

These scripts have no PowerShell version:

| Script | Why |
| --- | --- |
| `workshop/**/tests/*.sh` | The tests. Each test file is Bash and runs against both versions, as the next section describes. |
| `workshop/run-tests.sh` | Runs the tests, which are Bash. It starts each test file once per shell. |
| `workshop/test-helpers.sh` | Sourced by the tests, which are Bash. |
| `.devcontainer/check-tools.sh` | A build script of the dev container. CI runs it inside the Linux image before it publishes the image. |

`workshop/preflight/tests/powershell-versions-test.sh` fails when a script outside this table has no `.ps1` beside it.

One `.ps1` has no Bash version: `workshop/review/common.ps1`. The PowerShell versions of the Build and Review scripts dot-source it, and it is not run on its own. It defines `Write-Line` and `Write-ErrorLine`, which write a line that ends in LF, `Invoke-Program`, which runs a program found on the `PATH` and returns its exit code and output, and `Invoke-Workshop`, which runs another workshop script's `.ps1` in a new PowerShell process. The Bash versions need no such file, because Bash does these things itself. The other areas' `.ps1` files define the few helpers they use at their top.

The dev container has Bash, PowerShell 7, `jq`, `git`, `curl` and Node.js. A check that reads JSON, such as agent output, reads it with `jq` in its Bash version and with `ConvertFrom-Json` in its PowerShell version. The shop's logic tests and `app/serve.mjs` run on Node. Opening `app/index.html` does not.

Two sample checks in Review call a tool of their own: the diff-coverage check runs diff-cover, which is written in Python, and the security scan runs the CodeQL CLI. The dev container image has both. The test of those checks runs diff-cover and not CodeQL. CI runs the tests on a runner, outside the image, so it installs diff-cover with `pipx` first.

### Tests

A test is a Bash script in a `tests/` folder. It runs with `bash <path>` from any folder, prints one `FAIL:` line per failure, and exits 0 when every test passes and 1 otherwise. A test asserts what a participant could observe: the state label a ticket ends on, the comment or record left on it, the lines a command prints and its exit code. No test calls a model. An agent's judgement enters a test as recorded output, kept next to the test in `tests/recorded/`.

The same test file runs against both versions of the scripts. It sources `workshop/test-helpers.sh` and calls every workshop script through `ws_run` with the path of the Bash version:

```bash
. workshop/test-helpers.sh
ws_run workshop/tracker/tracker.sh list
```

`ws_run` runs `bash workshop/tracker/tracker.sh list`, or, with `WORKSHOP_SHELL=pwsh`, `pwsh -NoLogo -NoProfile -File workshop/tracker/tracker.ps1 list`. To run one test file against the PowerShell versions:

```bash
WORKSHOP_SHELL=pwsh bash workshop/preflight/tests/preflight-test.sh
```

A test that puts a stand-in for a tool first on the `PATH`, such as `gh`, `curl`, `az` or `docker`, writes it as a Bash script without an extension, or copies one from a `tests/stubs/` folder. PowerShell on Windows does not run an extensionless script, so the test then calls `ws_shim <folder>`, from `workshop/test-helpers.sh`:

```bash
cp workshop/azure/tests/stubs/az "$work/bin/"
ws_shim "$work/bin"
```

For each file without an extension in the folder, `ws_shim` writes a `<tool>.ps1` beside it, which PowerShell finds on the `PATH` and which runs the stand-in with Bash. The shim passes on the arguments, standard input and exit code. It hands the arguments to Bash in a temporary file, because Git Bash on Windows rewrites quotes, `\` and `*` on its command line. The Bash run ignores the `.ps1` files. A `.ps1` written by `ws_shim` is not committed: call `ws_shim` again after adding a stand-in to the folder.

One command runs every test under `workshop/`:

```bash
bash workshop/run-tests.sh
```

It runs each `*.sh` file directly inside a `tests/` folder twice, once with `WORKSHOP_SHELL=bash` and once with `WORKSHOP_SHELL=pwsh`, eight at a time. `WORKSHOP_TEST_JOBS` sets another number. It prints `PASS` or `FAIL`, the shell and the file name for each run, and exits 1 when any run fails. `bash workshop/run-tests.sh bash` or `bash workshop/run-tests.sh pwsh` runs one shell only. A new `tests/` folder is picked up with nothing to register.

The runs happen at the same time, so they must not share files. `run-tests.sh` gives each run a temporary folder of its own and points `TMPDIR`, `TMP` and `TEMP` at it, so `mktemp`, PowerShell's `New-TemporaryFile` and a script's default path under the temporary folder land in that run's folder. A test writes only there. `XDG_CACHE_HOME` points into the same folder, so each run's pwsh processes keep their own startup cache. On Linux and macOS, pwsh rewrites `~/.cache/powershell/StartupProfileData-NonInteractive` when it exits, and processes of parallel runs that share that file can corrupt it. A pwsh start that reads a corrupted copy aborts with `Stack overflow.` and exit code 134, or fails to load an assembly ([PowerShell/PowerShell#26528](https://github.com/PowerShell/PowerShell/issues/26528)). After the runs, `run-tests.sh` compares `git status` with what it was before: when a run left a file in the repository changed, added or removed, it names the file and exits 1. A test that runs a script whose default output path is inside the repository, such as `workshop/tracker/runs/`, gives the script a path under its temporary folder instead.

CI runs it on every pull request and on every push to `main` and the integration branches: see `.github/workflows/workshop-tests.yml`. On Ubuntu it runs both shells and the document tests. On Windows it runs `bash workshop/run-tests.sh pwsh` from Git Bash, so the PowerShell versions are tested on both systems.

Every row of the table below also runs against the PowerShell versions with `WORKSHOP_SHELL=pwsh` in front of the command.

| Test | Command |
| --- | --- |
| Every test under `workshop/`, with both shells | `bash workshop/run-tests.sh` |
| Every test under `workshop/`, against the PowerShell versions only | `bash workshop/run-tests.sh pwsh` |
| Markdown tracker | `bash workshop/tracker/tests/tracker-test.sh` |
| Tracker commands on GitHub Issues, Azure DevOps and Jira | `bash workshop/tracker/tests/hosted-test.sh` |
| Triage schema check | `bash workshop/intake/triage/tests/triage-test.sh` |
| Classification schema check and size override | `bash workshop/intake/classification/tests/classification-test.sh` |
| Triage extra work: keyword override and duplicate detection | `bash workshop/intake/triage/tests/extra-work-test.sh` |
| Optional Foundry classifier tool | `bash workshop/intake/classification/tests/foundry-test.sh` |
| Build-ready check | `bash workshop/specification/spec-writing/tests/build-ready-test.sh` |
| Sample `spec-critic` | `bash workshop/specification/spec-writing/tests/spec-critic-test.sh` |
| Sample `to-spec`, the round limit, approval and resize | `bash workshop/specification/spec-writing/tests/to-spec-test.sh` |
| Ledger, graduation policy and graduation | `bash workshop/specification/spec-writing/tests/graduation-test.sh` |
| Samples `wayfinder` and `grilling`, the map and the instructor script | `bash workshop/specification/spec-writing/tests/wayfinder-test.sh` |
| Escalation: limits, the escalation command, resume by relabel and recipients | `bash workshop/escalation/tests/escalation-test.sh` |
| Handoff, escalation and invocation of the implementation agent | `bash workshop/build/implementation/tests/implementation-test.sh` |
| Candidate, checks runner and merge check | `bash workshop/review/review/tests/review-test.sh` |
| Diff-coverage check and security scan | `bash workshop/review/review/tests/checks-test.sh` |
| Review findings and the merge check reading them | `bash workshop/review/review/tests/findings-test.sh` |
| Risk assessment and the merge check's auto-merge rules | `bash workshop/review/review/tests/risk-test.sh` |
| Preflight | `bash workshop/preflight/tests/preflight-test.sh` |
| Dev container definition and tools check | `bash workshop/preflight/tests/devcontainer-test.sh` |
| Every script has a PowerShell version, and none runs `jq` | `bash workshop/preflight/tests/powershell-versions-test.sh` |
| Workshop setup | `bash workshop/setup/tests/setup-test.sh` |
| Configuration reader, and that the tracker, `lane-on` and the tracker check use it | `bash workshop/setup/tests/config-test.sh` |
| Documents | `bash docs/tests/docs-test.sh` |
| Deploy command and its retries | `bash workshop/deploy/deployment/tests/deploy-command-test.sh` |
| Starter deployment script for Azure | `bash workshop/deploy/deployment/tests/deploy-revision-test.sh` |
| Evidence collector | `bash workshop/deploy/rollout-verification/tests/collect-evidence-test.sh` |
| Release policy | `bash workshop/deploy/release-control/tests/release-policy-test.sh` |
| Rollout command and the recorded walkthrough runs | `bash workshop/deploy/release-control/tests/rollout-test.sh` |
| Azure provisioning | `bash workshop/azure/tests/azure-test.sh` |
| Azure part of the Operate walkthrough: checkout revisions, the preventive monitor and one incident | `bash workshop/azure/tests/operate-walkthrough-test.sh` |
| Greenfield ticket and its check | `bash workshop/greenfield/tests/greenfield-test.sh` |
| Operate: investigation | `bash workshop/operate/investigation/tests/investigation-test.sh` |
| Operate: the live telemetry reader on Azure and the diagnosis check on its output | `bash workshop/operate/investigation/tests/live-telemetry-test.sh` |
| Operate: mitigation | `bash workshop/operate/mitigation/tests/mitigation-test.sh` |
| Operate: the Azure rollback tool and the recovery check after it | `bash workshop/operate/mitigation/tests/rollback-azure-test.sh` |
| Operate: prevention handoff | `bash workshop/operate/prevention-handoff/tests/prevention-handoff-test.sh` |
| Instructor demonstration: Intake runner and workflow lint | `bash workshop/demo/tests/demo-test.sh` |
| Instructor demonstration: Specification, Build and Review runner, policies and workflows | `bash workshop/demo/tests/lanes-test.sh` |
| Instructor demonstration: Deploy runner, catalog probe and deploy policy | `bash workshop/demo/tests/deploy-test.sh` |
| Instructor demonstration: Operate runner and rollback policy | `bash workshop/demo/tests/operate-test.sh` |
| Instructor demonstration: Azure connection, prepared fault, labels, Deploy and Operate workflows, README sections | `bash workshop/demo/tests/environment-test.sh` |
