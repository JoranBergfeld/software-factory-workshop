# Instructor demonstration

The instructor pastes a prepared issue into a GitHub demo repository, and the factory carries it from Intake to a merged pull request with nobody playing the trigger. GitHub Actions workflows run the agents from the labs with headless Copilot CLI. State labels carry the handoffs between activities on the issue, and pull request events carry Review. The labs' own deterministic checks decide every label change and the merge.

This page covers two parts of the demonstration. The first goes from the pasted issue to `ready-for-spec`. The second goes on from `ready-for-spec`: Specification drafts and graduates a spec, Build opens a pull request, Review runs its checks and its agent, and the pull request merges under an auto-merge policy, which sets `ready-for-deploy`. Deploy, and Operate filing a new issue, are added to this folder later.

Every activity in the second part runs at its highest defined maturity step, for the demonstration's category of work, a medium feature, which a person pre-authorized in the files in [policy/](policy/). Required checks still block a merge, decisions a person owns still wait for a person, and `escalate to human` still stops the work.

The workflows in this folder are not active in the workshop repository. They run only once they are copied into the demo repository's `.github/workflows/`.

| Path | What it is |
| --- | --- |
| [issue/title.txt](issue/title.txt) | The title of the prepared issue |
| [issue/body.md](issue/body.md) | The body of the prepared issue |
| [workflows/intake-triage.yml](workflows/intake-triage.yml) | Runs triage when an issue gets `needs-triage` |
| [workflows/intake-classification.yml](workflows/intake-classification.yml) | Runs classification when an issue gets `ready-for-classification` |
| [workflows/specification-spec-writing.yml](workflows/specification-spec-writing.yml) | Runs `to-spec` and `spec-critic`, then graduation, when an issue gets `ready-for-spec` |
| [workflows/build-implementation.yml](workflows/build-implementation.yml) | Runs the implementation agent when an issue gets `ready-for-build`, and opens the pull request |
| [workflows/review.yml](workflows/review.yml) | Runs the checks, the review agent, the risk assessment and the merge check on the events of a candidate's pull request |
| [policy/graduation-policy.yml](policy/graduation-policy.yml) | Pre-authorizes graduation in Specification for `feature/medium` |
| [policy/build-policy.yml](policy/build-policy.yml) | The category whose tickets start the implementation agent by themselves |
| [policy/merge-policy.yml](policy/merge-policy.yml) | The merge check's policy: the required checks, and `feature/medium` merging without approval up to medium risk |
| [agents/implementation-config/SKILL.md](agents/implementation-config/SKILL.md) | The implementation agent's configuration for the demonstration's change |
| [run-activity.sh](run-activity.sh), [run-activity.ps1](run-activity.ps1) | What the workflows run, in its bash version: it mirrors the issue into the Markdown tracker, runs the agents, runs the labs' commands on what they left and brings the issue and the pull request in line |
| [labels.sh](labels.sh), [labels.ps1](labels.ps1) | Creates the labels in the demo repository |
| [workflow-lint.sh](workflow-lint.sh), [workflow-lint.ps1](workflow-lint.ps1) | The lint that keeps issue and pull request text out of the workflows' commands |
| [tests/](tests/) | The tests of the runner, the policies and the lint, with recorded agent output |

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
3. `git checkout -- .` undoes any change the agent made to files in the repository, so the check that runs next is the one in the commit.
4. `run-activity.sh apply` puts the mirrored ticket back as it was before the agent ran and runs the schema check on the agent's output. It posts what the check wrote as one issue comment, then adds and removes labels on the issue until they match the ticket. Labels move last, because a label starts the next workflow.

A schema check failure follows the [escalation contract](../escalation/README.md). `escalate to human` replaces the trigger label, no state label advances, and the escalation record is posted. A failed Copilot run ends the same way: the schema check finds no output file and escalates. The workflow run stays green and shows a warning. A person resumes the issue by replacing `escalate to human` with the trigger label, and that `labeled` event starts the workflow again.

Labels that the workflow sets with `github.token` would start no other workflow: GitHub does not start workflows from events that `GITHUB_TOKEN` causes. The apply step therefore uses the `FACTORY_TOKEN` secret.

