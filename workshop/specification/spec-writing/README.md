# Spec writing

This activity has two core labs and an advanced one. In the spec-critic lab you write `spec-critic`, an agent that critiques a spec and only comments, and fire it on a seeded vague ticket. A deterministic check, the build-ready check, tells you what about a spec a script can judge. The critic covers what it cannot.

In the to-spec lab you write `to-spec`, a skill that drafts the short spec into the ticket. The critic then reviews the draft, and you compare the two and decide where you would step in. You also resize a ticket and see the resize land in the predicted-versus-actual log.

The graduation lab is advanced. You read a prepared ledger of past drafts, decide whether small work has earned graduation, and edit the graduation policy. Then you watch a draft in a category you graduated go to `ready-for-build` with no one approving it.

To work through the activity, read the next three sections for what spec writing owns and what you are given, then do the labs in the [Lab](#lab) section in order. Every lab step that runs a script shows the bash command and then the PowerShell 7 command. Use whichever shell you work in.

## What this activity owns

Spec writing turns a ticket on `ready-for-spec` into a spec that is build-ready. For a `size:medium` ticket that is a short spec, written into the ticket from the [template](spec-template.md): the outcome, the boundaries and the acceptance criteria. The [lane README](../README.md#spec-depth-follows-size) says what other sizes get.

A spec is build-ready when three things hold:

1. The build-ready check passes: every section of the template is filled, the spec links to its ticket, and it has at least one acceptance criterion.
2. Every acceptance criterion is verifiable. Saying whether it is is the critique's main job. Deciding it is a person's judgement until the category of work graduates.
3. A person approves the spec, unless the category has graduated.

The critique also says whether the spec settles something that needs an ADR in `docs/adr/` or a new term in [GLOSSARY.md](../../../GLOSSARY.md). The spec closes with its ticket, and those two records stay in the repository.

Spec writing does not decide priority, and an approved spec is not a commitment to build. Approval sets no priority label and no date. When the work is built stays with a person.

Spec writing can resize a ticket either way without sending it back to Intake. A medium ticket that turns out to be large gets a Wayfinder map in place of its short spec. A ticket that turns out to be small gets its acceptance criteria written into the ticket and goes to Build. Every resize is appended to the [predicted-versus-actual log](../../intake/classification/predicted-vs-actual.tsv) of classification.

## State labels

Spec writing starts on `ready-for-spec`.

| Outcome | Labels the ticket ends with | Comments added |
| --- | --- | --- |
| Build-ready and approved | `ready-for-build`, which replaces `ready-for-spec` | the critique, the approval |
| Approved, but the build-ready check fails | `ready-for-spec`, unchanged | the critique |
| Not yet build-ready | `ready-for-spec`, unchanged | the critique |
| Resized | `ready-for-spec`, with the new `size:` label | the resize |
| Build-ready, in a graduated category | `ready-for-build`, which replaces `ready-for-spec`, with no approval | the critique, the graduation |
| Mapped, for large or cross-cutting work | `ready-for-spec`, unchanged. Each decision ticket is on `wayfinder:decision`. | none |
| More drafts than Specification's round limit | `escalate to human`, which replaces `ready-for-spec` | the escalation record |

`spec-critic`, `to-spec`, `wayfinder` and `grilling` change no label. A person approves a spec with the approval command, and it sets `ready-for-build` only when the build-ready check passes. For a category a person has graduated, the [graduation command](#graduation) sets `ready-for-build` without the approval. A large or cross-cutting ticket is never approved and never graduates: it gets a Wayfinder map. The `size:` and `type:` labels stay as they are, unless the person resizes the ticket.

The build-ready check changes nothing either. It prints its result and exits 0 or 1. From augmentation on, the drafter and `spec-critic` get a limited number of rounds. Past Specification's limit, the command the drafter writes with replaces `ready-for-spec` with `escalate to human` and leaves a record of what happened, what was tried and the decision needed: see [Writing a spec into a ticket](#writing-a-spec-into-a-ticket). A person resumes by replacing `escalate to human` with `ready-for-spec`, as the [escalation contract](../../escalation/README.md) says.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [../../tracker/](../../tracker/README.md) | The Markdown tracker and its commands |
| [spec-template.md](spec-template.md) | The short spec template. Paste it at the end of a ticket's body and fill it in. |
| [checks/build-ready.sh](checks/build-ready.sh) | The build-ready check |
| [seed/vague-catalog-price-filter.md](seed/vague-catalog-price-filter.md) | A vague feature ticket with a short spec written in a hurry |
| [samples/spec-critic.agent.md](samples/spec-critic.agent.md) | A sample `spec-critic`, written as a Copilot custom agent |
| [seed/out-of-stock-item.md](seed/out-of-stock-item.md) | A medium feature ticket with no spec, for the drafter |
| [samples/to-spec/SKILL.md](samples/to-spec/SKILL.md) | A sample `to-spec` skill, which drafts a short spec into a ticket and stops |
| [checks/write-spec.sh](checks/write-spec.sh) | Writes a spec into a ticket on `ready-for-spec`. `to-spec` writes its draft with it. |
| [checks/approve.sh](checks/approve.sh) | Approval: sets `ready-for-build` when the build-ready check passes |
| [checks/resize.sh](checks/resize.sh) | A resize in Specification: replaces the size label and appends to the predicted-versus-actual log |
| [seed/spec-ledger.tsv](seed/spec-ledger.tsv) | The prepared ledger: 98 past drafts of `to-spec` and what a person did to each |
| [graduation-policy.yml](graduation-policy.yml) | The graduation policy. A person owns it. It starts with no grant. |
| [checks/ledger.sh](checks/ledger.sh) | Reads the ledger against the policy, per category |
| [checks/graduate.sh](checks/graduate.sh) | Graduation: sets `ready-for-build` without approval for a graduated category |
| [samples/wayfinder/SKILL.md](samples/wayfinder/SKILL.md) | A sample `wayfinder` skill, which maps large work into decision tickets and stops |
| [samples/grilling/SKILL.md](samples/grilling/SKILL.md) | A sample `grilling` skill, which works through one decision ticket with a person |
| [checks/write-map.sh](checks/write-map.sh) | Writes a Wayfinder map into a large or cross-cutting ticket and opens its decision tickets. `wayfinder` maps with it. |
| [../wayfinder-demo.md](../wayfinder-demo.md) | The instructor script of the demonstration: a resize to large hands off to a Wayfinder map |
| [tests/](tests/) | The tests of the checks and the samples, with recorded critiques, drafts, a map and a resolution |

Each script in `checks/` has a PowerShell 7 version beside it, with the same name ending in `.ps1`. It takes the same arguments and does the same thing. The sections below show the bash command and then the PowerShell command.

### The template

The template is a `## Spec` section with four subsections: `### Ticket`, `### Outcome`, `### Boundaries` and `### Acceptance criteria`. Each holds an HTML comment that says what goes in it. A section that holds only its comment is not filled.

### The build-ready check

```bash
bash workshop/specification/spec-writing/checks/build-ready.sh <number>
```

```powershell
pwsh workshop/specification/spec-writing/checks/build-ready.ps1 <number>
```

It reads the `## Spec` section of the ticket and prints `ticket <number>: build-ready check passed` and exits 0, or prints `ticket <number>: build-ready check failed` and one line per problem and exits 1. It exits 2 when the command is wrong. The problems it finds are:

| Line | When |
| --- | --- |
| `- the ticket has no spec: there is no "## Spec" section` | The ticket has no spec |
| `- the spec has no <name> section` | A subsection of the template is missing |
| `- the <name> section is not filled` | A subsection holds nothing but the template's comment, or an empty `- [ ]` |
| `- the spec does not link to its ticket, #<number>` | The Ticket section names no `#<number>` for this ticket, no URL that ends in `/issues/<number>` and no path to the ticket's file |
| `- the spec has no acceptance criterion` | The Acceptance criteria section has no list item with text |

The check does not read the criteria for meaning. "Filtering is fast" passes it.

### Writing a spec into a ticket

```bash
bash workshop/specification/spec-writing/checks/write-spec.sh <number> < <file with the spec>
```

```powershell
Get-Content -Raw <file with the spec> | pwsh workshop/specification/spec-writing/checks/write-spec.ps1 <number>
```

It reads a `## Spec` section from stdin and puts it into the ticket's body: in place of the ticket's spec when it has one, otherwise before `## Comments`, or at the end. It changes no label and prints `ticket <number>: spec written`. It changes nothing and exits 2 when the ticket is not on `ready-for-spec` or the input does not start with `## Spec`. The sample `to-spec` writes its draft with this command and no other.

The command also keeps the drafter and `spec-critic` from going round forever. Each comment from `spec-critic` on the ticket counts as one round. When the ticket has had more rounds than Specification's limit in [limits.yml](../../escalation/limits.yml), which is 2, the command writes nothing and escalates through the [shared escalation command](../../escalation/README.md#the-escalation-command): `escalate to human` replaces `ready-for-spec`, the record says how many drafts the critic saw, and the command prints `ticket <number>: ready-for-spec -> escalate to human (round limit 2 reached)` and exits 1. With the limit at 2, the first draft and two redrafts are written, and the third redraft escalates. Rounds before the last escalation do not count, so a person who replaces `escalate to human` with `ready-for-spec` gives the drafter a fresh count.

### Approval

```bash
bash workshop/specification/spec-writing/checks/approve.sh <number> --by <name>
```

```powershell
pwsh workshop/specification/spec-writing/checks/approve.ps1 <number> --by <name>
```

A person runs it to approve the spec in a ticket on `ready-for-spec`. It runs the build-ready check first.

| The ticket | What it prints | Exit | What changes |
| --- | --- | --- | --- |
| The check passes | `ticket <number>: ready-for-spec -> ready-for-build (approved by <name>)` | 0 | `ready-for-build` replaces `ready-for-spec`, and a comment in the person's name says the spec is approved and that approval does not set priority |
| The check fails | the check's lines, then `ticket <number>: not approved, it stays on ready-for-spec` | 1 | Nothing |
| `size:large` or `cross-cutting` | `ticket <number>: not approved, it stays on ready-for-spec` and a line that names the Wayfinder map | 1 | Nothing |
| Not on `ready-for-spec`, or no `--by` | a usage line | 2 | Nothing |

A person's approval does not get past a failed check. Approval also sets no priority: the ticket joins the work on `ready-for-build`, and a person decides when it is built.

### Resizing

```bash
bash workshop/specification/spec-writing/checks/resize.sh <number> <small|medium|large> --by <name>
```

```powershell
pwsh workshop/specification/spec-writing/checks/resize.ps1 <number> <small|medium|large> --by <name>
```

It replaces the `size:` label of a ticket on `ready-for-spec`, adds a comment in the person's name, and appends one line to the [predicted-versus-actual log](../../intake/classification/predicted-vs-actual.tsv), with the fields the [classification guide](../../intake/classification/README.md#the-size-override-and-the-log) describes and the source `spec-resize`. The predicted size is the one in the ticket's last passed classification provenance. A ticket that classification did not size, such as a seeded ticket you labelled by hand, gets the size it had before its first resize.

The ticket stays on `ready-for-spec`. The command prints the size change, such as `ticket <number>: size:medium -> size:large (spec resize, predicted medium)`, and what the ticket gets next:

| New size | What the ticket gets next |
| --- | --- |
| `large` | A Wayfinder map in place of its short spec. Approval refuses it. |
| `medium` | A short spec |
| `small` | Its acceptance criteria, written into the ticket from the same template, and then approval, which sends it to Build |

It changes nothing and exits 2 when the ticket is not on `ready-for-spec`, already has that size, or the command is wrong. `SIZE_LOG` points it at another log file, as it does for the size override.

### The ledger

A workshop run does not produce the evidence graduation needs: a handful of drafts in one afternoon says nothing about an override rate. The ledger in [seed/spec-ledger.tsv](seed/spec-ledger.tsv) is prepared for the graduation lab. It stands for three months of a team's drafts, from September to November 2026.

Each line is one spec that `to-spec` drafted, with six fields separated by tabs: the date, the ticket, its type, its size, the outcome and what the person changed. The outcome is one of three:

| Outcome | What the person did |
| --- | --- |
| `approved` | Approved the draft as it was written |
| `edited` | Changed its wording, and kept every criterion's meaning and the size |
| `overridden` | Changed what a criterion checks, removed or added one, or changed the size |

The override rate of a category is the share of its drafts that a person overrode. The progression criteria of [augmentation](#2-augmentation) ask for it to stay low.

```bash
bash workshop/specification/spec-writing/checks/ledger.sh
bash workshop/specification/spec-writing/checks/ledger.sh bug/small
```

```powershell
pwsh workshop/specification/spec-writing/checks/ledger.ps1
pwsh workshop/specification/spec-writing/checks/ledger.ps1 bug/small
```

With no argument, it prints one line per category: the counts, the override rate, whether the ledger is within the policy's thresholds, and the grant. With a category, it prints the same as four lines and exits 0 when the ledger is within the thresholds and 1 when it is outside them. It changes nothing. `SPEC_LEDGER` and `GRADUATION_POLICY` point it at another ledger and another policy.

### The graduation policy

[graduation-policy.yml](graduation-policy.yml) has one entry per category, `<type>/<size>`, for every type and the sizes small and medium. Each entry has four fields:

| Field | What it says |
| --- | --- |
| `grant` | `yes` when a person has granted graduation to the category. Only a person changes it. |
| `minimum-drafts` | The fewest drafts the ledger must hold for the category |
| `maximum-override-percent` | The highest override rate the ledger may show, in percent |
| `edits-count-as-overrides` | `yes` to count edited drafts as overridden ones |

The starting policy grants nothing and asks for 20 drafts and an override rate of 10% or less, with edits not counted. Large work has no entry. An entry for it would have no effect: Wayfinder maps never graduate.

### Graduation

```bash
bash workshop/specification/spec-writing/checks/graduate.sh <number>
```

```powershell
pwsh workshop/specification/spec-writing/checks/graduate.ps1 <number>
```

It takes the place of approval for a graduated category. It reads the policy and the ledger, and moves a ticket on `ready-for-spec` to `ready-for-build` with no person's approval when all of these hold:

1. The ticket is neither `size:large` nor `cross-cutting`.
2. The policy grants graduation to the ticket's category, its `type:` and `size:` labels.
3. The ledger for that category is within the policy's thresholds.
4. The build-ready check passes.
5. The newest comment from `spec-critic` says `Verifiable criteria: <n> of <n>`, where `<n>` is the number of acceptance criteria in the spec.

Then it prints `ticket <number>: ready-for-spec -> ready-for-build (graduated: <type>/<size>)`, adds a comment as `spec-graduation` that says no person approved the spec, and exits 0. Otherwise it prints `ticket <number>: approval is still required, it stays on ready-for-spec` and one line per reason, changes nothing and exits 1. A person can still approve the ticket with [approval](#approval). It exits 2 when the ticket is not on `ready-for-spec` or the command is wrong.

A grant without the evidence does not graduate a category, and neither does evidence without a grant. Like approval, graduation sets no priority.

### Wayfinder maps

Large and cross-cutting work gets a Wayfinder map: the decisions a person has to make before the work can be split into short specs. The lane ships two skills for it. `wayfinder` reads the ticket and the code, finds the open decisions and writes the map. `grilling` works through one decision with a person, a question at a time, and records what the person decided. The [instructor script](../wayfinder-demo.md) shows both on the seeded ticket after a resize to large.

```bash
bash workshop/specification/spec-writing/checks/write-map.sh <number> < <file with the map>
```

```powershell
Get-Content -Raw <file with the map> | pwsh workshop/specification/spec-writing/checks/write-map.ps1 <number>
```

It reads a `## Wayfinder map` section from stdin, with a `### Destination`, a `### Decisions` section that holds one `#### <title>` per decision with its question, and any other sections, such as `### Out of scope`. For each decision it opens a decision ticket with the question and a link back to the ticket. A decision ticket is on `wayfinder:decision` and no state label, so no activity starts on it. The map goes into the ticket in place of its short spec, with one `- [ ] #<number> <title>` line per decision, and the ticket's labels stay as they are. It prints `ticket <number>: Wayfinder map written, decisions #<a>, #<b>, ...`.

It changes nothing and exits 2 when the ticket is not on `ready-for-spec`, is neither `size:large` nor `cross-cutting`, already has a map, or the input has no `## Wayfinder map` or no decision.

A person closes each decision ticket once it is answered. When every decision is closed, a person splits the work into tickets that are small enough for a short spec.

## Maturity steps

The maturity curve of spec writing is who writes the spec. The critique runs at every step.

The progression criteria are about the critique and the drafts:

- Does the critique raise what a person reviewing the spec would raise? A person reading each critique notes what it missed and what it raised that did not matter.
- How often does a person change a criterion, or the size, in a spec the agent drafted? That is the override rate, counted per category of work: a type and a size, such as small bugs.

The workshop shows what each step needs. It does not measure these rates.

### 0. Baseline

A person writes the spec from the template and runs the build-ready check. Another person reads the spec, judges each criterion, and sets `ready-for-build`. No agent runs.

Progression criteria: the template and the build-ready check exist, and the team can say what it looks for in a spec well enough to write it into an agent: what makes a criterion verifiable and when a decision needs an ADR. That is the output contract `spec-critic` gets.

### 1. Decoration

A person writes the spec. `spec-critic` critiques it and only comments. The person acts on the critique, runs the check, and approves the spec when it is build-ready. The spec-critic lab builds this step.

Progression criteria: over a run of specs, the critique raises what a person reviewing them would raise, and rarely raises what does not matter.

### 2. Augmentation

The `to-spec` skill drafts the spec into the ticket. `spec-critic` reviews the draft. A person compares the draft with the critique, edits the draft and approves it. Approval sets `ready-for-build` only when the build-ready check passes. The person also resizes the ticket when the draft shows the size is wrong. The to-spec lab builds this step.

Progression criteria: for one category of work, such as small bugs, the override rate on approved drafts stays low, measured on a ledger of real work.

### 3. Graduation

For a category a person has graduated, the agent's draft is build-ready without waiting: when the build-ready check passes and the critique finds every criterion verifiable, the [graduation command](#graduation) moves the ticket to `ready-for-build` with no person involved. Graduation needs a grant in the policy and a ledger within the policy's thresholds. The person who granted graduation can withdraw it, and can override any single spec. Wayfinder maps never graduate. The graduation lab builds this step on a prepared ledger.

Progression criteria: graduation is the last step. The grant is reviewed against the override rate it was granted on.

## Lab

Run every command from the repository root in the dev container. Each step shows the bash command first and then the PowerShell 7 command. The activity has two core labs and an advanced one. Do the spec-critic lab first: the to-spec lab uses the critic you write in it. The graduation lab comes last.

### The spec-critic lab

This lab works at the decoration step: you write the spec, and the agent critiques it.

1. Import the seeded ticket and give it the labels Classification would have left on it.

   ```bash
   n=$(bash workshop/tracker/tracker.sh import workshop/specification/spec-writing/seed/vague-catalog-price-filter.md)
   bash workshop/tracker/tracker.sh set-labels "$n" ready-for-spec size:medium type:feature
   bash workshop/tracker/tracker.sh list
   ```

   ```powershell
   $n = pwsh workshop/tracker/tracker.ps1 import workshop/specification/spec-writing/seed/vague-catalog-price-filter.md
   pwsh workshop/tracker/tracker.ps1 set-labels $n ready-for-spec size:medium type:feature
   pwsh workshop/tracker/tracker.ps1 list
   ```

   You should see a line with the ticket's number, `ready-for-spec, size:medium, type:feature` and `Let customers filter the catalog by price`. The rest of the lab calls that number `$n`, in both shells. Set it again if you open a new shell.

2. Run the build-ready check on the ticket.

   ```bash
   bash workshop/specification/spec-writing/checks/build-ready.sh "$n"
   ```

   ```powershell
   pwsh workshop/specification/spec-writing/checks/build-ready.ps1 $n
   ```

   You should see `ticket <number>: build-ready check failed` and `- the Ticket section is not filled`. The hurried spec forgot to link its ticket.

3. Open the ticket file (`bash workshop/tracker/tracker.sh path "$n"` or `pwsh workshop/tracker/tracker.ps1 path $n` prints its path). Under `### Ticket`, replace the comment with `#` and the ticket's number, such as `#5`. Run the check again.

   You should see `ticket <number>: build-ready check passed`. Now read the four acceptance criteria. The check passed a spec whose criteria say "easy to use" and "fast". That is what a script cannot judge.

4. Decide three things about your critic, and write them down:

   - What it checks. Whether each acceptance criterion is verifiable is its main job. Decide what verifiable means for your team. Decide whether it also checks for an ADR and a glossary term, and what else, if anything.
   - The shape of its output. A table per criterion, a list, or one line per problem. Decide which lines a person, or a later check, must find in the same place every time.
   - When it runs. When a person asks for it, after the build-ready check passes, every time the spec changes, or as soon as the ticket gets `ready-for-spec`.

   You should see nothing change. Your notes are what you build the critic from.

5. Activate the sample agent by copying it to where Copilot discovers agents.

   ```bash
   mkdir -p .github/agents
   cp workshop/specification/spec-writing/samples/spec-critic.agent.md .github/agents/spec-critic.agent.md
   ```

   ```powershell
   New-Item -ItemType Directory -Force .github/agents
   Copy-Item workshop/specification/spec-writing/samples/spec-critic.agent.md .github/agents/spec-critic.agent.md
   ```

   You should see an agent named `spec-critic` in the agent picker of your Copilot surface: `/agent` in Copilot CLI, or the agents list of the chat view in VS Code. Restart Copilot CLI if it was running when you copied the file.

6. Make the agent yours. Open `.github/agents/spec-critic.agent.md` and change what it checks and the shape of its critique to match your notes from step 4. Keep the rule that it only comments: its one command is `tracker.sh comment`, and it has no `edit` tool.

   You should see nothing change yet.

7. Fire the critic. Select `spec-critic` and ask it: `Critique the spec in ticket <number>.` Copilot asks before it runs the comment command. Allow it.

   You should see a comment from `spec-critic` at the end of `bash workshop/tracker/tracker.sh show "$n"` (`pwsh workshop/tracker/tracker.ps1 show $n` in PowerShell). With the sample's shape it has a table of the four criteria, then `Verifiable criteria:`, `ADR:` and `Glossary:` lines. The agent's judgement can differ from the [recorded critique](tests/recorded/vague-catalog-price-filter-critique.md), which finds one of four criteria verifiable, asks for an ADR for the new table of price bands, and names `price band` as a new term.

8. Check what the critic did not do.

   ```bash
   bash workshop/tracker/tracker.sh labels "$n"
   git status --short
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 labels $n
   git status --short
   ```

   You should see `ready-for-spec`, `size:medium` and `type:feature`, the labels the ticket had before. `git status` shows no change outside `workshop/tracker/tickets/` and `.github/agents/`.

9. Act on the critique as the writer of the spec. Rewrite each criterion it called unverifiable so that it names an action and a result. Note in the Boundaries section which ADR and glossary entry the work will add. Run the check, then fire the critic again.

   You should see the check pass and a second critique with more criteria verifiable than the first.

10. Approve the spec as the person who owns it.

    ```bash
    bash workshop/specification/spec-writing/checks/approve.sh "$n" --by "$USER"
    bash workshop/tracker/tracker.sh list
    ```

    ```powershell
    pwsh workshop/specification/spec-writing/checks/approve.ps1 $n --by ([Environment]::UserName)
    pwsh workshop/tracker/tracker.ps1 list
    ```

    You should see `ticket <number>: ready-for-spec -> ready-for-build (approved by <you>)`, and the ticket on `ready-for-build, size:medium, type:feature`. Build starts on that label.

### The to-spec lab

This lab works at the augmentation step: an agent drafts the spec, the critic reviews the draft, and you decide what to change before you approve it.

1. Import the seeded medium ticket and give it the labels Classification would have left on it.

   ```bash
   m=$(bash workshop/tracker/tracker.sh import workshop/specification/spec-writing/seed/out-of-stock-item.md)
   bash workshop/tracker/tracker.sh set-labels "$m" ready-for-spec size:medium type:feature
   bash workshop/tracker/tracker.sh list
   ```

   ```powershell
   $m = pwsh workshop/tracker/tracker.ps1 import workshop/specification/spec-writing/seed/out-of-stock-item.md
   pwsh workshop/tracker/tracker.ps1 set-labels $m ready-for-spec size:medium type:feature
   pwsh workshop/tracker/tracker.ps1 list
   ```

   You should see a line with the ticket's number, `ready-for-spec, size:medium, type:feature` and `Show customers when an item is out of stock`. The rest of the lab calls that number `$m`, in both shells. Set it again if you open a new shell.

2. Try to approve the ticket before anything is drafted.

   ```bash
   bash workshop/specification/spec-writing/checks/approve.sh "$m" --by "$USER"
   echo "exit code $?"
   ```

   ```powershell
   pwsh workshop/specification/spec-writing/checks/approve.ps1 $m --by ([Environment]::UserName)
   "exit code $LASTEXITCODE"
   ```

   You should see `- the ticket has no spec: there is no "## Spec" section`, `ticket <number>: not approved, it stays on ready-for-spec` and `exit code 1`. A person's approval does not get past a failed build-ready check.

3. Decide three things about your drafter, and write them down:

   - What it reads before it drafts: the ticket, the template, the code it names, the glossary, the ADRs, earlier specs.
   - How it writes criteria. Use what you decided "verifiable" means for your critic, so that the drafter writes to the same standard.
   - Where it stops. The sample writes the draft and stops: no label, no comment, no approval, no resize. Decide whether yours should also run the build-ready check, or ask the critic.

   You should see nothing change. Your notes are what you build the drafter from.

4. Activate the sample skill by copying it to where Copilot discovers skills.

   ```bash
   mkdir -p .github/skills
   cp -r workshop/specification/spec-writing/samples/to-spec .github/skills/to-spec
   ```

   ```powershell
   New-Item -ItemType Directory -Force .github/skills
   Copy-Item -Recurse workshop/specification/spec-writing/samples/to-spec .github/skills/to-spec
   ```

   You should see `.github/skills/to-spec/SKILL.md` next to the `workshop-setup` skill. Restart Copilot CLI if it was running when you copied the folder. The name `to-spec` collides with no skill eShop ships. The [test](tests/to-spec-test.sh) checks that.

5. Make the skill yours. Open `.github/skills/to-spec/SKILL.md` and change what it reads and how it writes criteria to match your notes from step 3. Keep its one write, `write-spec.sh`, and keep it from changing labels.

   You should see nothing change yet.

6. Fire the drafter. Ask Copilot: `Use the to-spec skill to draft the spec for ticket <number>.` Copilot asks before it runs `write-spec.sh`. Allow it.

   You should see `ticket <number>: spec written`, and a `## Spec` section in `bash workshop/tracker/tracker.sh show "$m"` (`pwsh workshop/tracker/tracker.ps1 show $m`) with the four sections filled. The agent tells you which choices it made that the ticket left open and whether the size looks wrong. Its draft can differ from the [recorded draft](tests/recorded/out-of-stock-draft.md), which changes the web app and leaves the Catalog API's contract as it is.

7. Check what the drafter did not do, then run the build-ready check.

   ```bash
   bash workshop/tracker/tracker.sh labels "$m"
   bash workshop/specification/spec-writing/checks/build-ready.sh "$m"
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 labels $m
   pwsh workshop/specification/spec-writing/checks/build-ready.ps1 $m
   ```

   You should see `ready-for-spec`, `size:medium` and `type:feature`, the labels the ticket had before, and `ticket <number>: build-ready check passed`. If the check fails, its lines say what the draft left out. Ask the drafter to redraft: the new draft replaces the old one.

8. Fire the critic on the draft. Select `spec-critic` and ask it: `Critique the spec in ticket <number>.`

   You should see a comment from `spec-critic` at the end of the ticket. The [recorded critique of the recorded draft](tests/recorded/out-of-stock-draft-critique.md) finds three of four criteria verifiable. It calls "The stock shown is current" unverifiable, and finds no ADR and no new term.

9. Compare the drafter and the critic. For each criterion, note whether the critic agreed with the drafter, and whether you agree with either of them. Then write down where you would step in for this kind of ticket: at the draft, at the critique, at your edit, at approval, or not at all.

   You should see nothing change. Your notes are the start of the override rate: each criterion you change in an agent's draft is one override.

10. Edit the draft as the person who owns the spec. Open the ticket file (`bash workshop/tracker/tracker.sh path "$m"` or `pwsh workshop/tracker/tracker.ps1 path $m`) and rewrite each criterion you disagree with. Run the build-ready check again.

    You should see `ticket <number>: build-ready check passed`.

11. Approve the spec.

    ```bash
    bash workshop/specification/spec-writing/checks/approve.sh "$m" --by "$USER"
    bash workshop/tracker/tracker.sh show "$m" | tail -n 3
    ```

    ```powershell
    pwsh workshop/specification/spec-writing/checks/approve.ps1 $m --by ([Environment]::UserName)
    pwsh workshop/tracker/tracker.ps1 show $m | Select-Object -Last 3
    ```

    You should see `ticket <number>: ready-for-spec -> ready-for-build (approved by <you>)` and a comment in your name: `Approved the spec. The build-ready check passed. Approval does not set priority.` The ticket has no priority label and no date. Approval says the spec is good enough to build. When it is built is decided by a person.

12. Resize a ticket up. Import the seeded ticket again, and decide that the work is large: a customer who already has the item in the shopping bag must be told at checkout, which changes the Basket API and Ordering as well as the web app.

    ```bash
    r=$(bash workshop/tracker/tracker.sh import workshop/specification/spec-writing/seed/out-of-stock-item.md)
    bash workshop/tracker/tracker.sh set-labels "$r" ready-for-spec size:medium type:feature
    bash workshop/specification/spec-writing/checks/resize.sh "$r" large --by "$USER"
    tail -n 1 workshop/intake/classification/predicted-vs-actual.tsv
    ```

    ```powershell
    $r = pwsh workshop/tracker/tracker.ps1 import workshop/specification/spec-writing/seed/out-of-stock-item.md
    pwsh workshop/tracker/tracker.ps1 set-labels $r ready-for-spec size:medium type:feature
    pwsh workshop/specification/spec-writing/checks/resize.ps1 $r large --by ([Environment]::UserName)
    Get-Content workshop/intake/classification/predicted-vs-actual.tsv -Tail 1
    ```

    You should see `ticket <number>: size:medium -> size:large (spec resize, predicted medium)` and the line `It stays on ready-for-spec and gets a Wayfinder map in place of a short spec.` The log's last line has the ticket's number, `feature`, `medium`, `large`, `spec-resize` and your name. `bash workshop/specification/spec-writing/checks/approve.sh "$r" --by "$USER"` (or `pwsh workshop/specification/spec-writing/checks/approve.ps1 $r --by ([Environment]::UserName)`) now refuses the ticket and names the Wayfinder map. The ticket never went back to Intake.

13. Resize the same ticket down. Decide that you were wrong twice: hiding the button on the item page is all the work, and it is small.

    ```bash
    bash workshop/specification/spec-writing/checks/resize.sh "$r" small --by "$USER"
    tail -n 2 workshop/intake/classification/predicted-vs-actual.tsv
    ```

    ```powershell
    pwsh workshop/specification/spec-writing/checks/resize.ps1 $r small --by ([Environment]::UserName)
    Get-Content workshop/intake/classification/predicted-vs-actual.tsv -Tail 2
    ```

    You should see `ticket <number>: size:large -> size:small (spec resize, predicted medium)` and a second line in the log with `medium`, `small` and `spec-resize`. The predicted size stays the one Classification left. The ticket stays on `ready-for-spec` until its acceptance criteria are written into it and you approve it. Then it goes to Build.

### The graduation lab

This lab is advanced. It works at the step from augmentation to graduation: you judge the evidence and decide what a person delegates. Do the to-spec lab first.

1. Read the ledger against the starting policy.

   ```bash
   bash workshop/specification/spec-writing/checks/ledger.sh
   ```

   ```powershell
   pwsh workshop/specification/spec-writing/checks/ledger.ps1
   ```

   You should see six categories. Only `bug/small` is within the thresholds: 26 drafts, 2 overridden, an override rate of 8%. No category has a grant.

2. Decide whether small work has earned graduation. Read the numbers per category, and the lines behind them:

   ```bash
   bash workshop/specification/spec-writing/checks/ledger.sh bug/small
   grep -P '\tbug\tsmall\t(edited|overridden)' workshop/specification/spec-writing/seed/spec-ledger.tsv
   ```

   ```powershell
   pwsh workshop/specification/spec-writing/checks/ledger.ps1 bug/small
   Get-Content workshop/specification/spec-writing/seed/spec-ledger.tsv | Select-String '\tbug\tsmall\t(edited|overridden)'
   ```

   You should see the five drafts of small bugs that a person changed. Weigh these readings of the same numbers, and write down your answer:

   - Small is not one category. Small bugs are at 8%. Small features are at 8% too, but on 12 drafts, fewer than the policy asks for. Small chores are at 18%. All 60 small drafts together are at 12%.
   - Both overrides of small bugs are among the last five, from 14 November on. The rate over the last five drafts is 40%. Did the drafter get worse, or did the tickets change?
   - The override on 24 November resized the ticket to medium. That is a miss of Classification as much as of the drafter. Decide whether it counts.
   - An edit changes wording and keeps the criteria. Counting edits puts small bugs at 19%.

3. Edit the policy to say what you decided. Open [graduation-policy.yml](graduation-policy.yml). To graduate small bugs, set `grant: yes` under `bug/small:`. Change a threshold, or `edits-count-as-overrides`, if your reading of step 2 says so. Run the ledger again.

   You should see the grant and the thresholds you set. If your thresholds put `bug/small` outside, your grant has no effect: graduation needs both.

4. Import the seeded ticket as a small bug and write the recorded small draft into it, with its critique. The draft and the critique stand in for `to-spec` and `spec-critic`, so the result does not depend on the model.

   ```bash
   g=$(bash workshop/tracker/tracker.sh import workshop/specification/spec-writing/seed/out-of-stock-item.md)
   bash workshop/tracker/tracker.sh set-labels "$g" ready-for-spec size:small type:bug
   sed "s/^#1$/#$g/" workshop/specification/spec-writing/tests/recorded/out-of-stock-small-draft.md |
     bash workshop/specification/spec-writing/checks/write-spec.sh "$g"
   sed "s/#1$/#$g/" workshop/specification/spec-writing/tests/recorded/out-of-stock-small-draft-critique.md |
     bash workshop/tracker/tracker.sh comment "$g" spec-critic
   ```

   ```powershell
   $g = pwsh workshop/tracker/tracker.ps1 import workshop/specification/spec-writing/seed/out-of-stock-item.md
   pwsh workshop/tracker/tracker.ps1 set-labels $g ready-for-spec size:small type:bug
   (Get-Content -Raw workshop/specification/spec-writing/tests/recorded/out-of-stock-small-draft.md) -replace '(?m)^#1(?=\r?$)', "#$g" |
     pwsh workshop/specification/spec-writing/checks/write-spec.ps1 $g
   (Get-Content -Raw workshop/specification/spec-writing/tests/recorded/out-of-stock-small-draft-critique.md) -replace '(?m)#1(?=\r?$)', "#$g" |
     pwsh workshop/tracker/tracker.ps1 comment $g spec-critic
   ```

   You should see `ticket <number>: spec written`. The critique says `Verifiable criteria: 2 of 2`.

5. Run graduation on it.

   ```bash
   bash workshop/specification/spec-writing/checks/graduate.sh "$g"
   ```

   ```powershell
   pwsh workshop/specification/spec-writing/checks/graduate.ps1 $g
   ```

   With `bug/small` granted and within the thresholds, you should see `ticket <number>: ready-for-spec -> ready-for-build (graduated: bug/small)` and a comment from `spec-graduation` that says no person approved the spec. With either one missing, you should see `ticket <number>: approval is still required, it stays on ready-for-spec` and the reason.

6. Try the same draft in a category you did not graduate. Import the ticket again as `size:small type:feature`, write the draft and the critique as in step 4, and run graduation.

   You should see `approval is still required` and `- the graduation policy grants no graduation to feature/small`. The ticket stays on `ready-for-spec` until a person approves it.

7. Try to graduate large work. Add an entry for `feature/large` to the policy with `grant: yes`. Resize a ticket to large as in step 12 of the to-spec lab and run graduation on it.

   You should see `- the ticket is size:large: it gets a Wayfinder map, and Wayfinder maps never graduate`. `ledger.sh feature/large` (or `ledger.ps1 feature/large`) prints `grant: no`. Remove the entry again.

## Extra work

- Write a check that reads the critic's `Verifiable criteria:` line from the newest `spec-critic` comment and fails unless every criterion is verifiable. Add a case for it, with a recorded critique, to a test in `tests/`, and run `bash workshop/run-tests.sh`.
- Change when the critic runs: tell it to run the build-ready check first, and to post nothing but the check's output when the check fails. Compare the two critiques of a spec with a missing section.
- Write a second seeded ticket whose spec is clear but settles nothing durable, and see whether the critic says `ADR: not needed` and `Glossary: none`.
- Draft the small ticket from step 13 of the to-spec lab. The sample skill writes one line each for the ticket, the outcome and the boundaries of a small ticket and puts the work into the criteria. Approve it and see it go to `ready-for-build`.
- Tell the drafter to ask `spec-critic` for a critique of its own draft and redraft once before it stops. Compare the first critique of the redraft with the one in step 8.
- Record your own draft and critique for a ticket in `tests/recorded/`, and add a case to [tests/to-spec-test.sh](tests/to-spec-test.sh) that writes the draft and approves it. Run `bash workshop/run-tests.sh`.
- Add a threshold to the policy for the most recent drafts, such as no more than one override in the last ten, and teach `ledger.sh` to read it. Add a case to [tests/graduation-test.sh](tests/graduation-test.sh). Does small bugs' answer change?
- Demotion: write down what would make you withdraw the grant you gave in the graduation lab, as a threshold the ledger could show.

## Optional

- Fire the same critic on the same spec in a second Copilot surface, such as VS Code after Copilot CLI, and compare the two critiques.
- Import the vague price filter ticket again, give it the labels from step 1 of the spec-critic lab, and draft its spec with `to-spec`. The draft replaces the hurried spec. Compare it with the spec you rewrote by hand.
