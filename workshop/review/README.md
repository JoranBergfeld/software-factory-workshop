# Review

Review owns one outcome: a candidate merges into `main` only when its checks pass and a person has approved it. Otherwise it goes back to Build with findings, or to a person when it keeps coming back. The words used here are defined in the [glossary](../../GLOSSARY.md).

## Activities

Review is one activity.

| Activity | Starts on | Sets | Lab guide |
| --- | --- | --- | --- |
| Review | `ready-for-review` | `ready-for-deploy` on merge, `ready-for-build` with findings, or `escalate to human` | [review/](review/README.md) |

`ready-for-review` starts two things at once: the deterministic checks, run by the checks runner, and the review agent. The merge gate reads what both leave on the ticket and decides.

## State labels

Review consumes `ready-for-review`, which Build sets when it hands over a candidate.

It sets `ready-for-deploy` when the merge gate merges the candidate, and Deploy starts on that label. It sets `ready-for-build` when a check fails, and the findings go on the ticket. When the ticket would go back to Build more times than Review's round limit in [limits.yml](../escalation/limits.yml), it sets `escalate to human` instead. That is the escalation every lane uses: see [the escalation contract](../escalation/README.md).

## The candidate

A candidate is the local equivalent of a pull request: a revision tied to its ticket, which Build hands over and Review judges. It needs local git and nothing else.

The candidate of ticket `<n>` is the branch `candidate/<n>` in the local repository.

- Its revision is the commit at the tip of the branch. Review judges that commit and no other.
- Its base is the commit where the branch leaves `main`, the target branch.
- Build creates the branch from `main`, commits the change and its tests to it, and then sets `ready-for-review`. Review never commits to it.
- When Review returns the ticket, Build adds commits to the same branch. The tip moves, so the revision changes. Check results and approvals name the revision they are for, and they do not carry over to a new one.
- A merge is a merge commit on `main` with the candidate's revision as its second parent. The branch stays.

No remote is involved: nothing is pushed or fetched, and the branch name is the only link between the ticket and the change. On a hosted git provider the same thing is a pull request from `candidate/<n>` into `main`, and its head commit is the revision.

[candidate.sh](candidate.sh) reads and creates candidates:

| Command | What it does |
| --- | --- |
| `bash workshop/review/candidate.sh show <n>` | Prints `branch: candidate/<n>`, `revision: <commit>` and `base: <commit>`. Exits 1 when the ticket has no candidate. |
| `bash workshop/review/candidate.sh create <n> <patch file>` | Creates `candidate/<n>` from `main` with the patch as one commit named after the ticket, without touching your working tree. Exits 1 when the candidate exists. |

`REVIEW_TARGET` names another target branch, and `REVIEW_REPO` another repository. The tests use both.

## Shared assets

The tickets live in the [Markdown tracker](../tracker/README.md). The round limit is in [limits.yml](../escalation/limits.yml), which a person owns. The diff-coverage threshold is in [coverage.yml](coverage.yml), which a person owns too: only a person changes it, with a commit to `main`, and the coverage check fails a candidate that changes it.
