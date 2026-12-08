# 04 — Test

**Coming soon.**

## Purpose

Tests and a coverage signal on the pull request the build lane opened. The numbers are a gate. The strategy behind the numbers is a human decision.

## The pattern here

| | |
|---|---|
| The agent does | Writes or updates tests, runs them, and reports coverage for the lines the change touched. |
| The gate decides | Required status checks: the tests pass, and coverage stays at or above the threshold a human set. |
| The human owns | What "enough" means, which behavior must be tested, and when a threshold change is honest rather than a way to go green. |

## What you will need from earlier lanes

- A pull request from the build lane, with required checks available to turn on.
- A coverage threshold stored as config a human reviews, the same way intake stores graduation thresholds. The agent reports the number. It does not edit the threshold to pass.

## Not in this module yet

A test workflow, a coverage check, and the config file for the threshold.