The mirror step also copies the issue's comments into the ticket. A comment the factory posted starts with the tracker's own `### <author>, <time>` heading, so the labs' commands read it back as they wrote it. That is how Review's round limit counts rounds across workflow runs.

### Specification, Build and Review

The second part uses the same runner and the same order: mirror, agent, undo, apply. In the apply step the labs' own commands decide on what the agents left, and the agents never move a label.

| Workflow | Starts on | The agents | What decides | What it leaves on GitHub |
| --- | --- | --- | --- | --- |
| `Specification: spec writing` | `ready-for-spec` | `to-spec` drafts the spec into the ticket, then `spec-critic` comments on it | [graduate.sh](../specification/spec-writing/checks/graduate.sh) with [policy/graduation-policy.yml](policy/graduation-policy.yml): the build-ready check passes, the critique finds every criterion verifiable, and the category is granted | The spec in the issue body, one comment with the critique and the graduation, and `ready-for-build` |
| `Build: implementation` | `ready-for-build`, for the categories in [policy/build-policy.yml](policy/build-policy.yml) | The implementation agent, through the Build lab's [implement.sh](../build/implementation/samples/implement.sh) and the configuration in [agents/implementation-config/](agents/implementation-config/SKILL.md) | [handoff.sh](../build/implementation/checks/handoff.sh): a candidate with commits of its own and a change under `tests/` | The handoff comment, `ready-for-review`, the branch `candidate/<n>` and a pull request into `main` whose body links to the issue |
| `Review` | A pull request from `candidate/<n>` into `main`: opened, pushed to, or reviewed | `candidate-review` writes its findings | The checks runner, the findings check, the risk assessment and [merge-gate.sh](../review/review/checks/merge-gate.sh) with [policy/merge-policy.yml](policy/merge-policy.yml) | One commit status per check (`factory/tests`, `factory/coverage`, `factory/security`), one comment on the issue and on the pull request, and on a merge `ready-for-deploy` |

What each workflow does when a command says no:

- Graduation refused, a draft missing or no critique of this draft: `escalate to human` replaces `ready-for-spec`, with the three-part record. The demonstration runs one round between `to-spec` and `spec-critic` and does not use Specification's round limit. A person approves the spec by replacing `escalate to human` with `ready-for-build`, or asks for a new draft with `ready-for-spec`.
- The implementation agent escalates with its own record, or ends without a candidate the handoff command accepts: `escalate to human` replaces `ready-for-build`, and nothing is pushed. A ticket outside the build policy's category stays on `ready-for-build` for a developer, and the run log says so.
- A failed required check or a blocking finding: the merge check sends the issue back to `ready-for-build` with the findings, which starts Build again on the same branch and pull request. After Review's round limit the issue escalates. A malformed findings file escalates at once.
- A change on a risk path is high risk and waits: no label moves. An approving review of the pull request's head commit on GitHub counts as the approval, as `approve.sh` does locally, and the review event runs the workflow again.
- When the merge check accepts the change, the runner merges the pull request on GitHub with `gh pr merge --match-head-commit <revision>`, so GitHub merges only the revision the checks ran on. If GitHub refuses, no label moves and the run fails.

The issue shows what Deploy needs: the comment from the checks runner names the revision and each check's result, and the merge check's provenance block names the accepted revision with `decision: ready-for-deploy`. The last line of that comment says which pull request merged it.

Review resumes differently from the activities that start on a label, because it starts on pull request events. After an escalation in Review, replace `escalate to human` with `ready-for-review` on the issue, then open the pull request's last `Review` run and choose Re-run all jobs.

The Review workflow checks out `main`, never the pull request, so the runner, the checks, the policies and the risk-path list come from `main`. The checks step builds and tests the candidate's code, so that step gets no secret. Code that runs there could still change files that a later step of the same job reads. The demonstration accepts that, because the candidate comes from the factory's own agent and the repository is private. A repository that takes pull requests from other people needs the checks in a separate job. GitHub also runs the workflow file as it is on the pull request's branch. The implementation agent's limits keep it out of `.github/`.

