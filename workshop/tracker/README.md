# The Markdown tracker

The local tracker keeps each ticket as one Markdown file in `workshop/tracker/tickets/`. It is the default tracker, and every lab runs on it. It needs Bash and nothing else.

## A ticket

A ticket file is named after its number and title, such as `tickets/1-catalog-api-returns-500-for-a-negative-page-index.md`. It opens with a front matter block that holds the number, the title and the labels, then the body, then the comments:

```markdown
---
id: 1
title: Catalog API returns 500 for a negative page index
labels: ready-for-classification, type:bug
---

## What happened

...

## Comments

### triage-gate, 2026-12-11T09:00:00Z

...
```

The labels field is one line, with the labels separated by commas. A label can contain spaces, as `escalate to human` does, and cannot contain a comma. The state labels, such as `needs-triage` and `ready-for-classification`, sit in the same field as the other labels, such as `type:bug`.

You can edit a ticket file by hand. The commands below do the same edits and keep the format.

## Commands

Run them from the repository root.

| Command | What it does |
| --- | --- |
| `bash workshop/tracker/tracker.sh create bug "<title>"` | Creates a ticket from the bug form and prints its number. The forms are `bug`, `feature` and `chore`. |
| `bash workshop/tracker/tracker.sh import <file>` | Creates a ticket from a file with a title in its front matter, such as a seeded ticket, and prints its number. |
| `bash workshop/tracker/tracker.sh list` | Prints one line per ticket: the number, the labels and the title. |
| `bash workshop/tracker/tracker.sh show <number>` | Prints the ticket. |
| `bash workshop/tracker/tracker.sh labels <number>` | Prints the ticket's labels, one per line. |
| `bash workshop/tracker/tracker.sh set-labels <number> <label>...` | Replaces every label on the ticket with the ones given. Quote a label with a space in it. |
| `echo "<text>" \| bash workshop/tracker/tracker.sh comment <number> <author>` | Adds a comment, stamped with the author and the time in UTC. |
| `bash workshop/tracker/tracker.sh state <number>` | Prints `open` or `closed`. |
| `bash workshop/tracker/tracker.sh close <number>` | Closes the ticket. It keeps its labels and comments. |

A new ticket, created or imported, starts with `needs-triage` and no other label. It is open until it is closed. A closed ticket has the line `state: closed` in its front matter, under the labels. Deploy closes a ticket when its rollout finishes.

`TRACKER_DIR` points the commands at another tickets folder. The tests use it so that they never touch `tickets/`.

## The label mapping

The commands read and write labels through the label mapping that workshop setup writes to `workshop/config.yml`. Its `labels` section names the front matter field that holds the labels and the value each state label is stored as. The checkpoint's mapping stores every state label as itself in the `labels` field, so a ticket looks as shown above. A label the mapping does not name, such as `type:bug`, is stored as it is. [workshop/setup/README.md](../setup/README.md#the-configuration-file) describes the fields. `WORKSHOP_CONFIG` points the commands at another configuration file.

## Hosted trackers

When workshop setup records GitHub Issues, Azure DevOps or Jira as the tracker, these commands go to that tracker instead of `tickets/`:

| Command | What it does on a hosted tracker |
| --- | --- |
| `labels <number>` | Prints the ticket's labels, one per line, as state labels |
| `set-labels <number> <label>...` | Replaces every label on the ticket |
| `comment <number> <author>` | Adds a comment whose first line names the author and the time |
| `path <number>` | Prints the ticket's address, and fails when the tracker has no such ticket |
| `probe` | Prints the number of one ticket. Preflight's `tracker` check runs it. |

The triage lab calls only these commands, so it runs the same way on every tracker and ends with the same state labels. `create`, `import`, `list`, `show`, `state` and `close` are commands of the Markdown tracker only: on a hosted tracker, create, read and close tickets in the tracker itself. Closing a ticket on Azure DevOps or Jira moves it through a workflow that each project defines, and the workshop does not use those workflows.

The commands read labels and write them through the same label mapping. On Azure DevOps the labels are tags, and on Jira `escalate to human` is stored as `escalate-to-human`. The token comes from the environment variable that `tracker-token-variable` in `workshop/config.yml` names. `hosted/` holds one script per tracker with the REST requests it makes. The pages in [workshop/setup/](../setup/README.md#tracker) describe each tracker.

`tests/hosted-test.sh` runs the commands and the triage lab against stand-ins for `gh` and `curl`, kept in `tests/stand-ins/`.

## Issue forms

`forms/` holds the three issue forms: [bug](forms/bug.md), [feature](forms/feature.md) and [chore](forms/chore.md). A form is the body a new ticket starts with. Fill in its sections in the ticket file.

## Agent output

An agent writes its output for a ticket to `workshop/tracker/runs/`, for example `runs/1-triage.json`. A check reads it from there and changes the ticket.
