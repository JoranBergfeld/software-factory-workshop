# 03 — Build

**Coming soon.**

## Purpose

The Copilot coding agent implements an accepted change on a branch and opens a pull request. The agent works below the merge line. Nobody, including the agent, pushes straight to the default branch.

## The pattern here

| | |
|---|---|
| The agent does | Implements the change on a branch and opens a pull request. It only picks up issues this factory has marked ready. |
| The gate decides | Required checks start on the pull request. Rulesets block direct pushes to the default branch. |
| The human owns | The change once it merges. The human is accountable for what landed, including work an agent wrote. |

## What you will need from intake

- `agent-ready` on a small, accepted item. The label is necessary and not sufficient: the build lane should also require a `type:*` label and a `size:*` label.
- A spec, once that lane exists, for anything that is not a small bug with an obvious fix.
- The agent's own identity (a GitHub App or a machine user). The coding agent should not open pull requests as the repository owner.

## Not in this module yet

The assignment workflow, the ruleset snippet, and the instruction file the coding agent reads. `agent-ready` is applied by intake so you can see the hand-off. Nothing in this repository assigns the coding agent yet.
