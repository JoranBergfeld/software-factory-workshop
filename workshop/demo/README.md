# Instructor demonstration

The instructor pastes a prepared issue into a GitHub demo repository, and the factory carries it from Intake to a verified rollout in Azure with nobody playing the trigger. Then the instructor triggers a prepared fault. The alert it raises starts Operate, which restores the known-good revision and files a prevention issue, and that issue starts Intake again. GitHub Actions workflows run the agents from the labs with headless Copilot CLI. State labels carry the handoffs between activities on the issue, pull request events carry Review, and an Azure Monitor alert starts Operate. The labs' own deterministic checks decide every label change, the merge, every traffic change and the rollback.

The demonstration has three parts. The first goes from the pasted issue to `ready-for-spec`. The second goes on from `ready-for-spec`: Specification drafts and graduates a spec, Build opens a pull request, Review runs its checks and its agent, and the pull request merges under an auto-merge policy, which sets `ready-for-deploy`. The third rolls the accepted revision out and closes the issue with the rollout evidence, then runs the incident and ends with Intake on an issue no person wrote.

To prepare a delivery, follow [Setup](#setup) once, then the [rehearsal checklist](#rehearsal-checklist) before each delivery. The [script](#script) is what to do and say on the day, [Placing the demonstration](#placing-the-demonstration) says where it fits in the session, and [Reset between deliveries](#reset-between-deliveries) puts the repository and Azure back afterwards.

Every activity from the second part on runs at its highest defined maturity step, for the demonstration's category of work, a medium feature, and its incident class, checkout 5xx on the Ordering API. A person pre-authorized both in the files in [policy/](policy/). Required checks still block a merge, inconclusive rollout evidence still holds, decisions a person owns still wait for a person, and `escalate to human` still stops the work.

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
| [workflows/deploy-rollout.yml](workflows/deploy-rollout.yml) | Deploys the accepted revision and rolls it out when an issue gets `ready-for-deploy` |
| [workflows/operate-incident.yml](workflows/operate-incident.yml) | Runs Operate when the checkout alert fires: investigation, mitigation and the prevention handoff |
| [policy/graduation-policy.yml](policy/graduation-policy.yml) | Pre-authorizes graduation in Specification for `feature/medium` |
| [policy/build-policy.yml](policy/build-policy.yml) | The category whose tickets start the implementation agent by themselves |
| [policy/merge-policy.yml](policy/merge-policy.yml) | The merge check's policy: the required checks, and `feature/medium` merging without approval up to medium risk |
| [policy/deploy-policy.yml](policy/deploy-policy.yml) | The category the demonstration rolls out by itself, the standing grants to widen and to roll back, and the traffic steps |
| [policy/rollback-policy.yml](policy/rollback-policy.yml) | Pre-authorizes rollback for the incident class `checkout-5xx` on `ordering-api` |
| [agents/implementation-config/SKILL.md](agents/implementation-config/SKILL.md) | The implementation agent's configuration for the demonstration's change |
| [run-activity.sh](run-activity.sh), [run-activity.ps1](run-activity.ps1) | What the issue and pull request workflows run: it mirrors the issue into the Markdown tracker, runs the agents, runs the labs' commands on what they left and brings the issue and the pull request in line |
| [run-operate.sh](run-operate.sh), [run-operate.ps1](run-operate.ps1) | What the Operate workflow runs: it reads the alert, opens the incident issue, runs the incident-response agent, runs the Operate lab's commands on what it left and files the prevention issue |
| [catalog-probe.sh](catalog-probe.sh), [catalog-probe.ps1](catalog-probe.ps1) | The rollout's probe: asks a revision of the Catalog API for items sorted by price |
| [connect-azure.sh](connect-azure.sh), [connect-azure.ps1](connect-azure.ps1) | Connects the demo environment in Azure to the demo repository |
| [trigger-fault.sh](trigger-fault.sh), [trigger-fault.ps1](trigger-fault.ps1) | Triggers the prepared checkout fault |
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

### Deploy

`Deploy: rollout` starts on `ready-for-deploy` and runs no agent. Deployment, rollout verification and release control are the Deploy lab's commands, which are deterministic, run at their highest maturity steps under [policy/deploy-policy.yml](policy/deploy-policy.yml). The workflow signs in to Azure, then:

1. `run-activity.sh mirror deployment <n>` mirrors the issue as the other workflows do. The issue must be a category the deploy policy names, `feature/medium`; any other stays on `ready-for-deploy` for a developer.
2. `run-activity.sh apply deployment <n>` reads the accepted revision from the merge check's last provenance block with `decision: ready-for-deploy`, and checks that it is a commit on `main`. It builds that commit's Catalog API with the Deploy lab's [deploy-revision.sh](../deploy/deployment/samples/deploy-revision.sh) and deploys it as the revision `catalog-api--t<n>-<first 7 characters of the commit>`, with no traffic. Then it runs the lab's [rollout.sh](../deploy/release-control/samples/rollout.sh) with `--auto widen,rollback` and the steps 10, 50 and 100%. At each step the evidence collector runs [catalog-probe.sh](catalog-probe.sh) ten times against the new revision's own address and reads its requests from Azure Monitor, and the lab's release policy decides.
3. The runner posts the deployment, the grants and the rollout's comment to the issue as one comment, then moves the labels. A rollout that widened to 100% closed the ticket in the tracker, and the runner then closes the issue.

The probe asks `GET /api/catalog/items?api-version=2.0&sort=price-asc&pageSize=10` and passes on a 200 with items in ascending price. That is the first acceptance criterion of the prepared issue, so the rollout evidence is about the change. A revision without the change ignores `sort` and lists items by name, and the probe fails on it.

| Rollout outcome | The issue |
| --- | --- |
| Widened at every step | Closed, with a comment that has the decision at each step and the evidence at 100%. `ready-for-deploy` is removed. |
| Held, because the evidence is missing or inconclusive | Open on `ready-for-deploy`, with a comment that says why. The new revision keeps its exposure. |
| Rolled back, because a probe failed or the 5xx share was over the limit | Open on `ready-for-deploy`, with the outcome. The revision is deactivated and is not deployed again: the change needs a new accepted revision. |
| The deployment or a traffic change failed after Deploy's retry limit | `escalate to human` replaces `ready-for-deploy`, with the three-part record. |

After a hold, run the rollout again by removing `ready-for-deploy` from the issue and adding it back, or with Re-run all jobs on the run. The runner finds the revision in Azure, does not build it again, and goes on from its exposure.

The demonstration rolls out the Catalog API only. The prepared issue also changes the web app's catalog page, and the web app keeps the image that `aspire deploy` built during provisioning. The demo environment splits traffic for one service, and the probe checks the API's acceptance criterion. Say so if someone asks where the sort control is.

### Operate

`Operate: incident` starts on the `repository_dispatch` event `checkout-5xx`. The `checkout-5xx` alert from provisioning calls its action group `ag-checkout`, which calls the Logic App `la-checkout-dispatch`, which sends that event to the demo repository. [connect-azure.sh](connect-azure.sh) sets up the Logic App. The event carries nothing the workflow uses: [run-operate.sh](run-operate.sh) reads the alert and the telemetry from Azure itself.

The incident record is the Operate lab's, a Markdown file on the runner, kept by [incident.sh](../operate/incident.sh). The runner mirrors it to an incident issue on GitHub, labelled `incident` and the record's state label, and posts the record's new comments there after each phase. The workflow runs these steps:

1. `open` reads the latest firing of `checkout-5xx` and the live telemetry with the Operate lab's [read-live-telemetry.sh](../operate/investigation/checks/read-live-telemetry.sh). An alert that has resolved, or already has an incident issue, is left alone, so the relay's second dispatch, when the alert resolves, does nothing. It opens the incident record and the incident issue on `ready-for-investigation`.
2. `agent investigate` runs the lab's [incident-response](../operate/samples/incident-response.agent.md) agent with `Investigate incident <n>.` It may read files, write its diagnosis file, and run the two telemetry readers and `incident.sh show`, `labels` and `field`.
3. The workflow undoes the agent's changes to the repository. `apply investigate` puts the incident record back, reads the telemetry from Azure again so the diagnosis is checked against Azure's data and not against files the agent could write, and runs the lab's [diagnosis-check.sh](../operate/investigation/checks/diagnosis-check.sh). When it proposes a rollback and [policy/rollback-policy.yml](policy/rollback-policy.yml) grants `auto-rollback: checkout-5xx on ordering-api`, the runner replaces `rollback-proposed` with `rollback-approved` and records that no person approved it.
4. `agent mitigate` runs the agent with `Mitigate incident <n>.` Its only commands are the Azure rollback tool, [rollback-azure.sh](../operate/mitigation/checks/rollback-azure.sh), and the recovery check, [recovery-check.sh](../operate/mitigation/checks/recovery-check.sh), with `ORDERING_API_URL` set to the Azure address. It has no write tool, so the record changes only through those two commands. The recovery check runs the same two-product checkout probe that failed. `apply mitigate` escalates if the agent stopped before either command.
5. `agent hand-off` runs the agent with `Hand off prevention for incident <n>.`, which writes the follow-up draft. After the undo, `apply hand-off` files it with the lab's tracker write action, [file-follow-up.sh](../operate/prevention-handoff/checks/file-follow-up.sh), and creates the prevention issue on GitHub from the ticket it wrote, with `needs-triage`. The issue links to the incident issue, and its evidence names the workflow run whose `incident-evidence` artifact holds the telemetry and the diagnosis. The incident issue gets a comment with the prevention issue's number and closes.

The prevention issue is created with `FACTORY_TOKEN`, so its `needs-triage` starts `Intake: triage`.

| Where Operate stops | The incident issue |
| --- | --- |
| The diagnosis is inconclusive or cites ids the telemetry does not have | `escalate to human` replaces `ready-for-investigation`, with the record. No rollback is proposed. |
| The rollback policy does not cover the incident | `rollback-proposed`, with a comment that the rollback waits for a person |
| The rollback fails, or the probe still fails after it | `escalate to human`, with the record. Operate's limit is 0: no second recovery action. |
| The follow-up draft fails the tracker write action's check | `escalate to human` replaces `recovered`. No prevention issue is filed. |

The demonstration does not resume an incident by relabelling, as the work issue does: no workflow starts on the incident labels. A person finishes an escalated incident by hand with the [Operate lab](../operate/README.md)'s commands, which the record names.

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

Every workflow declares `contents: read` for `github.token`, the issue workflows `issues: read`, and the Review workflow also `pull-requests: read`. `Deploy: rollout` and `Operate: incident` also declare `id-token: write`, which lets `azure/login` sign in to Azure with OpenID Connect as the app registration `eshop-factory-demo`. Checkout, the mirror step and the download of CodeQL use it. Every checkout sets `persist-credentials: false`, so no token sits in `.git/config` while an agent runs. Copilot, the label changes, the push of `candidate/<n>`, the pull request, the commit statuses, the merge, the closing of an issue and the incident and prevention issues use the `FACTORY_TOKEN` secret, through `gh` and through `gh` as git's credential helper.

In `Operate: incident` the agent runs in the same job as the Azure sign-in, and the Azure CLI keeps its token in the runner's home folder, which the agent's read tool can reach. Its shell commands are limited to the Operate lab's commands, and it has no URL access. The rollback and the recovery check run as the identity, whose roles are limited to the demo resource group.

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
   cp workshop/operate/samples/incident-response.agent.md .github/agents/incident-response.agent.md
   cp workshop/review/review/samples/review.instructions.md .github/instructions/review.instructions.md
   cp workshop/review/review/samples/required/coverage.sh workshop/review/review/samples/required/security.sh workshop/review/review/checks/required/
   cp workshop/demo/workflows/*.yml .github/workflows/
   git add .github workshop/review/review/checks/required
   git commit -m "Install the agents, checks and workflows for the demonstration"
   git push
   ```

   You should see seven workflows in the repository's Actions tab, with no runs yet: `Intake: triage`, `Intake: classification`, `Specification: spec writing`, `Build: implementation`, `Review`, `Deploy: rollout` and `Operate: incident`. The push of `main` itself starts no `Review` run, because `Review` starts only on pull request events.

6. Create the labels.

   ```bash
   bash workshop/demo/labels.sh
   ```

   ```powershell
   pwsh workshop/demo/labels.ps1
   ```

   You should see one line per label. `gh label list` shows `needs-triage`, `ready-for-classification`, the three size labels, the route labels, `escalate to human`, `cross-cutting`, the three type labels, `incident` and the six incident state labels from `ready-for-investigation` to `follow-up-filed`.

7. Optional: pin the Copilot CLI version. The workflows install `@github/copilot@latest` unless the repository variable `COPILOT_CLI_VERSION` names a version.

   ```bash
   gh variable set COPILOT_CLI_VERSION --body 1.0.20 --repo <owner>/eshop-factory-demo
   ```

8. Optional: make GitHub enforce the required checks as well as the merge check. In Settings, Rules, Rulesets, create a branch ruleset for `main` with Require status checks to pass and the checks `factory/tests`, `factory/coverage` and `factory/security`. Leave Require a pull request before merging off, or set its required approvals to 0: the merge check's policy decides when an approval is needed.

   You should see the ruleset listed as Active. `gh pr merge` then fails on a pull request whose statuses are not all green, whatever the runner decided.

9. Mark the starting point, so that [Reset between deliveries](#reset-between-deliveries) can put `main` back.

   ```bash
   git tag demo-start
   git push origin demo-start
   ```

   You should see `demo-start` in `git ls-remote --tags origin`.

10. Provision the demo environment in Azure, from the demo repository's checkout in the workshop dev container, signed in with `az login`. It is the environment from [workshop/azure/](../azure/README.md), owned by the instructor.

    ```bash
    bash workshop/azure/provision.sh
    ```

    ```powershell
    pwsh workshop/azure/provision.ps1
    ```

    You should see a last line that starts with `PROVISIONED:` and ends with `checkout-2 takes all traffic; checkout-3 is ready to deploy`. It takes most of an hour, so do it the day before.

11. Create a second fine-grained token for the alert relay, owned by your account, with repository access to `<owner>/eshop-factory-demo` only and the repository permission Contents, Read and write. The relay sends the `repository_dispatch` event with it, which needs that permission. Then connect Azure to the repository:

    ```bash
    DEMO_DISPATCH_TOKEN=<the token> bash workshop/demo/connect-azure.sh --repo <owner>/eshop-factory-demo
    ```

    ```powershell
    $env:DEMO_DISPATCH_TOKEN = '<the token>'; pwsh workshop/demo/connect-azure.ps1 --repo <owner>/eshop-factory-demo
    ```

    You should see the steps `1/5` to `5/5` and a last line that starts with `CONNECTED:`. `gh secret list` now also lists `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID`, and `gh variable list` lists `AZURE_RESOURCE_GROUP`.

    The script gives the Catalog API external ingress, so the probe reaches each revision from a GitHub runner. eShop's Catalog API has endpoints that change items and need no sign-in, so anyone who finds the address can change the demo catalog until teardown. The Logic App holds the dispatch token as a secure parameter, and anyone who can read the Logic App's definition in the resource group can use it to start workflows in the demo repository. Both are accepted for a demonstration environment that lives for a day; teardown deletes both.

    Creating the app registration needs the right to register applications in the tenant, which most tenants give every user. If `az ad app create` is refused, ask a tenant administrator to create it and run the script again: it uses an existing `eshop-factory-demo`.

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

   The issue has a comment from the schema check with a provenance block (`schema-check: passed`, `decision: ready-for-classification`) and the labels `ready-for-classification` and `type:feature`. `needs-triage` is gone.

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

The third part follows on from step 14, again with no one touching the issue.

15. Open the Actions tab. `Deploy: rollout` started when `ready-for-deploy` appeared. Show the step that deploys and rolls out: its log names the accepted revision from the provenance block, builds it, and prints a line that starts with `DEPLOYED: catalog-api--t<n>-<commit>` and ends with `0% of traffic; <the provisioned revision> keeps 100%`. The run takes 10 to 15 minutes: the build and push of the Catalog API's image, then three traffic steps that each wait two minutes for Azure Monitor.

    Say: no agent runs in Deploy. Deployment, rollout verification and release control are the Deploy lab's commands. The grants in `policy/deploy-policy.yml` let them widen and roll back without asking anyone.

16. While it runs, open `catalog-api` in the Azure portal, then Revisions and replicas. The new revision has 10% of the traffic, then 50%, then 100%.

17. Go back to the issue when the run finishes. It is closed, and `ready-for-deploy` is gone. Point at the new comment: `Deployed the accepted revision <commit> as catalog-api--t<n>-<commit>`, the line with the grants `widen,rollback`, and the rollout's `Rolled out. catalog-api--t<n>-<commit> has 100% of the traffic.` Its table has `WIDEN` at 10, 50 and 100%, and the health evidence at 100% shows 10 of 10 probes passed and the requests Azure Monitor counted for that revision.

    Say: the issue closed on evidence about this revision. At each step the probe asked the new revision, through its own address, for items sorted by price. Missing or inconclusive evidence would have held the rollout, and the issue would still be open.

18. Trigger the prepared fault, from a terminal in the demo repository's checkout, signed in to Azure.

    ```bash
    bash workshop/demo/trigger-fault.sh
    ```

    ```powershell
    pwsh workshop/demo/trigger-fault.ps1
    ```

    You see `DEPLOYED: ordering-api--checkout-3 takes 100% of traffic`, three lines `FAIL: POST /api/orders/draft answered 500`, and a last line that starts with `FAULT:`.

    Say: this is the one thing a person does in this part. `checkout-3` is a prepared faulty revision of the Ordering API. It prices a basket of one product, which is what its deploy checked, and throws on a basket of two. It has nothing to do with the change that just rolled out.

19. Wait about five minutes for the alert, then open the Actions tab. `Operate: incident` is running, started by the event `repository_dispatch`. In the portal, Monitor > Alerts lists `checkout-5xx` as fired.

    Say: nobody started this run. The alert called its action group, and the action group called GitHub.

20. Open the Issues tab. A new issue, `Incident: Checkout 5xx on ordering-api`, has the labels `incident` and `ready-for-investigation`, and its body has the alert's id, the endpoint and the window.

21. Follow the incident issue while the run goes on, for 5 to 15 minutes. Its comments arrive in this order:

    - the diagnosis: the failing requests to `POST /api/orders/draft`, their exceptions, revision `checkout-3`, and the proposed rollback to `checkout-2`;
    - `Rollback to checkout-2 on ordering-api approved under the standing grant`, ending `No person approved this rollback.`;
    - the rollback, `ordering-api--checkout-2 takes all traffic again`, and the recovery check, `PASS: POST /api/orders/draft answered 200` with `"revision":"checkout-2"`;
    - `Prevention issue: #<m>, on needs-triage.`

    The incident issue then closes with `follow-up-filed`.

    Say: the same probe that failed before the rollback passed after it. That is the evidence of recovery, and the agent filed nothing before it.

22. Open the prevention issue, `#<m>`. Its body has the sections What happened, Incident evidence, Mitigation, Recovery result and Prevention criterion. The incident evidence links to the incident issue and names the failing request ids. The prevention criterion says the checkout probe must pass before exposure widens on any future revision of the Ordering API.

23. Open the Actions tab. `Intake: triage` is running for the prevention issue, because it was created with `needs-triage`.

    Say: no person wrote this issue. Operate filed it, and Intake runs on it as it ran on the issue pasted at the start. The demonstration ends here.

### When the run goes another way

When a deterministic check rejects an agent's output during the session, the issue ends with `escalate to human` and the escalation record instead. Show the record, then resume by replacing `escalate to human` with the trigger label. The workflow starts again. In Review, also re-run the pull request's last `Review` run, as [Specification, Build and Review](#specification-build-and-review) says.

When a required check fails, the pull request does not merge. The issue goes back to `ready-for-build` with the findings, and `Build: implementation` starts again on the same branch: the next push to the pull request starts `Review` again. Show the failed status on the pull request and the findings on the issue. That is the rejection path working as designed.

When the rollout holds, often because Azure Monitor has not counted the probe's requests within the two minutes, the issue stays open on `ready-for-deploy` with a comment that says why. Show it: inconclusive evidence holds. Then remove `ready-for-deploy` from the issue and add it back. The next run goes on from the exposure the revision has.

When the rollout rolls back, the issue stays open with the rollback's outcome, and the new revision has no traffic. Show the evidence that failed. Go on with step 18: the fault and the incident do not depend on the rollout.

When the alert has not started `Operate: incident` ten minutes after step 18, start it from the Actions tab with Run workflow on `Operate: incident`. It reads the alert from Azure as the dispatch would. Then check the relay after the session, with the rehearsal checklist.

When Operate escalates, the incident issue carries `escalate to human` and the record. Show the record. The demonstration does not resume an incident by relabelling: finish it by hand with the commands of the [Operate lab](../operate/README.md#optional) that the record names, or end the demonstration on the record.

## Rehearsal checklist

Before each delivery, run these from the demo repository's checkout in the workshop dev container, signed in with `az login` and `gh auth login`. Each line says what you should see.

1. `gh secret list` lists `FACTORY_TOKEN`, `AZURE_CLIENT_ID`, `AZURE_TENANT_ID` and `AZURE_SUBSCRIPTION_ID`. In your GitHub settings, neither `FACTORY_TOKEN`'s token nor the dispatch token expires before the session ends, and your account has Copilot requests left for the month.
2. `git ls-remote origin main` prints the same commit as `git rev-list -n 1 demo-start`, and `gh issue list --state all` lists no issue from an earlier run.
3. `gh run list --limit 5` shows no run in progress.
4. `bash workshop/azure/checkout-probe.sh`, or `pwsh workshop/azure/checkout-probe.ps1`, prints a line that starts with `PASS:` and contains `"revision":"checkout-2"`.
5. `ORDERING_API_URL=$(bash workshop/azure/checkout-probe.sh --print-url) bash workshop/operate/mitigation/checks/checkout-probe.sh` prints `PASS: POST /api/orders/draft answered 200`: the known-good revision serves a basket of two products.
6. `bash workshop/demo/catalog-probe.sh`, or `pwsh workshop/demo/catalog-probe.ps1`, prints a line that starts with `FAIL:`. The Catalog API that serves does not have the change yet, and the probe tells the difference.
7. `az containerapp ingress traffic show --name catalog-api --resource-group rg-software-factory-workshop --output table` shows one revision at 100.
8. In the portal, Monitor > Alerts shows no `checkout-5xx` alert in the state Fired. A fired alert does not fire again until it resolves.
9. The relay reaches GitHub. Send it one request by hand:

   ```bash
   relay=$(az resource show --resource-group rg-software-factory-workshop --name la-checkout-dispatch --resource-type Microsoft.Logic/workflows --query id --output tsv)
   callback=$(az rest --method post --url "https://management.azure.com$relay/triggers/manual/listCallbackUrl?api-version=2016-06-01" --query value --output tsv)
   curl -s -X POST -H 'Content-Type: application/json' -d '{}' "$callback"
   ```

   Within a minute the Actions tab shows an `Operate: incident` run started by `repository_dispatch`. With no fired alert it ends after the first step, with `NO ALERT` or `has resolved` in its log, and opens no issue.
10. Run the whole script once, from step 1 to step 23, then [reset](#reset-between-deliveries). Record the run under [Runs](#runs). A delivery should follow a rehearsal on the same repository and environment: the spec says the demonstration is rehearsed end to end before each delivery.

## Placing the demonstration

A full run takes 60 to 100 minutes of wall-clock time, mostly Build, Review and the rollout waiting on builds and Azure Monitor. Nobody has to watch all of it. Any placement works if the issue is pasted early enough for the part you want to show live.

- At the start ("start with the end"). Paste the issue in the first minutes, show triage and classification (steps 1 to 6, about five minutes), then go on with orientation and the labs. Come back to the issue at the boundaries between lanes: the spec after the Intake lab, the pull request and its merge after Build and Review, the rollout before Deploy and Operate. Trigger the fault at the start of the Deploy and Operate block and show the incident and the second Intake run at its end or in the wrap-up. Participants then see each lane's machinery run on real triggers just before or after they build it themselves.
- In the wrap-up. Paste the issue before the session or during orientation and let it run. In the wrap-up, walk the issue's timeline from the paste to the closed rollout (steps 3 to 17, from the record), then trigger the fault live (step 18). The alert and Operate take 10 to 20 minutes, so trigger the fault at the start of the wrap-up and talk through graduation while it runs.
- Elsewhere. Before the Deploy and Operate block, the third part alone shows what that block's optional Azure walkthroughs build. Paste the issue at the start of the session so the rollout is ready by then.

Whatever the placement, say once that the run shows how graduated activities behave under their policies and is not the evidence that earns graduation. If something fails live, show the escalation record: that is the factory stopping safely. Keep the issues of the last rehearsal to show the rest from, until you reset.

## Reset between deliveries

Run these after a delivery or a rehearsal, from the demo repository's checkout, signed in to Azure and GitHub. They put Azure and the repository back where [Setup](#setup) left them, with the environment still provisioned.

1. Wait until no workflow runs: `gh run list --limit 10` shows none in progress. The prevention issue may still be on its way through Intake and further; cancel its runs with `gh run cancel <run id>`.
2. Put the known-good checkout revision back, in case Operate did not finish:

   ```bash
   bash workshop/azure/checkout-revision.sh deploy checkout-2
   ```

   ```powershell
   pwsh workshop/azure/checkout-revision.ps1 deploy checkout-2
   ```

   You should see `DEPLOYED: ordering-api--checkout-2 takes 100% of traffic`.
3. Give the Catalog API's provisioned revision all traffic again and deactivate the demonstration's revision. Its name is in the issue's deploy comment, `catalog-api--t<n>-<commit>`:

   ```bash
   DEPLOY_APP=catalog-api bash workshop/deploy/deployment/samples/deploy-revision.sh rollback --revision catalog-api--t<n>-<commit>
   ```

   ```powershell
   $env:DEPLOY_APP = 'catalog-api'; pwsh workshop/deploy/deployment/samples/deploy-revision.ps1 rollback --revision catalog-api--t<n>-<commit>
   ```

   You should see `ROLLED BACK:` with the provisioned revision at 100%. If the rollout rolled back by itself, skip this step: the provisioned revision has all traffic already.
4. Put `main` back at the starting point and delete the candidate branch:

   ```bash
   git push --force origin demo-start:main
   git push origin --delete candidate/<n>
   ```

   The prepared change is then no longer on `main`, so the next run's implementation agent starts from the same code.
5. Delete the issues of the run: the work issue, the incident issue, the prevention issue and any issue Intake made from it.

   ```bash
   gh issue delete <n> --yes
   ```

   Run it once per issue. The merged pull request stays in the Pull requests tab: GitHub does not delete pull requests. Deleting the issues also deletes their comments, including the provenance blocks the next run would otherwise read.
6. Wait until Monitor > Alerts shows `checkout-5xx` as Resolved. It resolves by itself once the checkout requests in its window stop failing, within about ten minutes of step 2.
7. Run the [rehearsal checklist](#rehearsal-checklist) before the next delivery.

To start from nothing instead, delete the demo repository with `gh repo delete <owner>/eshop-factory-demo --yes`, tear the environment down with `bash workshop/azure/teardown.sh` (or `pwsh workshop/azure/teardown.ps1`), and follow [Setup](#setup) again. Teardown also deletes the Logic App. The app registration `eshop-factory-demo` is outside the resource group and stays; delete it with `az ad app delete --id <its application id>` when you no longer give the demonstration.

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

The second and third parts need no MCP server either. `to-spec` is a skill, which the measurement above found loaded in prompt mode. The workflows allow each agent only the shell commands it needs, with `--allow-tool=shell(<command>:*)` patterns: `write-spec.sh` and `tracker.sh show` for `to-spec`, `tracker.sh comment` for `spec-critic`, `git diff`, `git show` and `candidate.sh show` for `candidate-review`, and the Build lab's own allow and deny lists for the implementation agent. In the third part, Deploy runs no agent. The incident-response agent in `Operate: incident` gets `read` and the patterns for `incident.sh show`, `labels` and `field` in every phase, the two telemetry readers and `write` to investigate, the Azure rollback tool and the recovery check to mitigate, and `write` to hand off. The mitigation runs with `ORDERING_API_URL` already set, because a pattern matches the start of a command, and a command that starts by setting a variable would not match. Those patterns were not run in prompt mode. If an agent cannot run a command it needs, it leaves nothing, and the run escalates.

## Runs

No run has been made in a demo repository, for any of the three parts, and no end-to-end run from the pasted issue to the second Intake run. No workflow in this folder has run on GitHub, no pull request was opened or merged by one, none of the Copilot agents ran headless on the prepared issue or an incident, and nothing was deployed to Azure by the demonstration. `connect-azure.sh`, `trigger-fault.sh`, the alert relay and the federated sign-in have not run against Azure or GitHub. The runners, the policies, the scripts and the lint are tested with stand-ins for `gh`, `copilot`, `az`, `dotnet` and `curl`, and with throwaway git repositories in place of GitHub.

Four things in the third part are taken from documentation and not seen working: that a fine-grained token with Contents read and write may send `repository_dispatch`; that `az monitor action-group update --add-action logicapp` takes the receiver's name, resource id and callback address in that order; that the identity's Monitoring Reader on the resource group is enough to list the subscription's alerts filtered by that group, which the live telemetry reader does; and that `dotnet publish -t:PublishContainer` builds the Catalog API's image as it builds the Ordering API's.

The first real run should be recorded here: the repository, the date, the Copilot CLI version, the labels the issue ended with after each workflow, the pull request, the rollout's revision and outcome, the incident and prevention issues, and the links to the workflow runs.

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

```bash
bash workshop/demo/tests/deploy-test.sh
```

It tests the Deploy part the same way, with a stand-in `az` that models the Catalog API's revisions and traffic and Azure Monitor's counts, a stand-in `curl` that answers as the Catalog API of each revision, and a stand-in `dotnet`. It runs the Deploy lab's real deployment script, evidence collector, release policy and rollout command. It covers:

- a healthy rollout of the accepted revision: built from that commit, deployed as `catalog-api--t7-<commit>`, widened 10, 50 and 100% under the standing grants, the evidence and the grants on the issue, and the issue closed after its labels,
- inconclusive evidence, which holds and leaves the issue open, and a second run, which goes on from the exposure without deploying again,
- a probe that fails, which rolls back under the standing grant, and a later run, which does not deploy the rolled-back revision again,
- a deployment that fails after the retry, an issue with no accepted revision, and an accepted revision that is not on `main`, each ending on `escalate to human`,
- a category the deploy policy does not name, an escalated issue and one without `ready-for-deploy`, which are left alone,
- the catalog probe, and the deploy policy.

```bash
bash workshop/demo/tests/operate-test.sh
```

It tests the Operate part with the stand-ins of the [Azure Operate walkthrough](../azure/tests/operate-walkthrough-test.sh): `az`, which models the Ordering API's revisions and answers the alerts API and Application Insights from recorded files, and `curl`, which answers as the revision with the traffic. Its stand-in `copilot` runs a script per phase that does what the recorded agent did. It covers:

- the alert through investigation, the policy's approval, the rollback to `checkout-2` with the same probe passing, one prevention issue with `needs-triage` linked to the incident issue and the run's evidence, and the incident issue closed after it,
- no alert, a resolved alert, and an alert that already has its incident issue, which do nothing,
- an inconclusive diagnosis, an agent that relabels the incident itself, a policy without the grant, an agent that does not run the rollback tool, a probe that still fails after the rollback, and a malformed follow-up draft, none of which files a prevention issue,
- the rollback policy.

```bash
bash workshop/demo/tests/environment-test.sh
```

It tests `connect-azure.sh` against stand-ins for `az` and `gh`, including a second run that creates nothing again, `trigger-fault.sh` against the Operate walkthrough's stand-ins, the labels, the Deploy and Operate workflows, and the sections of this README: the script, the rehearsal checklist, the reset steps, the placement notes and the runs.