Anyone who can comment on a demo issue can write a comment that starts with a heading such as `### merge-gate, ...`, and the commands would read it as one of theirs. Keep the demo repository private, with only the people running the demonstration as collaborators.

### Issue text is data

The title and body reach the agent only through the ticket file. No workflow names `github.event.issue.title`, `github.event.issue.body` or any other field that carries text someone typed, and no `run:` block holds a `${{ }}` expression. Values such as the issue number reach a step through `env:` and are read as `"$ISSUE"`. `run-activity.sh` checks that the issue number is digits only. The same holds for a pull request: the Review workflow passes only its number, and the runner reads the branch name with `gh pr view` and accepts only `candidate/<digits>`. A pull request's title is passed to `gh pr create` as one argument and never through a shell.

`workflow-lint.sh` enforces these rules on every file in `workflows/`, together with a top-level `permissions:` block, and the test runs it. To lint a workflow by hand:

```bash
bash workshop/demo/workflow-lint.sh workshop/demo/workflows/*.yml
```

```powershell
pwsh workshop/demo/workflow-lint.ps1 (Get-ChildItem workshop/demo/workflows/*.yml)
```

### Permissions

Every workflow declares `contents: read` and `issues: read` for `github.token`, and the Review workflow also `pull-requests: read`. Checkout, the mirror step and the download of CodeQL use it. Every checkout sets `persist-credentials: false`, so no token sits in `.git/config` while an agent runs. Copilot, the label changes, the push of `candidate/<n>`, the pull request, the commit statuses and the merge use the `FACTORY_TOKEN` secret, through `gh` and through `gh` as git's credential helper.

## Setup

The demo repository is a copy of this repository: the agents read eShop's code, and the checks and the runner live under `workshop/`. Run these steps once, before the session, on a machine with `git` and `gh` signed in to the account that will own the demo repository.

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
   - the repository permissions Issues, Contents, Pull requests and Commit statuses, each Read and write,
   - the account permission Copilot Requests.

   Headless Copilot CLI signs in with this token. Classic tokens (`ghp_`) are not accepted by Copilot CLI. The token is also what moves the labels, pushes `candidate/<n>`, opens and merges the pull request and sets the commit statuses, so one token both spends your Copilot requests and changes the repository. The agent step gets it only as `COPILOT_GITHUB_TOKEN`, with shell and the GitHub MCP server denied and the value redacted from tool output. To keep the two apart, create a second token without Copilot Requests and use it in the apply steps' `GH_TOKEN`. In the Build workflow the agent runs `dotnet` and `bash`, and the commands it runs inherit the agent step's environment, `COPILOT_GITHUB_TOKEN` included. That is one more reason for the second token.

4. Store the token as the repository secret `FACTORY_TOKEN`.

   ```bash
   gh secret set FACTORY_TOKEN --repo <owner>/eshop-factory-demo
   ```

   Paste the token when `gh` asks for it. `gh secret list --repo <owner>/eshop-factory-demo` should list `FACTORY_TOKEN`.

5. Clone the demo repository and install the agents and the workflows into it.

   ```bash
   git clone https://github.com/<owner>/eshop-factory-demo.git
   cd eshop-factory-demo
   mkdir -p .github/agents .github/skills/to-spec .github/skills/implementation-config .github/instructions
   cp workshop/intake/triage/samples/triage.agent.md .github/agents/triage.agent.md
   cp workshop/intake/classification/samples/classification.agent.md .github/agents/classification.agent.md
   cp workshop/specification/spec-writing/samples/spec-critic.agent.md .github/agents/spec-critic.agent.md
   cp workshop/specification/spec-writing/samples/to-spec/SKILL.md .github/skills/to-spec/SKILL.md
   cp workshop/build/implementation/samples/implementation.agent.md .github/agents/implementation.agent.md
   cp workshop/demo/agents/implementation-config/SKILL.md .github/skills/implementation-config/SKILL.md
   cp workshop/review/review/samples/candidate-review.agent.md .github/agents/candidate-review.agent.md
   cp workshop/review/review/samples/review.instructions.md .github/instructions/review.instructions.md
   cp workshop/review/review/samples/required/coverage.sh workshop/review/review/samples/required/security.sh workshop/review/review/checks/required/
   cp workshop/demo/workflows/*.yml .github/workflows/
   git add .github workshop/review/review/checks/required
   git commit -m "Install the agents, checks and workflows for the demonstration"
   git push
   ```

   You should see five workflows in the repository's Actions tab, with no runs yet: `Intake: triage`, `Intake: classification`, `Specification: spec writing`, `Build: implementation` and `Review`. The push of `main` itself starts no `Review` run, because `Review` starts only on pull request events.

