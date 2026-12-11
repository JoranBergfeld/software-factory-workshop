# Instructor demonstration

The instructor pastes a prepared issue into a GitHub demo repository, and the factory runs Intake on it with nobody playing the trigger. GitHub Actions workflows start on state labels and run the triage and classification agents from the Intake labs with headless Copilot CLI. The schema gates from those labs decide every label change.

This page covers the first part of the demonstration: from the pasted issue to `ready-for-spec`. Specification through Deploy, and Operate filing a new issue, are added to this folder later.

The workflows in this folder are not active in the workshop repository. They run only once they are copied into the demo repository's `.github/workflows/`.

| Path | What it is |
| --- | --- |
| [issue/title.txt](issue/title.txt) | The title of the prepared issue |
| [issue/body.md](issue/body.md) | The body of the prepared issue |
| [workflows/intake-triage.yml](workflows/intake-triage.yml) | Runs triage when an issue gets `needs-triage` |
| [workflows/intake-classification.yml](workflows/intake-classification.yml) | Runs classification when an issue gets `ready-for-classification` |
| [run-activity.sh](run-activity.sh) | What the workflows run: it mirrors the issue into the Markdown tracker, runs the agent, runs the gate and moves the issue's labels |
| [labels.sh](labels.sh) | Creates the labels in the demo repository |
| [workflow-lint.sh](workflow-lint.sh) | The lint that keeps issue text out of the workflows' commands |
| [tests/](tests/) | The test of the runner and the lint, with recorded agent output |

## The prepared issue

The issue asks for sorting the catalog by price, in the Catalog API and on the web app's catalog page. It was chosen for what it has to do in the demonstration:

- Triage should find it clear. It names the endpoint, the parameter and its two values, the page, and acceptance criteria that a test can check.
- It should not be cross-cutting. It changes the Catalog API and the web app, with no contract between services and no shared code, like PP-02 in the [planning-poker examples](../intake/classification/seed/planning-poker.md).
- It should route through Specification. PP-02, a price filter of the same shape, was sized medium, and medium work goes to `ready-for-spec`.
- Its diff can qualify for automatic merge in Review. It touches no risk path (authentication, payments, migrations), has no database change, and its tests sit in `tests/Catalog.FunctionalTests`, so 100% diff coverage is within reach.

Size and type are the agents' judgement, so a run can differ. The recorded outputs in [tests/recorded/](tests/recorded/) are the outcome the demonstration expects: `type:feature`, then `size:medium` and `ready-for-spec`.

## How a workflow runs an activity

Each workflow starts on `issues: labeled` and runs only when the label is its trigger label. It has four steps after checkout and the Copilot CLI install:

1. `run-activity.sh mirror` reads the issue with `gh issue view` and writes it to `workshop/tracker/tickets/` as a ticket with the issue's number and labels. It runs `workshop/escalation/eligible.sh`. When the ticket does not carry the trigger label, or carries `escalate to human`, the later steps do nothing.
2. `run-activity.sh agent` runs `copilot -p "Triage ticket <number>." --agent triage` (or `Classify ticket <number>.` with the classification agent). The agent reads the title and body from the ticket file and writes its JSON to `workshop/tracker/runs/`. Copilot may read and write files. Shell, URL access, the temporary directory and the built-in GitHub MCP server are denied, so the agent cannot change a label itself.
3. `git checkout -- .` undoes any change the agent made to files in the repository, so the gate that runs next is the one in the commit.
4. `run-activity.sh apply` puts the mirrored ticket back as it was before the agent ran and runs the schema gate on the agent's output. It posts what the gate wrote as one issue comment, then adds and removes labels on the issue until they match the ticket. Labels move last, because a label starts the next workflow.

A schema-gate failure follows the [escalation contract](../escalation/README.md). `escalate to human` replaces the trigger label, no state label advances, and the escalation record is posted. A failed Copilot run ends the same way: the gate finds no output file and escalates. The workflow run stays green and shows a warning. A person resumes the issue by replacing `escalate to human` with the trigger label, and that `labeled` event starts the workflow again.

Labels that the workflow sets with `github.token` would start no other workflow: GitHub does not start workflows from events that `GITHUB_TOKEN` causes. The apply step therefore uses the `FACTORY_TOKEN` secret.

