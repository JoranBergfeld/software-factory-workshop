# 02 — Spec

**Coming soon.**

## Purpose

Turn an accepted intake decision into a spec: the behavior, the boundaries, and the acceptance criteria. Large or cross-cutting work should already be on a wayfinder from intake. If the spec reveals new scope, this lane sends it back through that planning pass before build starts.

## The pattern here

| | |
|---|---|
| The agent does | Drafts the spec or the acceptance criteria, linked to the issue. For large work, walks the open decision tickets. |
| The gate decides | The spec template is complete, and the spec links back to the issue. Missing sections fail the check. |
| The human owns | Approves the spec and the scope. Priority stays here too: a finished spec is not a promise to build it. |

## What you will need from intake

- An accepted type and size (`triaged`, or `agent-ready` for small work).
- For `wayfinder` items, a decision map whose child tickets a human has actually answered.

## Not in this module yet

A spec template, a workflow that drafts it, and the check that the template is complete. Until those exist, a human writes the spec in the issue or in a linked document and says so in a comment.