6. Create the labels.

   ```bash
   bash workshop/demo/labels.sh
   ```

   ```powershell
   pwsh workshop/demo/labels.ps1
   ```

   You should see one line per label. `gh label list` shows `needs-triage`, `ready-for-classification`, the three size labels, the route labels, `escalate to human`, `cross-cutting` and the three type labels.

7. Optional: pin the Copilot CLI version. The workflows install `@github/copilot@latest` unless the repository variable `COPILOT_CLI_VERSION` names a version.

   ```bash
   gh variable set COPILOT_CLI_VERSION --body 1.0.20 --repo <owner>/eshop-factory-demo
   ```

8. Optional: make GitHub enforce the required checks as well as the merge check. In Settings, Rules, Rulesets, create a branch ruleset for `main` with Require status checks to pass and the checks `factory/tests`, `factory/coverage` and `factory/security`. Leave Require a pull request before merging off, or set its required approvals to 0: the merge check's policy decides when an approval is needed.

   You should see the ruleset listed as Active. `gh pr merge` then fails on a pull request whose statuses are not all green, whatever the runner decided.

## Script

1. Open the demo repository's Issues tab and choose New issue. Paste the title from [issue/title.txt](issue/title.txt) and the body from [issue/body.md](issue/body.md). Add the label `needs-triage` and submit. From a terminal the same is:

   ```bash
   gh issue create --title "$(cat workshop/demo/issue/title.txt)" --body-file workshop/demo/issue/body.md --label needs-triage
   ```

   ```powershell
   gh issue create --title (Get-Content workshop/demo/issue/title.txt -Raw).Trim() --body-file workshop/demo/issue/body.md --label needs-triage
   ```

   Say: nobody runs triage now. The label is the trigger.

2. Open the Actions tab. `Intake: triage` is running for the issue.

   Show the step that runs the agent. Its command line holds the issue number and nothing from the issue's text.

3. Go back to the issue when the run finishes, after one to three minutes.

   The issue has a comment from the schema check with a provenance block (`schema-gate: passed`, `decision: ready-for-classification`) and the labels `ready-for-classification` and `type:feature`. `needs-triage` is gone.

4. Open the Actions tab again. `Intake: classification` started when `ready-for-classification` appeared.

5. Go back to the issue when it finishes.

   A second comment holds the size prediction, the route, the planning-poker examples it compared with, and a provenance block. The labels are `type:feature`, `size:medium` and `ready-for-spec`.

   Say: the agent's prediction stays in its comment. If a person replaces the size label later, that is a size override, and it counts against classification.

6. Say where the work goes next: `ready-for-spec` starts Specification.

The second part follows on from step 6 with no one touching the issue. Before it starts, open [policy/](policy/) in the workshop repository and show the three files. Say: a person granted these for one category of work, a medium feature. Every activity from here runs at its highest maturity step for that category. The checks still block, and the decisions a person owns still wait for a person.

7. Open the Actions tab. `Specification: spec writing` started when `ready-for-spec` appeared.

   Show the step that runs `to-spec` and `spec-critic`. Like the Intake steps, its command lines hold the issue number and nothing else.

8. Go back to the issue when the run finishes, after two to five minutes.

   Point at the issue body: it now ends with a `## Spec` section, with the ticket, the outcome, the boundaries and the acceptance criteria. Then point at the new comment. It holds the critique from `spec-critic`, with `Verifiable criteria: <n> of <n>`, and a comment from `spec-graduation` that starts `Graduated: feature/medium. No person approved this spec.` The labels are `ready-for-build`, `type:feature` and `size:medium`.

   Say: graduation needed all of it. The build-ready check passed, the critic found every criterion verifiable, and the category is granted in the policy. If one of them had failed, the issue would be on `escalate to human` and a person would approve the spec.