### Issue text is data

The title and body reach the agent only through the ticket file. No workflow names `github.event.issue.title`, `github.event.issue.body` or any other field that carries text someone typed, and no `run:` block holds a `${{ }}` expression. Values such as the issue number reach a step through `env:` and are read as `"$ISSUE"`. `run-activity.sh` checks that the issue number is digits only.

`workflow-lint.sh` enforces these rules on every file in `workflows/`, together with a top-level `permissions:` block, and the test runs it. To lint a workflow by hand:

```bash
bash workshop/demo/workflow-lint.sh workshop/demo/workflows/*.yml
```

### Permissions

Both workflows declare `contents: read` and `issues: read` for `github.token`. Checkout and the mirror step use it. Copilot and the label changes use the `FACTORY_TOKEN` secret.

## Setup

The demo repository is a copy of this repository: the agents read eShop's code, and the gates and the runner live under `workshop/`. Run these steps once, before the session, on a machine with `git` and `gh` signed in to the account that will own the demo repository.

1. Create an empty private repository for the demonstration. Replace `<owner>` with your account.

   ```bash
   gh repo create <owner>/eshop-factory-demo --private
   ```

   You should see the URL of the new repository.

2. Push this repository's `main` branch to it, from your checkout of the workshop repository.

   ```bash
   git push https://github.com/<owner>/eshop-factory-demo.git main:main
   ```

   You should see the branch `main` on the new repository. The workshop's own workflows in `.github/workflows/` come with it and run its tests on push. They do not touch issues. Delete them in the demo repository if you do not want those runs.

3. Create the token. On GitHub, open Settings, Developer settings, Fine-grained personal access tokens, and generate a token owned by your personal account with:

   - repository access to `<owner>/eshop-factory-demo` only,
   - the repository permission Issues: Read and write,
   - the account permission Copilot Requests.

   Headless Copilot CLI signs in with this token. Classic tokens (`ghp_`) are not accepted by Copilot CLI. The token is also what moves the labels, so one token both spends your Copilot requests and changes issues. The agent step gets it only as `COPILOT_GITHUB_TOKEN`, with shell and the GitHub MCP server denied and the value redacted from tool output. To keep the two apart, create a second token with only Issues: Read and write and use it in the apply step's `GH_TOKEN`.

4. Store the token as the repository secret `FACTORY_TOKEN`.

   ```bash
   gh secret set FACTORY_TOKEN --repo <owner>/eshop-factory-demo
   ```

   Paste the token when `gh` asks for it. `gh secret list --repo <owner>/eshop-factory-demo` should list `FACTORY_TOKEN`.

5. Clone the demo repository and install the agents and the workflows into it.

   ```bash
   git clone https://github.com/<owner>/eshop-factory-demo.git
   cd eshop-factory-demo
   mkdir -p .github/agents
   cp workshop/intake/triage/samples/triage.agent.md .github/agents/triage.agent.md
   cp workshop/intake/classification/samples/classification.agent.md .github/agents/classification.agent.md
   cp workshop/demo/workflows/intake-triage.yml workshop/demo/workflows/intake-classification.yml .github/workflows/
   git add .github
   git commit -m "Install the Intake agents and workflows for the demonstration"
   git push
   ```

   You should see `Intake: triage` and `Intake: classification` in the repository's Actions tab, with no runs yet.

6. Create the labels.

   ```bash
   bash workshop/demo/labels.sh
   ```

   You should see one line per label. `gh label list` shows `needs-triage`, `ready-for-classification`, the three size labels, the route labels, `escalate to human`, `cross-cutting` and the three type labels.

7. Optional: pin the Copilot CLI version. The workflows install `@github/copilot@latest` unless the repository variable `COPILOT_CLI_VERSION` names a version.

   ```bash
   gh variable set COPILOT_CLI_VERSION --body 1.0.20 --repo <owner>/eshop-factory-demo
   ```

## Script

1. Open the demo repository's Issues tab and choose New issue. Paste the title from [issue/title.txt](issue/title.txt) and the body from [issue/body.md](issue/body.md). Add the label `needs-triage` and submit. From a terminal the same is:

   ```bash
   gh issue create --title "$(cat workshop/demo/issue/title.txt)" --body-file workshop/demo/issue/body.md --label needs-triage
   ```

   Say: nobody runs triage now. The label is the trigger.

