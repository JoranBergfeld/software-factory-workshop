# Escalation

An agent in a lab stops and hands the ticket to a person when it cannot go on: it applies `escalate to human` and writes a record on the ticket. Read this page when that happens in a lab, or before you run one. It says when an activity escalates, what the record holds, who is told, and how you resume the work by changing one label.

Every lane escalates the same way: one label, one record on the ticket, the same recipients, and a relabel to resume. This page is the contract. A lab guide that escalates links here and says only what is particular to its activity.

Each script here has a bash version (`.sh`) and a PowerShell 7 version (`.ps1`) with the same arguments, output and exit codes. Every step below shows both.

| Path | What it is |
| --- | --- |
| [../../codeowners.md](../../codeowners.md) | The addresses told about an escalation, for every lane |
| [limits.yml](limits.yml) | The retry and round limit of each lane. A person owns it. |
| [escalate.sh](escalate.sh), [escalate.ps1](escalate.ps1) | Escalates a ticket: the label swap and the record. Every activity escalates with it. |
| [limit.sh](limit.sh), [limit.ps1](limit.ps1) | Prints one lane's limit |
| [eligible.sh](eligible.sh), [eligible.ps1](eligible.ps1) | Says whether a ticket is eligible for an activity |
| [recipients.sh](recipients.sh), [recipients.ps1](recipients.ps1) | Prints the addresses in `codeowners.md` as one comma-separated line |
| [hosted/escalation-email.yml](hosted/escalation-email.yml) | A sample GitHub workflow that emails the code owners |
| [tests/](tests/) | The test of this contract |

## When an activity escalates

An activity escalates in three cases:

- It has used up its limit from `limits.yml`, such as Build's retries to make a failed check pass or the rounds between Build and Review.
- It needs a decision or an authority beyond its boundaries, such as an ambiguous acceptance criterion in Build or a rollback outside policy in Operate.
- A deterministic check rejects the agent's output, as the triage schema check does with malformed output.

Automation then stops. The activity replaces its trigger label with `escalate to human`, keeps the ticket's other labels, and writes the record. No state label advances. Intake, Specification and every later lane use this one label and have no escalation label of their own.

## The record

The activity adds a comment to the ticket with three parts, each starting on its own line:

1. `What happened:` the failure or the decision the activity met, with the evidence, such as the rules the output broke or the check that failed on the last retry.
2. `What was tried:` what the activity did before it stopped, such as the retries it made or the check it ran, and which labels it changed.
3. `Decision needed:` the decision the person has to make, and how to resume once it is made.

