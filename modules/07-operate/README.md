# 07 — Operate

**Coming soon.**

## Purpose

Watch alerts, triage incidents, and open follow-up issues. The agent can sort and draft. A human owns the response and the postmortem.

## The pattern here

| | |
|---|---|
| The agent does | Watches alerts, proposes a severity, triages, and opens follow-up issues (including one back into intake when the fix is new work). |
| The gate decides | The severity rules and the escalation policy: who is paged, how fast, and which severities a human must acknowledge. |
| The human owns | Incident response and the postmortem. |

## How this connects to intake

A follow-up issue is just an issue. It enters intake like any other: `needs-triage`, then type and size, then the route. An incident caused by a change that intake or review had called low-risk is a bad outcome. In intake that is the `outcome:bad` label, and it demotes the category. The review lane will treat an incident as the same kind of demotion for a risk tier.

## Not in this module yet

An alert webhook, a severity policy file, and a postmortem template. The escalation rules should be config a human owns, the same way [`graduation-policy.json`](../01-intake/step-3-graduation/graduation-policy.json) is config the intake agent only reads.