9. Open the Actions tab. `Build: implementation` started when `ready-for-build` appeared. This run takes the longest, often 10 to 30 minutes, because the agent builds eShop and runs the Catalog functional tests.

   Show the step that runs the agent. Its command line names the agent `implementation` and lists what it may and may not run: `git push` and `git commit --amend` are denied. Open [agents/implementation-config/SKILL.md](agents/implementation-config/SKILL.md) and show the paths the agent may touch.

10. Go back to the issue when the run finishes.

    Point at the comment from `implementation`, `Handed over to Review.`, with a `handoff` block that names the candidate, `candidate/<n>`, and its revision. The labels are `ready-for-review`, `type:feature` and `size:medium`. Then open the Pull requests tab. A pull request from `candidate/<n>` into `main` is open, titled `Ticket <n>: Sort catalog items by price`, and its body links to the issue.

    Say: Build ended on a contract, a candidate with its tests, and the handoff command checked it. The pull request starts Review.

11. Open the pull request's Checks tab. The `Review` workflow is running. When it finishes, after 10 to 20 minutes, the pull request shows three statuses: `factory/tests`, `factory/coverage` and `factory/security`.

12. Open the pull request's Conversation tab.

    Point at the comment from the factory. It holds four parts: the checks runner's `checks` block with the revision and each check's result, the review agent's `findings` block with its findings and whether each blocks, the risk assessment's `risk` block, and the merge check's `provenance` block with `decision: ready-for-deploy` and `auto-merge: feature/medium, risk <level>`. Its last line says which revision was accepted. The pull request is merged, and no person approved it.

13. Go back to the issue.

    The same comment is on the issue. The labels are `ready-for-deploy`, `type:feature` and `size:medium`. Point at the `revision:` line in the provenance block: that is the accepted revision, the one Deploy will roll out.

    Say: this run shows how a graduated activity behaves under its policy, and it is not the evidence that earns graduation.

14. Say where the work goes next: `ready-for-deploy` starts Deploy. The issue stays open until the rollout is verified.

