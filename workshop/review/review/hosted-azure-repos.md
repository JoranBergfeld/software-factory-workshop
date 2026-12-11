# The Review loop on Azure Repos

On Azure Repos the loop of the Review lab runs on a pull request, with branch policies in place of the local merge check. Copilot code review for Azure Repos is in public preview. It is turned on per organization, project and repository, and a branch policy requests it on every pull request into `main`. Microsoft's [getting-started page](https://learn.microsoft.com/en-us/azure/devops/repos/git/copilot-code-reviews?view=azure-devops) describes it.

| Local | On Azure Repos |
| --- | --- |
| The candidate `candidate/<n>` | A pull request from `candidate/<n>` into `main` |
| The checks runner and `checks/required/` | An Azure Pipelines pipeline, made required by a Build validation policy |
| The security scan | CodeQL from GitHub Advanced Security for Azure DevOps, in the same pipeline |
| The review agent and its findings | Copilot code review, requested by the Automatically request Copilot code review policy |
| A blocking finding | A Copilot comment that is not resolved, held by the Check for comment resolution policy |
| `approve.sh` and `approvals: 1` | A reviewer's Approve vote, counted by the Require a minimum number of reviewers policy |

Copilot code review reads the same instruction files as the local agent: `.github/copilot-instructions.md` and the path-scoped files in `.github/instructions/`, with their `applyTo` line. `.azuredevops/` works as well. Microsoft's [instructions page](https://learn.microsoft.com/en-us/azure/devops/repos/git/configure-copilot-code-review-instructions?view=azure-devops) says that it reads them from the pull request's target branch only, so a pull request that edits `review.instructions.md` is reviewed with the version on `main`. GitHub reads them from the head branch: see [hosted-github.md](hosted-github.md).

## Before you start

- An Azure DevOps organization with a Git repository that holds this workshop.
- Project Collection Administrator rights to turn Copilot code review on for the organization, and Project Administrator rights for the project and its branch policies.
- An Azure subscription linked to the organization. Copilot code review is billed through it, in GitHub AI credits.
- GitHub Advanced Security for Azure DevOps turned on for the repository, for the CodeQL tasks.

## Steps

1. Turn Copilot code review on. In Organization settings, Repos, Repositories, set Allow repositories in this organization to use Copilot code review to On. In Project settings, Repos, Repositories, set Enable Copilot code review for this project to On. On the repository's Settings tab, set Enable Copilot code review for pull requests in this repository to On.

   You should see GitHub Copilot in the Reviewers list of any pull request in the repository.

2. Add a pipeline, `azure-pipelines/review-checks.yml`, with one job per check: `tests` and `coverage`, running the scripts in `workshop/review/review/checks/required/` with `CANDIDATE_BASE` set to the merge base of the pull request and `main`. Add a CodeQL job with the tasks `AdvancedSecurity-Codeql-Init@1` (language `csharp`), a build of `src/Catalog.API/Catalog.API.csproj`, and `AdvancedSecurity-Codeql-Analyze@1`. Fail the job on a CodeQL result on a changed line, as `samples/required/security.sh` does locally.

   You should see the pipeline run when you queue it on a branch.

3. Open the branch policies of `main`: Repos, Branches, the More options menu of `main`, Branch policies. Turn on:

   - Require a minimum number of reviewers, set to 1, with When new changes are pushed set to Reset all approval votes. A local approval names the revision too.
   - Check for comment resolution, set to Required.
   - Build validation, with the pipeline of step 2, Trigger Automatic and Policy requirement Required.
   - Automatically request Copilot code review.

   You should see the four policies listed for `main`. A new pull request into `main` shows each one in its policy panel.

4. Play the three seeded changes. Push each patch in `seed/` to a branch `candidate/<n>` and open a pull request into `main`.

   You should see Copilot add a Comment review to each pull request. The clean change is ready to complete once a person approves it. The change with uncovered lines fails the `coverage` job. The vulnerable change fails the CodeQL job with `cs/sql-injection`, gets a Copilot comment on the `FromSqlRaw` line, or both.

5. Push a second commit to a pull request that Copilot has reviewed.

   You should see no new Copilot review. Copilot does not review new commits on its own: select Request next to GitHub Copilot in the Reviewers list. The approval vote is reset, and the pipeline runs again.

6. Try to complete a pull request with an unresolved Copilot comment and a person's approval.

   You should see Complete held by Check for comment resolution. Resolve the thread, with a fix or as overruled, and the pull request can complete.

Copilot always leaves a Comment review. It never approves and never requests changes, so it does not count toward the minimum number of reviewers.

The auto-merge category of the local policy is not part of these steps. The minimum-reviewers policy applies to every pull request into `main` and cannot depend on a pull request's labels or on the risk of its diff. To let one category complete without approval, replace that policy with a Status check policy on a `merge-policy` status that a pipeline posts through the pull request statuses API, with the rules of the local merge check: a person's approval, or the category and a risk within `auto-merge-risk`, never high. A pipeline does not run when a reviewer votes, so after an approval someone queues it again.

## Run against a real repository

Not run. No Azure DevOps organization, repository, pipeline or branch policy was created for this guide, and Copilot code review for Azure Repos was not tried. The steps follow Microsoft's documentation as read on 2026-12-11. The local lab, with its tests in `tests/risk-test.sh`, stands in for the hosted loop.
