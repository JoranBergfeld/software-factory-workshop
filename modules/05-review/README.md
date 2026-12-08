# 05 — Review

**Coming soon.**

## Purpose

After a pull request opens, a review agent reads the **diff**, not the issue description, and scores blast radius into a risk tier. The tier changes how deep the human review is. It does not remove the human.

There is always one human gate. An agent never approves its own pull request. GitHub already blocks a self-approval; a ruleset that requires an approving review keeps it that way.

## The pattern here

| | |
|---|---|
| The agent does | Reads the diff, comments, and scores a risk tier from signals such as paths (auth, infra, migrations, public APIs), lines changed, dependency changes, tests around the touched code, and whether the change can be rolled back. |
| The gate decides | A ruleset requires an approving human review. Depth follows the tier. Low: a quick check of the summary and the checks. Medium: a normal code review. High: CODEOWNERS for the area, possibly two reviewers. |
| The human owns | The approval across the merge line. A named reviewer is accountable. |

## Graduation, later

Start strict: every tier, low included, gets a full human review. Record the agent's score against what actually happened (review findings, reverts, incidents). When low-tier pull requests really are low-risk, that tier can earn auto-merge through a deterministic policy a human set up and owns. The agent still does not approve. If a low-tier change causes an incident, that tier goes back to human review.

Which signals and weights go into the score is an open choice. Write them down in config when this lane is built. Do not leave them only inside a prompt.

## Security alerts

Dependabot and CodeQL follow a severity split:

- **Critical and high.** Keep the bot's pull request (the Dependabot update or the autofix). A security pass pre-checks changelog, breaking changes, and exploitability. Then a hard human review. No auto-merge.
- **Medium and low.** Route them into intake so they are prioritised with other work instead of interrupting it.

Push protection and secret scanning stay on as hard gates in every repository.

## Not in this module yet

The diff-scoring workflow, the risk-tier policy file, the ruleset examples, and the security-alert router.