When a deterministic check rejects an agent's output during the session, the issue ends with `escalate to human` and the escalation record instead. Show the record, then resume by replacing `escalate to human` with the trigger label. The workflow starts again. In Review, also re-run the pull request's last `Review` run, as [Specification, Build and Review](#specification-build-and-review) says.

When a required check fails, the pull request does not merge. The issue goes back to `ready-for-build` with the findings, and `Build: implementation` starts again on the same branch: the next push to the pull request starts `Review` again. Show the failed status on the pull request and the findings on the issue. That is the rejection path working as designed.

## Skills and MCP in headless mode

The question was whether Copilot CLI in prompt mode (`copilot -p`) loads the repository's custom agents, skills and MCP configuration in a folder it has not been told to trust.

It was measured on 2026-12-11 with Copilot CLI 1.0.20 on Windows 11, in a new git repository that was not in the CLI's trusted folders. The repository had a custom agent in `.github/agents/`, a skill in `.github/skills/` and one MCP server in `.mcp.json` and in `.github/mcp.json`. `--log-level debug` showed what was loaded.

| Run | Custom agent | Skill | MCP server |
| --- | --- | --- | --- |
| `-p` with `--agent`, without `--allow-all-tools` | Loaded: the answer followed the agent's instructions | Loaded: listed and used | Not loaded: no MCP configuration in the log |
| `-p` with `--allow-all-tools`, `.mcp.json` present | Not checked | Not checked | Loaded: `Loaded workspace MCP config from ...\.mcp.json` |
| `-p` with `--allow-all-tools`, `.github/mcp.json` only | Not checked | Not checked | Not loaded |

So in 1.0.20, repository agents and skills load in prompt mode without trust. The repository's MCP configuration loads only with `--allow-all-tools` (or `COPILOT_ALLOW_ALL=true`), and only from `.mcp.json`. 1.0.20 has no `--trust-folder` flag. The [toolchain research](../../docs/research/participant-toolchain.md) quotes later documentation that names `--trust-folder` and `.github/mcp.json`. Neither was tried. The runs were not repeated on a Linux runner. The workflows print `copilot --version`, so the first real run records the version it used.

What was done about it: the Intake agents need no skill and no MCP server. They read the ticket file and the planning-poker examples and write one JSON file. The workflows do not pass `--allow-all-tools`. They allow reading and writing files, deny shell and URL access, and turn off the built-in GitHub MCP server. No MCP server is loaded, and the only way a label moves is through the schema check. A later part of the demonstration that needs an MCP server has to pass `--allow-all-tools` or a trust flag, and put the server in `.mcp.json`.

The second part needs no MCP server either. `to-spec` is a skill, which the measurement above found loaded in prompt mode. The workflows allow each agent only the shell commands it needs, with `--allow-tool=shell(<command>:*)` patterns: `write-spec.sh` and `tracker.sh show` for `to-spec`, `tracker.sh comment` for `spec-critic`, `git diff`, `git show` and `candidate.sh show` for `candidate-review`, and the Build lab's own allow and deny lists for the implementation agent. Those patterns were not run in prompt mode. If an agent cannot run a command it needs, it leaves nothing, and the run escalates.

## Runs

No run has been made in a demo repository, for either part. No workflow in this folder has run on GitHub, no pull request was opened or merged by one, and none of the Copilot agents ran headless on the prepared issue. The runner, the policies and the lint are tested with stand-ins for `gh` and `copilot`, and with throwaway git repositories in place of GitHub. The first real run should be recorded here: the repository, the date, the Copilot CLI version, the labels the issue ended with after each workflow, the pull request, and the links to the workflow runs.

## Tests

```bash
bash workshop/demo/tests/demo-test.sh
```

With `WORKSHOP_SHELL=pwsh` in front, each test runs the PowerShell versions of the scripts instead.

The test calls no model and no GitHub. A stand-in `gh` answers `gh issue view` with a recorded issue and logs every other call, and a stand-in `copilot` writes a recorded output. It covers:

- the prepared issue through triage to `ready-for-classification` and `type:feature`, with the comment posted before the labels move,
- classification to `size:medium` and `ready-for-spec`,
- malformed output from either agent, and an agent that writes nothing, ending on `escalate to human` with no state label advanced,
- an issue that is not eligible, which is left alone,
- an agent that edits the mirrored ticket's labels, which has no effect,
- issue text holding shell syntax, which runs nothing,
- the labels `labels.sh` creates,
- the lint on the two workflows and on three workflows that break its rules.

```bash
bash workshop/demo/tests/lanes-test.sh
```

It tests the second part the same way. Its stand-in `copilot` runs one script per agent that does what the recorded agent did, and Build and Review work in a throwaway git repository whose origin is a bare repository on disk. It covers:

- a recorded spec and critique graduating to `ready-for-build`, with the spec written into the issue body before the label moves,
- a critique that finds a criterion unverifiable, a missing draft, a critique from an earlier run only, and a category the policy does not grant, each ending on `escalate to human`,
- an agent that moves a label on the mirrored ticket, which has no effect,
- a candidate handed over: `ready-for-review`, `candidate/<n>` pushed to origin, and one pull request whose body links to the issue, opened after the label moves,
- a second round after findings, which pushes to the open pull request and opens no new one,
- the implementation agent's own escalation record, no candidate, and a candidate without tests, each ending on `escalate to human` with nothing pushed,
- a ticket outside the build policy's category, which the agent does not start on,
- a clean candidate merging without approval, with the commit status of each check, the checks and findings on the issue and the pull request, and `ready-for-deploy` set after the merge,
- GitHub refusing the merge, which moves no label,
- a failed required check and a blocking finding, which go back to `ready-for-build` and do not merge,
- a change on a risk path, which waits for approval, and an approving review on GitHub of the head commit, which merges it, while an approval of an older commit does not,
- malformed findings and Review's round limit, counted from comments on the issue, ending on `escalate to human`,
- a pull request that is not a candidate's, and an escalated issue, which are left alone,
- the three policy files, the three workflows, the lint, and that the checks step gets no secret.
