# Review

Review owns one outcome: a candidate merges into `main` only when its checks pass, no review finding blocks it and a person has approved it. Otherwise it goes back to Build with findings, or to a person when it keeps coming back. The words used here are defined in the [glossary](../../GLOSSARY.md).

To work through Review, follow the [Review lab guide](review/README.md). It starts from a ticket on `ready-for-review` and ends with a candidate merged, sent back or escalated. Every command in it is shown for bash and for PowerShell 7. The rest of this file describes the candidate, the scanner choice and the files a person owns.

## Activities

Review is one activity.

| Activity | Starts on | Sets | Lab guide |
| --- | --- | --- | --- |
| Review | `ready-for-review` | `ready-for-deploy` on merge, `ready-for-build` with findings, or `escalate to human` | [review/](review/README.md) |

`ready-for-review` starts two things at once: the deterministic checks, run by the checks runner, and the review agent, whose findings the findings check validates and records. The merge check reads what both leave on the ticket and decides.

## State labels

Review consumes `ready-for-review`, which Build sets when it hands over a candidate.

It sets `ready-for-deploy` when the merge check merges the candidate, and Deploy starts on that label. It sets `ready-for-build` when a check fails or a review finding blocks, and the findings go on the ticket. It sets `escalate to human` at once when the review agent's findings do not match their schema. When the ticket would go back to Build more times than Review's round limit in [limits.yml](../escalation/limits.yml), it sets `escalate to human` instead. That is the escalation every lane uses: see [the escalation contract](../escalation/README.md).

## The candidate

A candidate is the local equivalent of a pull request: a revision tied to its ticket, which Build hands over and Review judges. It needs local git and nothing else.

The candidate of ticket `<n>` is the branch `candidate/<n>` in the local repository.

- Its revision is the commit at the tip of the branch. Review judges that commit and no other.
- Its base is the commit where the branch leaves `main`, the target branch.
- Build creates the branch from `main`, commits the change and its tests to it, and then sets `ready-for-review`. Review never commits to it.
- When Review returns the ticket, Build adds commits to the same branch. The tip moves, so the revision changes. Check results and approvals name the revision they are for, and they do not carry over to a new one.
- A merge is a merge commit on `main` with the candidate's revision as its second parent. The branch stays.

No remote is involved: nothing is pushed or fetched, and the branch name is the only link between the ticket and the change. On a hosted git provider the same thing is a pull request from `candidate/<n>` into `main`, and its head commit is the revision.

[candidate.sh](candidate.sh) reads and creates candidates. [candidate.ps1](candidate.ps1) is its PowerShell version, with the same arguments, output and exit codes:

| Command | What it does |
| --- | --- |
| `bash workshop/review/candidate.sh show <n>`<br>`pwsh workshop/review/candidate.ps1 show <n>` | Prints `branch: candidate/<n>`, `revision: <commit>` and `base: <commit>`. Exits 1 when the ticket has no candidate. |
| `bash workshop/review/candidate.sh create <n> <patch file>`<br>`pwsh workshop/review/candidate.ps1 create <n> <patch file>` | Creates `candidate/<n>` from `main` with the patch as one commit named after the ticket, without touching your working tree. Exits 1 when the candidate exists. |

`REVIEW_TARGET` names another target branch, and `REVIEW_REPO` another repository. The tests use both.

## The security scanner

The security scan uses the CodeQL CLI, version 2.27.6. CodeQL's documentation lists C# support up to C# 14 and .NET 10, and eShop pins .NET 11, so the scanner was run against the eShop snapshot before it was chosen. It analyses the Catalog API on .NET 11 and finds the planted SQL injection in the seeded vulnerable change, so the workshop keeps it and does not switch to Semgrep.

The runs, on 2026-12-11, in the `mcr.microsoft.com/dotnet/sdk:11.0` container (.NET SDK 11.0.101) with 24 cores and 15 GB of memory:

| Run | Database | Analysis | Scan time | Results |
| --- | ---: | ---: | ---: | --- |
| Clean change, `--build-mode=manual` with `dotnet build src/Catalog.API/Catalog.API.csproj` | 49 s | 62 s | 111 s | none |
| Change with uncovered lines, the same | 49 s | 64 s | 113 s | none |
| Vulnerable change, the same | 64 s | 76 s | 140 s | `cs/sql-injection` on the line with `FromSqlRaw` |
| Vulnerable change, `--build-mode=none` on the whole repository | 471 s | 230 s | 701 s | 6, none in the Catalog API |
| Vulnerable change, `--build-mode=none` with the source root `src/Catalog.API` | 56 s | 77 s | 133 s | none |

The sample check uses the first form: it builds the Catalog API under CodeQL, which takes about two minutes. The scan time counts NuGet restore and the build. It grows on a machine with fewer cores, and that was not measured.

Without a build, CodeQL extracts every C# file in the repository as one program. eShop has several services with types of the same name, so most of the extraction fails to resolve, and the scan finds nothing in the Catalog API. With the source root limited to the Catalog API, the scan runs, but the SARIF paths start at that folder and do not match the paths in the candidate's diff.

CodeQL 2.27.6 treats a parameter of a minimal API handler as user input only when the handler is a lambda passed to `MapGet` or a similar method. Most Catalog API handlers are named methods, such as `GetAllItems`. The scan did not report a `FromSqlRaw` call built from the `name` parameter of `GetAllItems`, whatever the build mode. The seeded vulnerable change therefore adds its endpoint as a lambda. Semgrep Community Edition matches patterns within one file and one function, and the participant can try it on the named-method form in the lab's extra work.

The C# compiler stops an interpolated string passed straight to `FromSqlRaw`: eShop's build treats the EF Core analyzer warning EF1002 as an error. The seeded change builds the SQL text in a variable first, which the analyzer does not see.

## Shared assets

The tickets live in the [Markdown tracker](../tracker/README.md). The round limit is in [limits.yml](../escalation/limits.yml), which a person owns. The diff-coverage threshold is in [coverage.yml](coverage.yml), which a person owns too: only a person changes it, with a commit to `main`, and the coverage check fails a candidate that changes it.

The risk-path list is [review/checks/risk-paths.txt](review/checks/risk-paths.txt), which a person owns. The optional risk assessment reads it from the candidate's base.

The shared review instructions are active in `.github/instructions/review.instructions.md`, and every Copilot surface reads them there. A person owns them. The sample they start from is [review/samples/review.instructions.md](review/samples/review.instructions.md).
