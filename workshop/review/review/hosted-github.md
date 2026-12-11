# The Review loop on a GitHub-hosted repository

The local lab plays every part of Review on your machine: the checks runner, the review agent, the risk assessment and the merge check. On a repository hosted on GitHub the same loop runs on a pull request. Each local part has a hosted counterpart:

| Local | On GitHub |
| --- | --- |
| The candidate `candidate/<n>` | A pull request from `candidate/<n>` into `main`. Its head commit is the revision. |
| Setting `ready-for-review` | Opening the pull request, or marking a draft ready for review |
| The checks runner and `checks/required/` | GitHub Actions jobs, one per check, made required by a ruleset |
| The security scan | Code scanning with CodeQL, part of GitHub Advanced Security (GHAS), made required by a ruleset |
| The review agent and its findings | Copilot code review, requested by a ruleset on every pull request |
| A blocking finding | A Copilot comment thread that is not resolved |
| `approve.sh` | An approving review from a person |
| The merge check and its policy | The ruleset, and one Actions job, `merge-policy`, that applies the auto-merge category |
| The risk assessment | A step of the `merge-policy` job that reads the pull request's diff against `checks/risk-paths.txt` on `main` |

The shared review instructions in `.github/instructions/review.instructions.md` steer Copilot code review here, as they steer the `candidate-review` agent locally. GitHub's [code review documentation](https://docs.github.com/en/copilot/concepts/agents/code-review) says that Copilot code review reads repository instructions from the head branch, the branch with the changes, and not from the base branch. A pull request that edits the instructions is reviewed with its own edit. Azure Repos reads them from the target branch: see [hosted-azure-repos.md](hosted-azure-repos.md).

## Before you start

- A GitHub repository that holds this workshop, such as your fork, with Actions turned on. You need the admin role on it to create rulesets.
- A Copilot plan that includes Copilot code review, for you or for the organization that owns the repository.
- GitHub Advanced Security, or GitHub Code Security, for code scanning on a private repository. Code scanning is free on a public repository.
- The lab's files committed on `main`: the review instructions in `.github/instructions/`, the policy in `workshop/review/review/checks/merge-policy.yml` and the risk-path list in `workshop/review/review/checks/risk-paths.txt`.

## Steps

1. Add a workflow, `.github/workflows/review-checks.yml`, that runs on `pull_request` into `main`. Give it one job per check, named after the check: `tests` and `coverage`. Each job checks out the pull request with `fetch-depth: 0`, sets `CANDIDATE_BASE` to `$(git merge-base origin/main HEAD)`, and runs the check's script from `workshop/review/review/checks/required/`. The `coverage` job needs .NET 11, Docker for the Catalog functional tests, and `pipx install diff-cover==12.0.0`. A GitHub-hosted `ubuntu-latest` runner has Docker.

   You should see both jobs on the pull request's Checks tab after the next push.

2. Turn on code scanning with CodeQL. Choose the advanced setup in Settings, Code security, Code scanning, and commit the workflow it proposes with `build-mode: manual` for C# and a build step `dotnet build src/Catalog.API/Catalog.API.csproj`. The default setup scans C# without a build, and the [lane README](../README.md#the-security-scanner) records that a scan without a build of the whole repository finds nothing in the Catalog API.

   You should see a `CodeQL` check on the next pull request, and its alerts under Security, Code scanning.

3. Create a branch ruleset for `main`: Settings, Rules, Rulesets, New ruleset, New branch ruleset. Set Enforcement status to Active and add the target Include default branch. Under Branch rules, select:

   - Require a pull request before merging, with Required approvals set to 0 and Require conversation resolution before merging selected. The `merge-policy` job asks for the approval instead, so that one category can merge without it.
   - Require status checks to pass, with `tests`, `coverage` and `merge-policy`. Select Require branches to be up to date before merging.
   - Require code scanning results, with the tool CodeQL, Alerts set to Errors and Security alerts set to High or higher.
   - Automatically request Copilot code review, with Review new pushes selected.

   You should see the ruleset listed as Active. A pull request into `main` now shows the four requirements in its merge box.

4. Add the `merge-policy` job. It runs on `pull_request` and on `pull_request_review`, so that it runs again when someone approves. It reads `merge-policy.yml` and `risk-paths.txt` from `main`, never from the pull request, and it does what the local merge check does after the checks:

   - It assesses the risk with the rules of `samples/assess-risk.sh`: high when a changed file is on a risk path, medium above 100 changed lines or for a binary file, low otherwise. It writes the risk to the job summary.
   - It passes when a person approved the head commit (`gh pr view <number> --json reviews,labels,headRefOid`).
   - It also passes, without an approval, when the pull request's labels put it in the `auto-merge` category of the policy and its risk is within `auto-merge-risk`. A high risk never passes without an approval.
   - Otherwise it fails and prints what it waits for.

   You should see `merge-policy` fail on a pull request with no approval outside the category, and pass after an approval.

5. Turn on Allow auto-merge in Settings, General, and turn it on for each pull request with `gh pr merge <number> --auto --merge`. The `merge-policy` job can do this itself for a pull request in the category, with a token that has the Contents and Pull requests permissions.

   You should see a pull request in the category with green checks and no open Copilot threads merge on its own. A failed `tests` or `coverage` job, a CodeQL alert of high severity, or an unresolved Copilot comment holds it, whatever the policy says.

6. Play the three seeded changes. Push each patch in `seed/` to a branch `candidate/<n>` and open a pull request into `main`. Label the clean change `type:bug` and `size:small`.

   You should see the outcomes of the local lab: the clean change merges, the change with uncovered lines fails `coverage`, and the vulnerable change fails the CodeQL requirement with `cs/sql-injection`, gets a Copilot comment on the `FromSqlRaw` line, or both.

7. Change a file on a risk path in a pull request labelled `type:bug` and `size:small`, for example a line in `src/Identity.API/Program.cs`.

   You should see `merge-policy` report risk high and wait for an approval, even with green checks.

Copilot code review leaves comments and, by default, its reviews do not count toward required approvals. Its comments do not carry a `blocking` flag the way the findings schema does: the ruleset's conversation resolution makes every open thread hold the merge until a person resolves it. Resolving a thread without a fix is the hosted form of overruling a finding, and the count of those is the override rate.

## Run against a real repository

Not run. No repository was created on GitHub for this guide, and no workflow, ruleset, code scanning setup or Copilot code review in it ran. The steps follow GitHub's documentation as read on 2026-12-11. The local lab, with its tests in `tests/risk-test.sh`, stands in for the hosted loop: it checks the same rules on the same seeded changes.
