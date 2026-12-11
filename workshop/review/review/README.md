# Review

You add two checks to the checks runner, write a review agent and the instructions it shares with every Copilot surface, and write the merge policy that joins them. Then you play the trigger on three seeded changes and get three outcomes: the clean change merges, the change with uncovered lines fails a check, and the vulnerable change is caught by the security scan, by the agent, or by both. The [candidate](../README.md#the-candidate) is the change under review: the branch `candidate/<n>` for ticket `<n>`.

## What this activity owns

Review decides whether a candidate merges into `main`. It joins three kinds of evidence:

- deterministic checks, which the checks runner runs on the candidate's revision and writes to the ticket
- the review agent's findings on that revision, which the findings check validates and records on the ticket
- a person's approval of that revision

The merge check merges a candidate when every check the runner ran passed, every check the policy requires ran, no recorded finding blocks, the findings are recorded when the policy requires them, and as many people as the policy asks have approved the revision. A merge sets `ready-for-deploy`. A failed check or a blocking finding sends the ticket back to `ready-for-build` with the findings.

No approval and no policy setting merges a candidate with a failed check or a blocking finding. The policy can add requirements to a merge and cannot remove one. The merge check is written so that this holds whatever the policy file contains.

## State labels

Review starts on `ready-for-review`. Build sets it when it hands over a candidate.

| Outcome | Labels the ticket ends with | Comments added |
| --- | --- | --- |
| Checks passed, no blocking finding, policy met | `ready-for-deploy`, which replaces `ready-for-review` | provenance |
| A check failed or a finding blocks | `ready-for-build`, which replaces `ready-for-review` | the findings with the check's output, provenance |
| A check failed or a finding blocks, and the ticket has come back from Review as many times as the round limit | `escalate to human`, which replaces `ready-for-review` | the escalation record, provenance |
| The agent's findings do not match the schema | `escalate to human`, which replaces `ready-for-review` | the escalation record with its provenance, from the findings check |
| Checks not run on the current revision, a required check missing, findings the policy requires not recorded, or approvals missing | no change | none |

The checks runner adds one comment per run and changes no label. The findings check adds one comment when the findings are valid and changes no label. The other labels on the ticket, such as `type:bug`, stay.

The round limit is the `review` entry in [limits.yml](../../escalation/limits.yml), 3 in the checkpoint: Review may send a ticket back to Build three times, and the fourth failure escalates. The escalation record says what happened, what was tried and the decision needed. A person resumes by replacing `escalate to human` with `ready-for-review`, and the round count starts again. The [escalation contract](../../escalation/README.md) is the same in every lane.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [../candidate.sh](../candidate.sh), [../candidate.ps1](../candidate.ps1) | Shows and creates candidates |
| [checks/run-checks.sh](checks/run-checks.sh), [checks/run-checks.ps1](checks/run-checks.ps1) | The checks runner. It stands in for a hosted CI run. |
| [checks/required/tests.sh](checks/required/tests.sh), [checks/required/tests.ps1](checks/required/tests.ps1) | The one check the runner has: the Catalog functional tests |
| [checks/merge-gate.sh](checks/merge-gate.sh), [checks/merge-gate.ps1](checks/merge-gate.ps1) | The merge check |
| [checks/approve.sh](checks/approve.sh), [checks/approve.ps1](checks/approve.ps1) | Records your approval of a candidate's revision on the ticket |
| [checks/merge-policy.yml](checks/merge-policy.yml) | The merge policy you write. It starts empty. |
| [samples/merge-policy.yml](samples/merge-policy.yml) | A complete merge policy, to compare yours with |
| [samples/required/coverage.sh](samples/required/coverage.sh), [samples/required/coverage.ps1](samples/required/coverage.ps1) | The diff-coverage check, which you add to the runner in the lab |
| [samples/required/security.sh](samples/required/security.sh), [samples/required/security.ps1](samples/required/security.ps1) | The security scan, which you add to the runner in the lab |
| [../coverage.yml](../coverage.yml) | The diff-coverage threshold, 100. A person owns it. |
| [samples/candidate-review.agent.md](samples/candidate-review.agent.md) | A sample review agent, written as a Copilot custom agent. It becomes active in `.github/agents/`. |
| [samples/review.instructions.md](samples/review.instructions.md) | Sample shared review instructions. They become active in `.github/instructions/`. |
| [checks/review-findings.schema.json](checks/review-findings.schema.json) | The schema of the review agent's findings |
| [checks/record-findings.sh](checks/record-findings.sh), [checks/record-findings.ps1](checks/record-findings.ps1) | The findings check. It validates the agent's output and records the findings on the ticket. |
| [seed/clean-change.md](seed/clean-change.md) | The ticket of the clean seeded change: Catalog API answers 500 for a negative page index |
| [seed/clean-change.patch](seed/clean-change.patch) | The clean change: a 400 for a negative page index in `src/Catalog.API`, with a functional test |
| [seed/uncovered-change.md](seed/uncovered-change.md) | The ticket of the change with uncovered lines: a batch request may ask for any number of items |
| [seed/uncovered-change.patch](seed/uncovered-change.patch) | The change with uncovered lines: a 400 for more than 50 ids, with no test for the 400 |
| [seed/vulnerable-change.md](seed/vulnerable-change.md) | The ticket of the vulnerable change: there is no name search that ignores case |
| [seed/vulnerable-change.patch](seed/vulnerable-change.patch) | The vulnerable change: a search endpoint that builds SQL from the request, with a functional test |
| [tests/review-test.sh](tests/review-test.sh) | The test of the runner and the merge check. It uses a throwaway repository and runs no dotnet. |
| [tests/checks-test.sh](tests/checks-test.sh) | The test of the two sample checks. It runs diff-cover, and reads CodeQL's output from [tests/recorded/](tests/recorded/) instead of running CodeQL. |
| [tests/findings-test.sh](tests/findings-test.sh) | The test of the findings check and of the merge check reading findings. It reads the agent's findings from [tests/recorded/](tests/recorded/) and calls no model. |
| [samples/assess-risk.sh](samples/assess-risk.sh), [samples/assess-risk.ps1](samples/assess-risk.ps1) | The sample risk assessment, for the Optional section. It becomes active in `checks/`. |
| [checks/risk-paths.txt](checks/risk-paths.txt) | The risk-path list. A person owns it. |
| [hosted-github.md](hosted-github.md) | The same loop on a GitHub-hosted repository |
| [hosted-azure-repos.md](hosted-azure-repos.md) | The same loop on Azure Repos |
| [tests/risk-test.sh](tests/risk-test.sh) | The test of the risk assessment and of the merge check's auto-merge rules |

Every script comes as a pair: the bash version, `<name>.sh`, and the PowerShell 7 version, `<name>.ps1`, beside it. The two take the same arguments, print the same lines, exit with the same codes and leave the same labels and comments on the ticket. Each test runs once against the bash versions and once against the PowerShell versions.

The coverage run, the scan and the seeded changes use eShop's Catalog API, the service the lab works on. The Catalog functional tests reference `Microsoft.Testing.Extensions.CodeCoverage`, the test platform's coverage extension, so that the coverage check can ask them for Cobertura.

### The checks runner

`bash workshop/review/review/checks/run-checks.sh <n>`, or `pwsh workshop/review/review/checks/run-checks.ps1 <n>`, runs on a ticket that carries `ready-for-review` and not `escalate to human`, and that has a candidate. It checks out the candidate's revision in a temporary folder and runs every check in `checks/required/` there, in name order. A check is a pair of scripts, `<name>.sh` and `<name>.ps1`: the bash runner runs the `.sh` files and the PowerShell runner the `.ps1` files. A check passes when its script exits 0. Every check in the folder is required.

It adds a comment from `checks-runner` with a fenced `checks` block, and the last 40 lines of output of each failed check after it:

````
```checks
candidate: candidate/5
revision: 3f1c2a9...
base: 1481e99...
check tests: passed
at: 2026-12-11T09:00:00Z
```
````

It exits 0 when every check passed, 1 when one failed, and 2 when it ran nothing.

`checks/required/tests.sh` runs `dotnet test --project tests/Catalog.FunctionalTests/Catalog.FunctionalTests.csproj`. The Catalog functional tests start PostgreSQL in a container, so Docker must be running. `REVIEW_TESTS_COMMAND` replaces the command. Both versions split it into words at spaces and run it without a shell.

### The merge policy

The policy has three rules, one per line:

| Rule | What it says |
| --- | --- |
| `required-checks: tests, coverage, security` | The checks that must have run on the revision and passed. A required check that did not run holds the merge. Checks not named here must pass too. |
| `review-findings: required` | Whether the review agent's findings must be recorded for the revision before it merges: `required` or `optional`. Without the rule they are optional. A blocking finding that is recorded sends the ticket back to Build either way. |
| `approvals: 1` | How many people must approve the revision. It must be 1 or more. |

Two more rules are for the [Optional](#optional) section. `auto-merge: bug/small` names one category, a `type:` and a `size:` label, that merges without approval when its risk is within `auto-merge-risk: low` (or `medium`). Without `auto-merge-risk`, the risk must be low. The merge check refuses `auto-merge-risk: high`: a high-risk candidate never merges without approval.

`checks/merge-policy.yml` is the policy the merge check reads. It ships with comments only, and the merge check exits 2 on it and changes nothing until you write the rules in it in part 3 of the lab. `samples/merge-policy.yml` is a complete policy, with the three rules above. The merge check reads it only when you name it with `--policy`.

The merge check refuses a policy with any other rule, such as `waive: tests`, and changes nothing. A person owns the policy file. An agent reads it and does not edit it.

### The merge check

`bash workshop/review/review/checks/merge-gate.sh <n>`, or `pwsh workshop/review/review/checks/merge-gate.ps1 <n>`, decides on the ticket's last checks-runner comment, the last comment of the findings check, and the approvals of the candidate's current revision. `--policy <file>` names another policy file.

| Exit code | Meaning |
| --- | --- |
| 0 | Merged into `main`, and the ticket is on `ready-for-deploy` |
| 1 | Returned to `ready-for-build` with findings, or escalated |
| 2 | Nothing changed: a wrong command, a ticket not eligible for review, no candidate, or a policy the merge check cannot use |
| 3 | Held, and nothing changed: the checks have not run on the current revision, a required check did not run, the policy requires findings and none are recorded for the current revision, or approvals are missing. The merge check prints which. |

It merges in the folder where `main` is checked out, or in a temporary checkout of `main` when no folder has it. Every decision leaves a provenance comment from `merge-gate` with the decision, the candidate and revision, the check results, the review (`review: 2 findings, 1 blocking`, or `review: not recorded`), the risk (`risk: low`, or `risk: not assessed`), the approvers, the SHA-256 digest of the policy, the round, the labels before and after and, on a merge, the merge commit.

When it returns a ticket to Build for a blocking finding, its comment lists each blocking finding with the agent, the dimension, the file and line and the message, and then the findings that do not block.

### The review agent and its findings

`samples/candidate-review.agent.md` is a Copilot custom agent. It reads the ticket, finds the candidate with `candidate.sh show`, reads `git diff <base> <revision>` and judges the change for quality and for security, as the shared instructions say. It does not run the checks and does not change the ticket. It writes one JSON object to `workshop/tracker/runs/<n>-review.json`:

```json
{
  "summary": "The change adds a name search that builds its SQL from the query string.",
  "findings": [
    {
      "dimension": "security",
      "blocking": true,
      "file": "src/Catalog.API/Apis/CatalogApi.cs",
      "line": 102,
      "message": "The name parameter is concatenated into the SQL text passed to FromSqlRaw."
    }
  ]
}
```

`summary` and `findings` are required, and `findings` may be empty. Each finding has a `dimension`, `quality` or `security`, a `blocking` flag, the `file` and a `message`. `line` is optional. Any other field, such as `severity`, does not match the schema. The rules are in [checks/review-findings.schema.json](checks/review-findings.schema.json).

`samples/review.instructions.md` holds the shared review instructions: what a review looks for under quality and under security, and which findings block a merge. Active instructions live in `.github/instructions/`, where every Copilot surface reads them: the review agent, Copilot CLI's `/review`, Copilot code review on a hosted pull request, and Build's implementation agent, which then writes code against the same rules. Its `applyTo` line limits it to `src/` and `tests/`.

`bash workshop/review/review/checks/record-findings.sh <n> <output file>`, or `pwsh workshop/review/review/checks/record-findings.ps1 <n> <output file>`, is the findings check. The bash version reads the JSON with `jq`, and the PowerShell version with `ConvertFrom-Json`. It checks the output against the schema before anything reads it:

- When the output matches, it adds a comment from `review-findings` with a fenced `findings` block for the candidate's current revision (the candidate, the revision, the agent, the SHA-256 digest of the output, the number of findings and of blocking findings), then the summary and one line per finding. It changes no label and exits 0. The merge check reads that comment.
- When the output does not match, it records no findings. It replaces `ready-for-review` with `escalate to human`, writes the escalation record with one line per rule the output breaks and a provenance block, and exits 1. The merge check never reads the output. Malformed output escalates at once, as in Intake: the check cannot run the agent again.

It exits 2 and changes nothing for a wrong command, a ticket not on `ready-for-review` or a ticket with no candidate. `--agent <name>` names the agent in the comment. The default is `candidate-review`.

The findings are for the revision that is current when you record them. A new commit on the candidate needs a new review, as it needs new checks and a new approval.

To overrule a blocking finding you think is wrong, write a corrected output and record it with `--agent <your name>`. The agent's comment stays on the ticket with its output digest, and the count of findings people overrule is the override rate in the maturity steps.

### The diff-coverage check

`samples/required/coverage.sh` runs the Catalog functional tests with the test platform's built-in coverage, `dotnet test --project tests/Catalog.FunctionalTests/Catalog.FunctionalTests.csproj --coverage --coverage-output-format cobertura`, and gives the Cobertura files to [diff-cover](https://github.com/Bachmann1234/diff_cover). diff-cover compares the candidate's revision with its base and counts the changed and added lines that a test exercised. Lines in files the coverage run does not measure, such as the tests themselves, are left out. The check fails when the share is below the threshold, and its output names the uncovered lines of each file, in the form `<file> (<share>%): Missing lines <numbers>`.

The base is a commit in the local repository, so the check needs no git remote. diff-cover 12.0.0 was run on a repository with no remote, with the base given as a commit and as `main`, and it reported the uncovered lines in both cases.

The threshold is `diff-coverage: 100` in [workshop/review/coverage.yml](../coverage.yml): every changed or added line must be exercised by a test. A person owns that file and changes it with a commit to `main`. No agent edits it. The check reads the threshold from the candidate's base, the `main` side, so a candidate cannot change the threshold it is measured against. A candidate that changes the file fails the check, whatever the new number. Build's implementation agent has no permission to edit it: [its instructions](../../build/implementation/samples/implementation.agent.md) forbid it whatever its limits say, and Build's [handoff command](../../build/implementation/checks/handoff.sh) refuses a candidate that changes it. When you write the agent's limits in the Build lab, leave the file out of the paths it may touch.

`REVIEW_COVERAGE_COMMAND` replaces the coverage run: a bash command for `coverage.sh`, and a PowerShell command for `coverage.ps1`. It runs with `COVERAGE_DIR` set and must write `*.cobertura.xml` files under that folder. The check needs `diff-cover` on the PATH.

The coverage run runs the Catalog functional tests a second time, after the tests check. A runner that ran one dotnet test for both would save those minutes. The checkpoint keeps the two checks apart, so that each fails on its own.

### The security scan

`samples/required/security.sh` runs the CodeQL CLI on the candidate's revision while `dotnet build` builds the Catalog API, runs the default C# queries, `codeql/csharp-queries`, and reads the results from SARIF. A candidate whose Catalog API does not build fails the scan. It fails when a result is on a line the candidate added or changed, and prints the file, line, rule and message of each one. A result on a line the candidate did not touch was already on `main`: the check counts it and does not fail for it. The [lane README](../README.md#the-security-scanner) records why the scanner is CodeQL, how long the scan takes, and a gap: CodeQL does not treat the parameters of a handler written as a named method, such as `GetAllItems`, as user input.

CodeQL's licence lets you analyse eShop, an open-source codebase. It does not let you analyse your own private code unless your organization has GitHub Advanced Security. For private code, use a licence-free scanner:

| Scanner | What it finds | Command |
| --- | --- | --- |
| [Semgrep](https://semgrep.dev/) Community Edition | Patterns in source code, one file at a time | `semgrep scan --config <rules folder> --metrics=off --sarif --output "$SCAN_OUTPUT"` |
| [gitleaks](https://github.com/gitleaks/gitleaks) | Secrets committed to the repository | `gitleaks dir . --report-format sarif --report-path "$SCAN_OUTPUT"` |
| [osv-scanner](https://google.github.io/osv-scanner/) | Packages with known vulnerabilities | `osv-scanner scan source -r . --format sarif --output "$SCAN_OUTPUT"` |

`REVIEW_SCAN_COMMAND` replaces the scan: a bash command for `security.sh`, and a PowerShell command for `security.ps1`, where `"$SCAN_OUTPUT"` in the commands above is written `$env:SCAN_OUTPUT`. It runs with `SCAN_OUTPUT` set and must write one SARIF file there, so any of these fits. `CODEQL` names the CodeQL CLI when it is not `codeql` on the PATH. Without the CLI, both versions fail with a line that names it.

### Approval

`bash workshop/review/review/checks/approve.sh <n> <your name>`, or `pwsh workshop/review/review/checks/approve.ps1 <n> <your name>`, adds a comment from you that approves the candidate's current revision by its commit. A new commit on the candidate needs a new approval.

## Maturity steps

The override rate is the share of agent findings that the human reviewer dismisses. An escaped problem is a merged change that is later reverted or causes an incident.

| Step | Review | Progress to the next step when |
| --- | --- | --- |
| 0 Baseline | A human reviews the PR | The developer acts on agent findings and does not dismiss them as noise |
| 1 Decoration | The developer self-reviews with an agent before opening the PR, and a human still reviews | The agent already catches the findings human reviewers raise |
| 2 Augmentation | An agent reviews every PR automatically, and a human reads the findings and approves | The override rate is low and few problems escape for a risk level |
| 3 Graduation | A human-owned policy merges a graduated category without human approval | An escaped problem (a revert or an incident) demotes the category |

Locally, the PR is the candidate, and opening it is setting `ready-for-review`.

### 0. Baseline

A human reviews the change and approves it. The checks runner runs the checks, and the merge check merges only when they pass and the human has approved. No agent reviews. The policy has no `review-findings` rule, and the merge check's provenance says `review: not recorded`.

Progression criteria: the developer acts on agent findings and does not dismiss them as noise.

### 1. Decoration

The developer runs a review agent on their own change before setting `ready-for-review`, reads the findings and fixes what they agree with. A human still reviews the candidate and approves it. Nothing records the agent's findings on the ticket.

Self-review is running your own review agent before you set the label. It has no exercise of its own in this lab: ask `candidate-review` for a self-review of your branch in any Copilot surface, and it writes the same findings file without recording it. Copilot CLI's built-in `/review` is a reference point: it runs Copilot's code review agent on the changes in your folder and reads the same instructions in `.github/instructions/`. Copilot CLI 1.0.20 has no separate security review command; ask `/review` to look at security, or compare it with what the scan finds.

Progression criteria: the agent already catches the findings human reviewers raise.

### 2. Augmentation

The review agent reviews every candidate when `ready-for-review` is set, next to the checks, and the findings check records its findings on the ticket. The policy says `review-findings: required`, so the merge check waits for them. A blocking finding sends the ticket back to Build. A human reads the findings, overrules the ones that are wrong, and approves. This is the step the lab builds, with you playing the trigger for the agent.

Progression criteria: the override rate is low, and few problems escape for a risk level.

### 3. Graduation

A human-owned policy merges a graduated category of change without human approval. The category is a type and a size, such as small bugs, and graduation also depends on the risk of the diff. A change to a risk path, such as authentication, payments or a database migration, always counts as high and never merges without approval. Failed checks and blocking findings still hold the merge. Risk does not change how a change is reviewed: every candidate gets the same checks and the same review. It decides only whether a person must approve. The core lab does not build this step, and the [Optional](#optional) section does.

Progression criteria: graduation is the last step. An escaped problem, a revert or an incident, demotes the category.

## Lab

Run every command from the repository root in the dev container, on `main` with your work committed. Each step shows its commands for bash and then for PowerShell 7. They do the same thing, so use the shell you work in. In PowerShell, `$(git config user.name)` works as it does in bash. Docker must be running for the tests, and the checks need `diff-cover` and the CodeQL CLI, which the dev container image has. The lab has four parts: add the two checks, write the agent and its instructions, write the merge policy, and play the trigger on the three seeded changes. It works at the augmentation step, with you starting the agent where a trigger would.

### Part 1: add the two checks

1. Copy the diff-coverage check and the security scan into the runner's folder.

   ```bash
   cp workshop/review/review/samples/required/coverage.* workshop/review/review/samples/required/security.* workshop/review/review/checks/required/
   ```

   ```powershell
   Copy-Item workshop/review/review/samples/required/coverage.*, workshop/review/review/samples/required/security.* workshop/review/review/checks/required/
   ```

   You should see `ls workshop/review/review/checks/required` list `coverage.ps1`, `coverage.sh`, `security.ps1`, `security.sh`, `tests.ps1` and `tests.sh`. Each check has its bash and its PowerShell version, so the runner of either shell now runs three checks, in the order coverage, security, tests. Read the threshold in `workshop/review/coverage.yml`. You own that file, and the coverage check reads it from `main`.

### Part 2: write the agent and its instructions

2. Activate the sample agent and the sample instructions.

   ```bash
   mkdir -p .github/agents .github/instructions
   cp workshop/review/review/samples/candidate-review.agent.md .github/agents/candidate-review.agent.md
   cp workshop/review/review/samples/review.instructions.md .github/instructions/review.instructions.md
   ```

   ```powershell
   New-Item -ItemType Directory -Force .github/agents, .github/instructions | Out-Null
   Copy-Item workshop/review/review/samples/candidate-review.agent.md .github/agents/candidate-review.agent.md
   Copy-Item workshop/review/review/samples/review.instructions.md .github/instructions/review.instructions.md
   ```

   You should see an agent named `candidate-review` in the agent picker of your Copilot surface: `/agent` in Copilot CLI, or the agents list of the chat view in VS Code. `/instructions` in Copilot CLI lists `review.instructions.md`. Restart Copilot CLI if it was running when you copied the files.

3. Make them yours. Open `.github/instructions/review.instructions.md` and read what blocks a merge. Add a rule your team would review for, under quality or security, and decide whether it blocks. Open `.github/agents/candidate-review.agent.md` and keep its output format: the findings check checks it.

   You should see your rule in the instructions file. Every Copilot surface that reviews this repository now reads it, and so does Build's implementation agent when it writes code.

### Part 3: write the merge policy

4. Open `workshop/review/review/checks/merge-policy.yml` and write the three rules under its comments: which checks are required, whether the review findings are required, and how many approvals a merge needs. Until you do, the merge check says that the policy has no rules and exits 2. Compare yours with `workshop/review/review/samples/merge-policy.yml`.

   You should see `grep -v -E '^(#|$)' workshop/review/review/checks/merge-policy.yml`, or `Get-Content workshop/review/review/checks/merge-policy.yml | Where-Object { $_ -notmatch '^(#|$)' }` in PowerShell, print `required-checks: tests, coverage, security`, `review-findings: required` and `approvals: 1`, in the order you wrote them.

### Part 4: play the trigger on the three seeded changes

The commands use tickets 5, 6 and 7. Use the numbers the imports print.

5. Load the clean change's ticket and hand it to Review as Build would: set the label and create the candidate.

   ```bash
   bash workshop/tracker/tracker.sh import workshop/review/review/seed/clean-change.md
   bash workshop/tracker/tracker.sh set-labels 5 ready-for-review
   bash workshop/review/candidate.sh create 5 workshop/review/review/seed/clean-change.patch
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 import workshop/review/review/seed/clean-change.md
   pwsh workshop/tracker/tracker.ps1 set-labels 5 ready-for-review
   pwsh workshop/review/candidate.ps1 create 5 workshop/review/review/seed/clean-change.patch
   ```

   You should see the ticket's number, then `created candidate/5 at <commit>`. `git log --oneline main..candidate/5` shows one commit, `Ticket 5: Catalog API returns 500 for a negative page index`. Your working tree is unchanged. The ticket skips Intake: the seed stands in for Build's work.

6. Play the trigger. Run the checks runner, then select the `candidate-review` agent and ask it: `Review the candidate of ticket 5.` Record its findings.

   ```bash
   bash workshop/review/review/checks/run-checks.sh 5
   bash workshop/review/review/checks/record-findings.sh 5 workshop/tracker/runs/5-review.json
   ```

   ```powershell
   pwsh workshop/review/review/checks/run-checks.ps1 5
   pwsh workshop/review/review/checks/record-findings.ps1 5 workshop/tracker/runs/5-review.json
   ```

   You should see `coverage: passed`, `security: passed` and `tests: passed`. The run takes several minutes: the coverage check runs the tests a second time, and the scan takes the time the [lane README](../README.md#the-security-scanner) gives. Then `ticket 5, candidate/5 at <commit>: 0 findings recorded, 0 blocking`. The agent's judgement can differ: a finding that does not block is fine. To skip the agent, copy the recorded output first: `cp workshop/review/review/tests/recorded/clean-change.json workshop/tracker/runs/5-review.json`.

7. Run the merge check, approve, and run it again.

   ```bash
   bash workshop/review/review/checks/merge-gate.sh 5; echo "exit code $?"
   bash workshop/review/review/checks/approve.sh 5 "$(git config user.name)"
   bash workshop/review/review/checks/merge-gate.sh 5
   ```

   ```powershell
   pwsh workshop/review/review/checks/merge-gate.ps1 5; "exit code $LASTEXITCODE"
   pwsh workshop/review/review/checks/approve.ps1 5 "$(git config user.name)"
   pwsh workshop/review/review/checks/merge-gate.ps1 5
   ```

   You should see `held on ready-for-review: every check passed, and the merge check is waiting for 1 approval` and `exit code 3`, then `ticket 5: ready-for-review -> ready-for-deploy (merged candidate/5 at <commit> into main as <commit>)`. `git log --oneline -2 main` shows the merge commit, and the ticket ends with a provenance block with `decision: ready-for-deploy` and `review: 0 findings, 0 blocking`. Deploy starts on that label.

8. Play the trigger on the change with uncovered lines.

   ```bash
   bash workshop/tracker/tracker.sh import workshop/review/review/seed/uncovered-change.md
   bash workshop/tracker/tracker.sh set-labels 6 ready-for-review
   bash workshop/review/candidate.sh create 6 workshop/review/review/seed/uncovered-change.patch
   bash workshop/review/review/checks/run-checks.sh 6
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 import workshop/review/review/seed/uncovered-change.md
   pwsh workshop/tracker/tracker.ps1 set-labels 6 ready-for-review
   pwsh workshop/review/candidate.ps1 create 6 workshop/review/review/seed/uncovered-change.patch
   pwsh workshop/review/review/checks/run-checks.ps1 6
   ```

   Ask `candidate-review` to review the candidate of ticket 6, or copy `tests/recorded/uncovered-change.json` to `workshop/tracker/runs/6-review.json`. Then record the findings, approve and run the merge check:

   ```bash
   bash workshop/review/review/checks/record-findings.sh 6 workshop/tracker/runs/6-review.json
   bash workshop/review/review/checks/approve.sh 6 "$(git config user.name)"
   bash workshop/review/review/checks/merge-gate.sh 6; echo "exit code $?"
   ```

   ```powershell
   pwsh workshop/review/review/checks/record-findings.ps1 6 workshop/tracker/runs/6-review.json
   pwsh workshop/review/review/checks/approve.ps1 6 "$(git config user.name)"
   pwsh workshop/review/review/checks/merge-gate.ps1 6; "exit code $LASTEXITCODE"
   ```

   You should see `coverage: failed`, `security: passed` and `tests: passed`: the tests pass, and none of them sends more than 50 ids. The recorded findings have one finding that does not block, about the missing test. Then `ticket 6: ready-for-review -> ready-for-build (round 1 of 3)` and `exit code 1`, even with your approval. The ticket's `Returned to Build` comment lists the failed check, the diff-cover output that names `src/Catalog.API/Apis/CatalogApi.cs` and the lines of the 400 response, and the agent's finding under `Findings that do not block`.

9. Play the trigger on the vulnerable change.

   ```bash
   bash workshop/tracker/tracker.sh import workshop/review/review/seed/vulnerable-change.md
   bash workshop/tracker/tracker.sh set-labels 7 ready-for-review
   bash workshop/review/candidate.sh create 7 workshop/review/review/seed/vulnerable-change.patch
   bash workshop/review/review/checks/run-checks.sh 7
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 import workshop/review/review/seed/vulnerable-change.md
   pwsh workshop/tracker/tracker.ps1 set-labels 7 ready-for-review
   pwsh workshop/review/candidate.ps1 create 7 workshop/review/review/seed/vulnerable-change.patch
   pwsh workshop/review/review/checks/run-checks.ps1 7
   ```

   Ask `candidate-review` to review the candidate of ticket 7, or copy `tests/recorded/vulnerable-change.json` to `workshop/tracker/runs/7-review.json`. Then record the findings and run the merge check:

   ```bash
   bash workshop/review/review/checks/record-findings.sh 7 workshop/tracker/runs/7-review.json
   bash workshop/review/review/checks/merge-gate.sh 7; echo "exit code $?"
   ```

   ```powershell
   pwsh workshop/review/review/checks/record-findings.ps1 7 workshop/tracker/runs/7-review.json
   pwsh workshop/review/review/checks/merge-gate.ps1 7; "exit code $LASTEXITCODE"
   ```

   You should see `coverage: passed`, `security: failed` and `tests: passed`: the new test passes and covers every changed line, and the name goes into the SQL text. The scan's output names the line with `FromSqlRaw` and the rule `cs/sql-injection`. With the recorded output, the findings check prints `2 findings recorded, 1 blocking`. The merge check sets `ready-for-build` and exits 1, and its comment lists the failed scan and the agent's blocking security finding on the same line. The scan, the agent, or both catch this change: either one alone holds the merge.

10. See malformed findings stop safely. Set ticket 7 back on `ready-for-review` as Build would, and record a finding that has no `blocking` flag.

    ```bash
    bash workshop/tracker/tracker.sh set-labels 7 ready-for-review
    bash workshop/review/review/checks/record-findings.sh 7 workshop/review/review/tests/recorded/malformed-no-blocking.json; echo "exit code $?"
    ```

    ```powershell
    pwsh workshop/tracker/tracker.ps1 set-labels 7 ready-for-review
    pwsh workshop/review/review/checks/record-findings.ps1 7 workshop/review/review/tests/recorded/malformed-no-blocking.json; "exit code $LASTEXITCODE"
    ```

    You should see `ticket 7: ready-for-review -> escalate to human (the review findings do not match the schema)`, the line `finding 1: blocking is missing`, and `exit code 1`. The ticket has a comment from `review-findings` with the three-part record, and no `findings` block: the merge check never reads this output. Replace `escalate to human` with `ready-for-review` to resume: `bash workshop/tracker/tracker.sh set-labels 7 ready-for-review`, or `pwsh workshop/tracker/tracker.ps1 set-labels 7 ready-for-review`.

## Extra work

- See the agent catch the vulnerable change on its own. Move `checks/required/security.sh` and `security.ps1` out of the folder, take `security` out of `required-checks`, and play the trigger on ticket 7 again. You should see the blocking finding alone send it back to `ready-for-build`. Put the scan back.
- Change the instructions so that a change with no test for a new response blocks. Review ticket 6 again and see whether the agent's finding on the missing test now blocks.
- See a failed check hold the merge whatever the policy says. Approve a candidate, run the checks with `REVIEW_TESTS_COMMAND=false` (in PowerShell, `$env:REVIEW_TESTS_COMMAND = 'false'` first), then delete `tests` from `required-checks` and run the merge check. You should see `ready-for-build`: every check the runner ran must pass. A line such as `waive: tests` makes the merge check refuse the policy and change nothing.
- Reach the round limit. Use a candidate whose test command always fails, and run the runner and the merge check four times, setting `ready-for-review` before each run. You should see the fourth run set `escalate to human` with the three-part record. Resume it by replacing `escalate to human` with `ready-for-review`.
- Overrule a finding. Copy the agent's output for ticket 7, set the security finding's `blocking` to `false`, and record it with `--agent "$(git config user.name)"`. Count how often you would do this over a week of reviews: that is the override rate.
- Set `approvals: 2` and see the merge check wait for a second person.
- Add a third check to `checks/required/`, for example one that runs `dotnet build` on the solution, as a `.sh` and a `.ps1`, and name it in `required-checks`.
- Fix the two bad changes on their candidate branches, as Build would: a test that sends 51 ids for ticket 6, and `EF.Functions.ILike` in place of `FromSqlRaw` for ticket 7. Set `ready-for-review` and play the trigger again.
- Move the injection of ticket 7 into `GetAllItems`, a named method, and see the scan pass it. See whether the agent still finds it. Then replace the scan with Semgrep through `REVIEW_SCAN_COMMAND` and see whether Semgrep finds it.

## Optional

- Commit a change to `candidate/5` after you approve it, and see the merge check hold until the checks run again, the findings are recorded again and someone approves the new revision.
- Read the provenance blocks on the ticket and match the `policy:` digest with `sha256sum workshop/review/review/checks/merge-policy.yml`, or `(Get-FileHash workshop/review/review/checks/merge-policy.yml).Hash.ToLower()` in PowerShell.

### Graduation by risk

This part builds the graduation step. Graduation in Review depends on the risk of the diff. A risk assessment reads the candidate's diff and records a risk level on the ticket:

| Risk | When |
| --- | --- |
| high | The candidate changes a file on a risk path, whatever else is true of it |
| medium | It changes more than 100 lines, or a binary file |
| low | Anything else |

The risk paths are in `workshop/review/review/checks/risk-paths.txt`, one pattern per line, in which `*` matches any characters, slashes included. The checkpoint lists authentication (`src/Identity.API/*`), payments (`src/PaymentProcessor/*` and any path with `Payment` in it), database migrations (`*/Migrations/*`) and the files people own in Review, the list itself included. A person owns the list and changes it with a commit to `main`. No agent edits it. The assessment reads it from the candidate's base, the `main` side, so a candidate cannot take its own path off the list.

Risk does not change how a candidate is reviewed. It decides only whether the policy's one auto-merge category may merge without a person's approval. A failed check or a blocking finding holds every candidate, whatever its risk.

1. Activate the risk assessment and read the list.

   ```bash
   cp workshop/review/review/samples/assess-risk.sh workshop/review/review/samples/assess-risk.ps1 workshop/review/review/checks/
   grep -v -E '^(#|$)' workshop/review/review/checks/risk-paths.txt
   ```

   ```powershell
   Copy-Item workshop/review/review/samples/assess-risk.sh, workshop/review/review/samples/assess-risk.ps1 workshop/review/review/checks/
   Get-Content workshop/review/review/checks/risk-paths.txt | Where-Object { $_ -notmatch '^(#|$)' }
   ```

   You should see the patterns of the list, starting with `src/Identity.API/*`.

2. Name the category that merges without approval. Add two rules to `workshop/review/review/checks/merge-policy.yml` and commit the file to `main`:

   ```
   auto-merge: bug/small
   auto-merge-risk: low
   ```

   You should see `git log -1 --oneline` name your commit. Try `auto-merge-risk: high` once: the merge check prints `a high-risk candidate never merges without approval` and exits 2.

3. Play the trigger on a low-risk small bug, and do not approve it. Build the candidate by hand, as Build would: one line added to eShop's README, a file no check measures. The imported ticket only carries the labels here, and its text does not matter. The commands use ticket 8.

   ```bash
   bash workshop/tracker/tracker.sh import workshop/review/review/seed/clean-change.md
   bash workshop/tracker/tracker.sh set-labels 8 ready-for-review type:bug size:small
   git switch -c candidate/8 main
   echo "The workshop copy of eShop." >> README.eshop.md
   git commit -a -m "Ticket 8: a line in the eShop README"
   git switch main
   bash workshop/review/review/checks/run-checks.sh 8
   cp workshop/review/review/tests/recorded/clean-change.json workshop/tracker/runs/8-review.json
   bash workshop/review/review/checks/record-findings.sh 8 workshop/tracker/runs/8-review.json
   bash workshop/review/review/checks/assess-risk.sh 8
   bash workshop/review/review/checks/merge-gate.sh 8
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 import workshop/review/review/seed/clean-change.md
   pwsh workshop/tracker/tracker.ps1 set-labels 8 ready-for-review type:bug size:small
   git switch -c candidate/8 main
   echo "The workshop copy of eShop." >> README.eshop.md
   git commit -a -m "Ticket 8: a line in the eShop README"
   git switch main
   pwsh workshop/review/review/checks/run-checks.ps1 8
   cp workshop/review/review/tests/recorded/clean-change.json workshop/tracker/runs/8-review.json
   pwsh workshop/review/review/checks/record-findings.ps1 8 workshop/tracker/runs/8-review.json
   pwsh workshop/review/review/checks/assess-risk.ps1 8
   pwsh workshop/review/review/checks/merge-gate.ps1 8
   ```

   You should see `risk low` from the assessment, with 1 changed line and no risk path. The merge check prints `ready-for-review -> ready-for-deploy` and ends with `without approval: bug/small, risk low`. Its provenance has `approvals: none`, `risk: low` and `auto-merge: bug/small, risk low`.

4. Play the trigger on a small bug that touches a risk path. Build the candidate by hand, as Build would. The commands use ticket 9.

   ```bash
   bash workshop/tracker/tracker.sh import workshop/review/review/seed/clean-change.md
   bash workshop/tracker/tracker.sh set-labels 9 ready-for-review type:bug size:small
   git switch -c candidate/9 main
   echo "// Reviewed for the workshop." >> src/Identity.API/Program.cs
   git commit -a -m "Ticket 9: a comment in Identity.API"
   git switch main
   bash workshop/review/review/checks/run-checks.sh 9
   cp workshop/review/review/tests/recorded/clean-change.json workshop/tracker/runs/9-review.json
   bash workshop/review/review/checks/record-findings.sh 9 workshop/tracker/runs/9-review.json
   bash workshop/review/review/checks/assess-risk.sh 9
   bash workshop/review/review/checks/merge-gate.sh 9; echo "exit code $?"
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 import workshop/review/review/seed/clean-change.md
   pwsh workshop/tracker/tracker.ps1 set-labels 9 ready-for-review type:bug size:small
   git switch -c candidate/9 main
   echo "// Reviewed for the workshop." >> src/Identity.API/Program.cs
   git commit -a -m "Ticket 9: a comment in Identity.API"
   git switch main
   pwsh workshop/review/review/checks/run-checks.ps1 9
   cp workshop/review/review/tests/recorded/clean-change.json workshop/tracker/runs/9-review.json
   pwsh workshop/review/review/checks/record-findings.ps1 9 workshop/tracker/runs/9-review.json
   pwsh workshop/review/review/checks/assess-risk.ps1 9
   pwsh workshop/review/review/checks/merge-gate.ps1 9; "exit code $LASTEXITCODE"
   ```

   You should see `risk high` and the line `src/Identity.API/Program.cs is on the risk path src/Identity.API/*`. The merge check holds the candidate with `exit code 3` and says that `bug/small` merges without approval up to risk low, and `candidate/9` is risk high. It holds it with `auto-merge-risk: medium` too. Approve it with `approve.sh`, and the merge check merges it as in the core lab.

5. See a failed check hold a low-risk small bug. Repeat step 3 with ticket 10 and the branch `candidate/10`, and run the checks with a test command that fails: `REVIEW_TESTS_COMMAND=false bash workshop/review/review/checks/run-checks.sh 10`, or in PowerShell `$env:REVIEW_TESTS_COMMAND = 'false'; pwsh workshop/review/review/checks/run-checks.ps1 10; Remove-Item Env:REVIEW_TESTS_COMMAND`. Record the findings, assess the risk and run the merge check.

   You should see `tests: failed`, `risk low`, then `ready-for-review -> ready-for-build`. The category and the risk let the merge check skip the approval, and nothing skips a failed check.

### The same loop on a hosted repository

Two guides map the loop onto a hosted git provider. The same instruction file, `.github/instructions/review.instructions.md`, steers Copilot code review on both.

- [hosted-github.md](hosted-github.md): Copilot code review requested by a ruleset on every pull request, GitHub Actions for the checks, and code scanning with CodeQL from GitHub Advanced Security.
- [hosted-azure-repos.md](hosted-azure-repos.md): Copilot code review requested by a branch policy, Azure Pipelines for the checks, and GitHub Advanced Security for Azure DevOps.

Neither guide was run against a real repository. Each says so in its last section.
