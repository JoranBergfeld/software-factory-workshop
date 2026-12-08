# 06 — Deploy

**Coming soon.**

## Purpose

Prepare the release and ship it. Production is an environment with reviewers, not a job the agent can finish on its own.

## The pattern here

| | |
|---|---|
| The agent does | Prepares the release notes or changelog and triggers the deploy workflow. |
| The gate decides | Environment protection rules and required reviewers. The workflow stops until those reviewers act. |
| The human owns | The production approval. A named person is accountable for the deploy. |

## What you will need from earlier lanes

- A merged change that already passed review. Deploy does not replace the human on the merge line.
- A GitHub environment (for example `production`) with required reviewers. The agent identity must not be one of those reviewers.

## Not in this module yet

A release workflow, a changelog step, and an environment definition. Environments are repository settings as well as workflow jobs, so the lab will cover both.