2. Open the Actions tab. `Intake: triage` is running for the issue.

   Show the step that runs the agent. Its command line holds the issue number and nothing from the issue's text.

3. Go back to the issue when the run finishes, after one to three minutes.

   The issue has a comment from the gate with a provenance block (`schema-gate: passed`, `decision: ready-for-classification`) and the labels `ready-for-classification` and `type:feature`. `needs-triage` is gone.

4. Open the Actions tab again. `Intake: classification` started when `ready-for-classification` appeared.

5. Go back to the issue when it finishes.

   A second comment holds the size prediction, the route, the planning-poker examples it compared with, and a provenance block. The labels are `type:feature`, `size:medium` and `ready-for-spec`.

   Say: the agent's prediction stays in its comment. If a person replaces the size label later, that is a size override, and it counts against classification.

6. Say where the work goes next: `ready-for-spec` starts Specification. The later parts of the demonstration carry the same issue on.

When a gate rejects an agent's output during the session, the issue ends with `escalate to human` and the escalation record instead. Show the record, then resume by replacing `escalate to human` with the trigger label. The workflow starts again.

## Skills and MCP in headless mode

The question was whether Copilot CLI in prompt mode (`copilot -p`) loads the repository's custom agents, skills and MCP configuration in a folder it has not been told to trust.

It was measured on 2026-12-11 with Copilot CLI 1.0.20 on Windows 11, in a new git repository that was not in the CLI's trusted folders. The repository had a custom agent in `.github/agents/`, a skill in `.github/skills/` and one MCP server in `.mcp.json` and in `.github/mcp.json`. `--log-level debug` showed what was loaded.

| Run | Custom agent | Skill | MCP server |
| --- | --- | --- | --- |
| `-p` with `--agent`, without `--allow-all-tools` | Loaded: the answer followed the agent's instructions | Loaded: listed and used | Not loaded: no MCP configuration in the log |
| `-p` with `--allow-all-tools`, `.mcp.json` present | Not checked | Not checked | Loaded: `Loaded workspace MCP config from ...\.mcp.json` |
| `-p` with `--allow-all-tools`, `.github/mcp.json` only | Not checked | Not checked | Not loaded |

So in 1.0.20, repository agents and skills load in prompt mode without trust. The repository's MCP configuration loads only with `--allow-all-tools` (or `COPILOT_ALLOW_ALL=true`), and only from `.mcp.json`. 1.0.20 has no `--trust-folder` flag. The [toolchain research](../../docs/research/participant-toolchain.md) quotes later documentation that names `--trust-folder` and `.github/mcp.json`. Neither was tried. The runs were not repeated on a Linux runner. The workflows print `copilot --version`, so the first real run records the version it used.

What was done about it: the Intake agents need no skill and no MCP server. They read the ticket file and the planning-poker examples and write one JSON file. The workflows do not pass `--allow-all-tools`. They allow reading and writing files, deny shell and URL access, and turn off the built-in GitHub MCP server. No MCP server is loaded, and the only way a label moves is through the gate. A later part of the demonstration that needs an MCP server has to pass `--allow-all-tools` or a trust flag, and put the server in `.mcp.json`.

## Runs

No run has been made in a demo repository. The runner and the lint are tested with stand-ins for `gh` and `copilot`. The first real run should be recorded here: the repository, the date, the Copilot CLI version, the labels the issue ended with, and the links to the two workflow runs.

## Tests

```bash
bash workshop/demo/tests/demo-test.sh
```

The test calls no model and no GitHub. A stand-in `gh` answers `gh issue view` with a recorded issue and logs every other call, and a stand-in `copilot` writes a recorded output. It covers:

- the prepared issue through triage to `ready-for-classification` and `type:feature`, with the comment posted before the labels move,
- classification to `size:medium` and `ready-for-spec`,
- malformed output from either agent, and an agent that writes nothing, ending on `escalate to human` with no state label advanced,
- an issue that is not eligible, which is left alone,
- an agent that edits the mirrored ticket's labels, which has no effect,
- issue text holding shell syntax, which runs nothing,
- the labels `labels.sh` creates,
- the lint on the two workflows and on three workflows that break its rules.
