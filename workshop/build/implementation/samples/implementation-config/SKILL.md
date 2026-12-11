---
name: implementation-config
description: The configuration of the implementation agent in the workshop's Build lab. The service context it reads, the limits on what it may touch and invoke, the checks it runs before handing over, and how it hands over. Read it before implementing any ticket. A person owns this file; an agent never edits it.
---

# Implementation agent configuration

The implementation agent reads this file before every ticket and does only what it allows. Where a section says `Not written yet.`, the agent has nothing to go on: it stops and escalates. The four steps of the Build lab fill in the four sections. See `workshop/build/implementation/README.md`.

## Service context

Not written yet.

<!--
Step 1 of the lab. What does the agent need to know about the one service it works on?
For example: the service and its folder, the files a typical change touches, how the
service is tested and where its tests live, the conventions its code follows, and the
services that depend on its API or its events.
-->

## Limits

Not written yet.

<!--
Step 2 of the lab, in three lists.
What it can touch: the paths it may change, the branches it may create or commit to,
  and whether it may add or upgrade a dependency.
What it can invoke: network, secrets, shell commands. The invocation in
  workshop/build/implementation/samples/implement.sh enforces part of this with
  --allow-tool and --deny-tool. Write the rest here.
What it must never do silently: for example force-push, skip hooks, or amend someone
  else's commits.
-->

## Checks

Not written yet.

<!--
Step 3 of the lab. The commands the agent runs before it hands over, in order, and what
passing means for each. The number of retries is not written here: the agent reads it
with `bash workshop/escalation/limit.sh build`, from workshop/escalation/limits.yml.
-->

## Handoff

Not written yet.

<!--
Step 4 of the lab. What the agent hands over: the branch candidate/<n> with the change
and its tests, the handoff command that sets ready-for-review, and what the agent tells
the person.
-->