The triage schema check writes this record. Run step 9 of the [triage lab](../intake/triage/README.md#lab) to see one.

## The escalation command

Every script that escalates does it with one command, so the label swap and the record are the same in every lane:

```bash
bash workshop/escalation/escalate.sh <ticket number> <trigger label> <author> [--by <who>] < record
```

```powershell
Get-Content -Raw record.md | pwsh workshop/escalation/escalate.ps1 <ticket number> <trigger label> <author> [--by <who>]
```

It reads the record from stdin. The record must have the three parts in order, each with text after its colon. Lines between and after them, such as a list of the rules an output broke, are kept as they are. The command replaces the trigger label with `escalate to human`, keeps the ticket's other labels, and adds the record as a comment from `<author>`, under the line `Escalated to a human by <who>.` Without `--by` that line names the author. It prints `ticket <number>: <trigger label> -> escalate to human` and exits 0. A record without its three parts, or a ticket that does not exist, changes nothing and exits 2.

These scripts call it: the triage and classification schema checks, the findings check and the merge check in Review, `write-spec.sh` in Specification, Build's `escalate.sh`, the rollout command in Deploy, `incident.sh escalate` in Operate, and the demonstration's `run-activity.sh`. An agent you write can call it too.

## Who is told

[codeowners.md](../../codeowners.md) at the repository root lists the addresses that receive an escalation, one per line as a list item. One list serves every lane. It ships with placeholder addresses at `example.com`. Replace them with your own.

`recipients.sh` and `recipients.ps1` print the addresses as one comma-separated line, the form a mail step takes. They exit 1 when the file lists no address.

```bash
bash workshop/escalation/recipients.sh
```

```powershell
pwsh workshop/escalation/recipients.ps1
```

The Markdown tracker sends no email. On it, an escalation is the label in the ticket's labels field. This lists every escalated ticket:

```bash
bash workshop/tracker/tracker.sh list | grep 'escalate to human'
```

```powershell
pwsh workshop/tracker/tracker.ps1 list | Select-String 'escalate to human'
```

A hosted tracker can send email when the label is applied: see [Hosted email](#hosted-email).

## Limits

[limits.yml](limits.yml) has one entry per lane. The number is how many times the lane may try again before it escalates, and 0 means it escalates on the first failure. For Specification and Review it counts rounds. For the other lanes it counts retries.

| Lane | Limit | What it counts |
| --- | ---: | --- |
| `intake` | 0 | Retries. The schema check cannot run the agent again. |
| `specification` | 2 | Rounds between the spec drafter and `spec-critic`. `write-spec.sh` reads it. |
| `build` | 3 | Retries to make a failed check pass. The implementation agent reads it. |
| `test` | 3 | Retries of a failing test run. No lab uses this lane yet. |
| `review` | 3 | Rounds from Review back to Build with findings. The merge check reads it. |
| `deploy` | 1 | Retries of the deploy command. The local deploy command and the rollout command read it. |
| `operate` | 0 | Recovery actions after the first rollback |

An activity reads its limit with one command:

```bash
bash workshop/escalation/limit.sh build
```

```powershell
pwsh workshop/escalation/limit.ps1 build
```

It prints `3`. It exits 2 when the lane has no entry or the entry is not a whole number. A person changes a limit by editing the file. An agent reads it and does not edit it, as with the coverage threshold in Review.

## Resume by relabel

A person resumes escalated work by replacing `escalate to human` with the trigger label of the activity that escalated. The relabel is the authorization. Ordinary edit rights on the tracker are enough, and there is no separate approval.

| Lane | Activity | Relabel to |
| --- | --- | --- |
| Intake | Triage | `needs-triage` |
| Intake | Classification | `ready-for-classification` |
| Specification | Spec writing | `ready-for-spec` |
| Build | Implementation | `ready-for-build` |
| Review | Review | `ready-for-review` |
| Deploy | Deployment | `ready-for-deploy` |

Operate's activities start on an alert, not a state label on a ticket. An incident record carries Operate's own labels, and the [Operate lane README](../operate/README.md#state-labels) lists the label each of its activities resumes on.

On the Markdown tracker the relabel is an edit to the labels field of the ticket file. Edit the file by hand, or run:

```bash
bash workshop/tracker/tracker.sh set-labels 4 needs-triage
```

```powershell
pwsh workshop/tracker/tracker.ps1 set-labels 4 needs-triage
```

`set-labels` replaces every label, so name the ticket's other labels too, such as `type:bug`.

An activity runs only on an eligible ticket: one that carries its trigger label and does not carry `escalate to human`. `eligible.sh` and `eligible.ps1` check this:

```bash
bash workshop/escalation/eligible.sh 4 triage
```

```powershell
pwsh workshop/escalation/eligible.ps1 4 triage
```

It exits 0 and prints `ticket 4 is eligible for triage: it carries needs-triage.` when the ticket is eligible. It exits 1 with the reason when it is not, and 2 for an unknown activity or ticket. The triage and classification schema checks run it first and change nothing on a ticket that is not eligible. The activity names are `triage`, `classification`, `spec-writing`, `implementation`, `review` and `deployment`.

## needs-info is not an escalation

`needs-info` waits on the reporter for information the ticket lacks. Triage sets it and posts its question, and when the reporter answers, a person sets `needs-triage` again. `escalate to human` waits on a person with authority for a decision the activity could not make. The two labels go to different people, and only `escalate to human` notifies the code owners.

## Hosted email

[hosted/escalation-email.yml](hosted/escalation-email.yml) is a sample GitHub Actions workflow. When `escalate to human` is applied to an issue, it reads `codeowners.md` through `recipients.sh` and emails those addresses the issue's title and a link to it. The checkpoint does not run it: it sits outside `.github/workflows/`, and the core uses the Markdown tracker.

To use it on a GitHub repository whose issues are the tracker:

1. Copy it to `.github/workflows/escalation-email.yml`.
2. Create the repository secret `ESCALATION_SMTP_URL`, the SMTP connection the mail is sent through, in the form `smtp+starttls://<user>:<password>@<server>:587`. It is the only secret the workflow needs.
3. Optionally, set the repository variable `ESCALATION_MAIL_FROM` to the sender, such as `Software factory <factory@your-domain>`. Without it the sender is `factory@example.com`, which most mail servers refuse.
4. Replace the placeholder addresses in `codeowners.md`.

GitHub starts no workflow for a label applied with the `GITHUB_TOKEN` of another workflow. An activity that runs as a workflow and applies the label must use a GitHub App token or a personal access token. A label applied by a person, or by an agent with its own token, starts the workflow.

The mail is sent by [dawidd6/action-send-mail](https://github.com/dawidd6/action-send-mail). Azure DevOps and Jira can send the same mail from their own notification rules on the label or tag.

## Tests

```bash
bash workshop/escalation/tests/escalation-test.sh
```

It checks that `limit.sh` and `limit.ps1` print a limit for each of the seven lanes, that `escalate.sh` swaps the label and posts a record only when the record has its three parts, that every script that escalates calls it, that an escalated ticket is not eligible and becomes eligible once relabelled, that the triage schema check refuses an escalated ticket and runs once a hand edit of the labels field sets `needs-triage`, that the recipients scripts read `codeowners.md`, and that the sample workflow uses the secret documented here. The triage part needs `jq`.

The test is a bash script. By default it runs the bash versions of the scripts. With `WORKSHOP_SHELL=pwsh` it runs the PowerShell versions, and `bash workshop/run-tests.sh` runs it both ways.
