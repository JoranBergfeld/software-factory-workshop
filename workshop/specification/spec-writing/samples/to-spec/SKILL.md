---
name: to-spec
description: "Drafts a short spec into one ticket of the workshop's Markdown tracker, from the spec template, and stops. Use when a person asks to draft, write or redraft the spec of a ticket that is on ready-for-spec. It changes no label, posts no comment and does not approve the spec."
---

# Draft a short spec

You draft the spec of one ticket from the local Markdown tracker in `workshop/tracker/tickets/`. The person names the ticket by its number. You write the draft into the ticket and stop. A critic reviews your draft, and a person edits it and approves it.

## Before you draft

Read the ticket and its labels:

```
bash workshop/tracker/tracker.sh show <number>
bash workshop/tracker/tracker.sh labels <number>
```

Draft only for a ticket on `ready-for-spec`. For any other ticket, say which label it is on and stop.

Look at the ticket's size label.

- `size:medium`: draft a short spec.
- `size:small`: draft the same template, with one line each for the ticket, the outcome and the boundaries, and put the work into the acceptance criteria.
- `size:large`, or a ticket labelled `cross-cutting`: draft nothing. That work gets a Wayfinder map. Say so and stop.

Read the spec template, `workshop/specification/spec-writing/spec-template.md`, and the code the ticket is about. The application is eShop, at the repository root. Read `GLOSSARY.md` and the ADRs under `docs/adr/`, if there are any.

## Draft

Fill the four sections of the template:

- Ticket: `#<number>`, the ticket you are drafting for.
- Outcome: what is true once the work is done, and for whom, in one or two sentences.
- Boundaries: the files, services, endpoints and pages the work changes, and what it leaves as it is. Name every decision that is hard to reverse, such as a new table or a change to a public API contract.
- Acceptance criteria: one list item per criterion, each with an empty checkbox. Each criterion says what someone does and what they then see, precisely enough that a person or a test can check it.

Use the ticket's own words for the outcome where they are precise. Invent no requirement the ticket does not ask for. Where the ticket leaves a choice open, write the choice you made into Boundaries so that the person sees it.

## Write the draft into the ticket

Write the whole `## Spec` section, from its heading to the last criterion, with this command and no other write:

```
bash workshop/specification/spec-writing/checks/write-spec.sh <number> <<'SPEC'
## Spec
...
SPEC
```

The command puts the spec into the ticket's body, in place of an earlier spec if there is one. It changes no label.

## Stop

Then stop, and tell the person in a few lines:

- that the draft is in the ticket;
- each choice you made that the ticket left open;
- whether the size looks wrong to you, and why. You do not resize the ticket. A person decides.

Do not edit the ticket in any other way. Do not change its labels, comment on it, approve the spec or resize the ticket. Do not decide the ticket's priority. A person decides each of those.
