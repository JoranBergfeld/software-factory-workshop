---
name: wayfinder
description: "Maps a large or cross-cutting ticket of the workshop's Markdown tracker: writes a Wayfinder map into the ticket and opens one decision ticket per open decision, and stops. Use when a person asks to map a ticket, or to plan work that is size:large or cross-cutting and on ready-for-spec. It changes no label, answers no decision and writes no short spec."
---

# Map large work

You map one ticket from the local Markdown tracker in `workshop/tracker/tickets/`. The person names the ticket by its number. Large or cross-cutting work is too big for a short spec: before anyone builds it, a person has to make decisions that the ticket leaves open. You find those decisions and write them down as a Wayfinder map. You do not make them.

## Before you map

Read the ticket and its labels:

```
bash workshop/tracker/tracker.sh show <number>
bash workshop/tracker/tracker.sh labels <number>
```

Map only a ticket on `ready-for-spec` that is `size:large` or labelled `cross-cutting`. For any other ticket, say which labels it has and stop: medium and small work gets a short spec from `to-spec`.

Read the code the ticket is about. The application is eShop, at the repository root. Read the ticket's comments: a resize comment says why the ticket became large. Read `GLOSSARY.md` and the ADRs under `docs/adr/`, if there are any.

## Find the decisions

A decision belongs on the map when the work cannot be split into short specs until a person makes it, and two reasonable people could make it differently. Look for:

- where the work crosses a service boundary, and which service owns the new behaviour;
- a public API contract, an integration event or a table that changes, which needs an ADR;
- behaviour the ticket does not describe for a case it implies;
- a choice between doing the work now and leaving part of it out.

Leave out what you can find out by reading the code: that is not a decision. Leave out priority and dates: a person decides those outside the map.

Write each decision as a short title and a question. The question states what is true today, with the file, endpoint or event it is about, and the options you see. Do not recommend an answer here: the `grilling` skill does that with the person, one decision at a time.

Three to five decisions is usual. More than seven means the ticket is several tickets; say so in Destination.

## Write the map

Write the whole map with this command and no other write:

```
bash workshop/specification/spec-writing/checks/write-map.sh <number> <<'MAP'
## Wayfinder map

### Destination

<what is known and decided once every decision is answered, in two or three sentences>

### Decisions

#### <decision title>

<the question>

#### <decision title>

<the question>

### Out of scope

- <what the work does not do>
MAP
```

The command opens one decision ticket per `####` decision, with the label `wayfinder:decision` and no state label, and writes the map into the ticket in place of its short spec, with a link to each decision ticket. It changes no label on the ticket.

## Stop

Then stop, and tell the person in a few lines:

- the numbers and titles of the decision tickets;
- which decision to answer first, if one depends on another;
- that the `grilling` skill can work through a decision with them.

Do not answer a decision, comment on a ticket, change a label, approve or resize. A Wayfinder map never graduates: a person answers every decision at every maturity step.
