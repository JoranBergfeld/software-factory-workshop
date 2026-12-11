# Escalation

Every lane escalates the same way: one label, one record on the ticket, the same recipients, and a relabel to resume. This page is the contract. A lab guide that escalates links here and says only what is particular to its activity.

| Path | What it is |
| --- | --- |
| [../../codeowners.md](../../codeowners.md) | The addresses told about an escalation, for every lane |
| [limits.yml](limits.yml) | The retry and round limit of each lane. A person owns it. |
| [limit.sh](limit.sh) | Prints one lane's limit |
| [eligible.sh](eligible.sh) | Says whether a ticket is eligible for an activity |
| [recipients.sh](recipients.sh) | Prints the addresses in `codeowners.md` as one comma-separated line |
| [hosted/escalation-email.yml](hosted/escalation-email.yml) | A sample GitHub workflow that emails the code owners |
| [tests/](tests/) | The test of this contract |

## When an activity escalates

An activity escalates in three cases:

- It has used up its limit from `limits.yml`, such as Build's retries to make a failed check pass or the rounds between Build and Review.
- It needs a decision or an authority beyond its boundaries, such as an ambiguous acceptance criterion in Build or a rollback outside policy in Operate.
- A deterministic check rejects the agent's output, as the triage schema gate does with malformed output.

Automation then stops. The activity replaces its trigger label with `escalate to human`, keeps the ticket's other labels, and writes the record. No state label advances. Intake, Specification and every later lane use this one label and have no escalation label of their own.

## The record

The activity adds a comment to the ticket with three parts, each starting on its own line:

1. `What happened:` the failure or the decision the activity met, with the evidence, such as the rules the output broke or the check that failed on the last retry.
2. `What was tried:` what the activity did before it stopped, such as the retries it made or the check it ran, and which labels it changed.
3. `Decision needed:` the decision the person has to make, and how to resume once it is made.

The triage schema gate writes this record. Run step 9 of the [triage lab](../intake/triage/README.md#lab) to see one.

## Who is told

[codeowners.md](../../codeowners.md) at the repository root lists the addresses that receive an escalation, one per line as a list item. One list serves every lane. It ships with placeholder addresses at `example.com`. Replace them with your own.

`bash workshop/escalation/recipients.sh` prints the addresses as one comma-separated line, the form a mail step takes. It exits 1 when the file lists no address.

The Markdown tracker sends no email. On it, an escalation is the label in the ticket's labels field, and `bash workshop/tracker/tracker.sh list | grep 'escalate to human'` lists every escalated ticket. A hosted tracker can send email when the label is applied: see [Hosted email](#hosted-email).

## Limits

[limits.yml](limits.yml) has one entry per lane. The number is how many times the lane may try again before it escalates, and 0 means it escalates on the first failure. For Specification and Review it counts rounds. For the other lanes it counts retries.

| Lane | Limit | What it counts |
| --- | ---: | --- |
| `intake` | 0 | Retries. The schema gate cannot run the agent again. |
| `specification` | 2 | Rounds between the spec drafter and `spec-critic` |
| `build` | 3 | Retries to make a failed check pass |
| `test` | 3 | Retries of a failing test run. No lab uses this lane yet. |
| `review` | 3 | Rounds from Review back to Build with findings |
| `deploy` | 1 | Retries of the deploy command |
| `operate` | 0 | Recovery actions after the first rollback |

An activity reads its limit with one command:

```bash
bash workshop/escalation/limit.sh build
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

`set-labels` replaces every label, so name the ticket's other labels too, such as `type:bug`.

An activity runs only on an eligible ticket: one that carries its trigger label and does not carry `escalate to human`. `eligible.sh` checks this:

```bash
bash workshop/escalation/eligible.sh 4 triage
```

It exits 0 and prints `ticket 4 is eligible for triage: it carries needs-triage.` when the ticket is eligible. It exits 1 with the reason when it is not, and 2 for an unknown activity or ticket. The triage and classification schema gates run it first and change nothing on a ticket that is not eligible. The activity names are `triage`, `classification`, `spec-writing`, `implementation`, `review` and `deployment`.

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

It checks that `limit.sh` prints a limit for each of the seven lanes, that an escalated ticket is not eligible and becomes eligible once relabelled, that the triage schema gate refuses an escalated ticket and runs once a hand edit of the labels field sets `needs-triage`, that `recipients.sh` reads `codeowners.md`, and that the sample workflow uses the secret documented here. The triage part needs `jq`.
