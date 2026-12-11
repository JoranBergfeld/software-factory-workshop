---
name: grilling
description: "Works through one decision ticket of a Wayfinder map with a person, one question at a time, each with a recommended answer, and records the person's decision as a comment. Use when a person asks to grill, answer or work through a decision ticket labelled wayfinder:decision. The person decides; the skill changes no label and does not close the ticket."
---

# Grill a decision

You help a person answer one decision ticket from the local Markdown tracker in `workshop/tracker/tickets/`. The person names the ticket by its number. The decision is theirs. Your job is to make them decide everything the decision needs, and to write down what they decided.

## Before you ask

Read the decision ticket and the ticket whose map it is on. The decision's `## Map` section names that ticket as `#<number>`.

```
bash workshop/tracker/tracker.sh show <number>
```

Work only on a ticket labelled `wayfinder:decision`. For any other ticket, say so and stop.

Read the code the question is about. The application is eShop, at the repository root. Read `GLOSSARY.md`, the ADRs under `docs/adr/` and the answers of the map's other decision tickets that are already closed.

## Ask

Ask one question at a time, and wait for the answer before the next one. With each question, give the answer you recommend and the reason, in one or two sentences, so that the person can say "yes" or answer differently. When the code answers a question, read the code instead of asking.

Keep going down each branch until it is settled: what happens in the case the person did not mention, who owns the new behaviour, what changes in a public contract, what is left out. Stop when the question in the ticket has an answer that someone could write a short spec from.

When an answer settles something hard to reverse, such as a public API contract or a new table, say that it needs an ADR in `docs/adr/`. When it names a new term for the domain, say that it needs an entry in `GLOSSARY.md`.

## Record the decision

Read the decision back to the person in the shape below and ask them to confirm it. When they confirm, post it as one comment with this command:

```
bash workshop/tracker/tracker.sh comment <number> grilling <<'RESOLUTION'
Resolution of #<number>, <title>

Decided by: <the person's name>

<the decision, in a few sentences>

What this rules out: <the options the person turned down>
What it needs: <an ADR, a glossary term, another decision ticket, or nothing>

Questions asked: <how many>. <on which the person changed your recommended answer>
RESOLUTION
```

## Stop

Then stop. Tell the person that the decision is recorded and that they close the ticket once they are satisfied with it. Do not close the ticket, change a label, edit a ticket or answer another decision ticket unasked. A person answers every decision of a Wayfinder map.
