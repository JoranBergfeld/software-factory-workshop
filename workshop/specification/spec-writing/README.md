# Spec writing

You write `spec-critic`, an agent that critiques a spec and only comments, and fire it on a seeded vague ticket. A deterministic check, the build-ready check, tells you what about a spec a script can judge. The critic covers what it cannot.

## What this activity owns

Spec writing turns a ticket on `ready-for-spec` into a spec that is build-ready. For a `size:medium` ticket that is a short spec, written into the ticket from the [template](spec-template.md): the outcome, the boundaries and the acceptance criteria. The [lane README](../README.md#spec-depth-follows-size) says what other sizes get.

A spec is build-ready when three things hold:

1. The build-ready check passes: every section of the template is filled, the spec links to its ticket, and it has at least one acceptance criterion.
2. Every acceptance criterion is verifiable. Saying whether it is is the critique's main job. Deciding it is a person's judgement until the category of work graduates.
3. A person approves the spec, unless the category has graduated.

The critique also says whether the spec settles something that needs an ADR in `docs/adr/` or a new term in [GLOSSARY.md](../../../GLOSSARY.md). The spec closes with its ticket, and those two records stay in the repository.

Spec writing does not decide priority, and an approved spec is not a commitment to build.

## State labels

Spec writing starts on `ready-for-spec`.

| Outcome | Labels the ticket ends with | Comments added |
| --- | --- | --- |
| Build-ready and approved | `ready-for-build`, which replaces `ready-for-spec` | the critique |
| Not yet build-ready | `ready-for-spec`, unchanged | the critique |

`spec-critic` changes no label. In this lab a person sets `ready-for-build` by hand once the spec is build-ready. The `size:` and `type:` labels stay as they are, unless the person resizes the ticket.

The build-ready check changes nothing either. It prints its result and exits 0 or 1. From augmentation on, an agent that cannot get a spec past it replaces `ready-for-spec` with `escalate to human` and leaves a record of what happened, what was tried and the decision needed. A person resumes by replacing `escalate to human` with `ready-for-spec`, as the [escalation contract](../../escalation/README.md) says.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [../../tracker/](../../tracker/README.md) | The Markdown tracker and its commands |
| [spec-template.md](spec-template.md) | The short spec template. Paste it at the end of a ticket's body and fill it in. |
| [checks/build-ready.sh](checks/build-ready.sh) | The build-ready check |
| [seed/vague-catalog-price-filter.md](seed/vague-catalog-price-filter.md) | A vague feature ticket with a short spec written in a hurry |
| [samples/spec-critic.agent.md](samples/spec-critic.agent.md) | A sample `spec-critic`, written as a Copilot custom agent |
| [tests/](tests/) | The tests of the check and the sample, with a recorded critique of the seeded ticket |

### The template

The template is a `## Spec` section with four subsections: `### Ticket`, `### Outcome`, `### Boundaries` and `### Acceptance criteria`. Each holds an HTML comment that says what goes in it. A section that holds only its comment is not filled.

### The build-ready check

```bash
bash workshop/specification/spec-writing/checks/build-ready.sh <number>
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

A person writes the spec. `spec-critic` critiques it and only comments. The person acts on the critique, runs the check, and sets `ready-for-build` when the spec is build-ready. This lab builds this step.

Progression criteria: over a run of specs, the critique raises what a person reviewing them would raise, and rarely raises what does not matter.

### 2. Augmentation

The `to-spec` skill drafts the spec into the ticket. `spec-critic` reviews the draft. A person edits the draft and approves it by setting `ready-for-build`. This lab does not build this step. The to-spec lab (#33) does.

Progression criteria: for one category of work, such as small bugs, the override rate on approved drafts stays low, measured on a ledger of real work.

### 3. Graduation

For a category a person has graduated, the agent's draft is build-ready without waiting: when the build-ready check passes and the critique finds every criterion verifiable, the ticket moves to `ready-for-build` with no person involved. The person who granted graduation can withdraw it, and can override any single spec. Wayfinder maps never graduate. This lab does not build this step. The graduation lab (#34) works on the evidence for it.

Progression criteria: graduation is the last step. The grant is reviewed against the override rate it was granted on.

## Lab

Run every command from the repository root in the dev container. The lab works at the decoration step: you write the spec, and the agent critiques it.

1. Import the seeded ticket and give it the labels Classification would have left on it.

   ```bash
   n=$(bash workshop/tracker/tracker.sh import workshop/specification/spec-writing/seed/vague-catalog-price-filter.md)
   bash workshop/tracker/tracker.sh set-labels "$n" ready-for-spec size:medium type:feature
   bash workshop/tracker/tracker.sh list
   ```

   You should see a line with the ticket's number, `ready-for-spec, size:medium, type:feature` and `Let customers filter the catalog by price`. The rest of the lab calls that number `$n`. Set it again if you open a new shell.

2. Run the build-ready check on the ticket.

   ```bash
   bash workshop/specification/spec-writing/checks/build-ready.sh "$n"
   ```

   You should see `ticket <number>: build-ready check failed` and `- the Ticket section is not filled`. The hurried spec forgot to link its ticket.

3. Open the ticket file (`bash workshop/tracker/tracker.sh path "$n"` prints its path). Under `### Ticket`, replace the comment with `#` and the ticket's number, such as `#5`. Run the check again.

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

   You should see an agent named `spec-critic` in the agent picker of your Copilot surface: `/agent` in Copilot CLI, or the agents list of the chat view in VS Code. Restart Copilot CLI if it was running when you copied the file.

6. Make the agent yours. Open `.github/agents/spec-critic.agent.md` and change what it checks and the shape of its critique to match your notes from step 4. Keep the rule that it only comments: its one command is `tracker.sh comment`, and it has no `edit` tool.

   You should see nothing change yet.

7. Fire the critic. Select `spec-critic` and ask it: `Critique the spec in ticket <number>.` Copilot asks before it runs the comment command. Allow it.

   You should see a comment from `spec-critic` at the end of `bash workshop/tracker/tracker.sh show "$n"`. With the sample's shape it has a table of the four criteria, then `Verifiable criteria:`, `ADR:` and `Glossary:` lines. The agent's judgement can differ from the [recorded critique](tests/recorded/vague-catalog-price-filter-critique.md), which finds one of four criteria verifiable, asks for an ADR for the new table of price bands, and names `price band` as a new term.

8. Check what the critic did not do.

   ```bash
   bash workshop/tracker/tracker.sh labels "$n"
   git status --short
   ```

   You should see `ready-for-spec`, `size:medium` and `type:feature`, the labels the ticket had before. `git status` shows no change outside `workshop/tracker/tickets/` and `.github/agents/`.

9. Act on the critique as the writer of the spec. Rewrite each criterion it called unverifiable so that it names an action and a result. Note in the Boundaries section which ADR and glossary entry the work will add. Run the check, then fire the critic again.

   You should see the check pass and a second critique with more criteria verifiable than the first.

10. Approve the spec as the person who owns it, by replacing `ready-for-spec` with `ready-for-build`.

    ```bash
    bash workshop/tracker/tracker.sh set-labels "$n" ready-for-build size:medium type:feature
    bash workshop/tracker/tracker.sh list
    ```

    You should see the ticket on `ready-for-build, size:medium, type:feature`. Build starts on that label.

## Extra work

- Write a check that reads the critic's `Verifiable criteria:` line from the newest `spec-critic` comment and fails unless every criterion is verifiable. Add a case for it, with a recorded critique, to a test in `tests/`, and run `bash workshop/run-tests.sh`.
- Change when the critic runs: tell it to run the build-ready check first, and to post nothing but the check's output when the check fails. Compare the two critiques of a spec with a missing section.
- Write a second seeded ticket whose spec is clear but settles nothing durable, and see whether the critic says `ADR: not needed` and `Glossary: none`.

## Optional

- Fire the same critic on the same spec in a second Copilot surface, such as VS Code after Copilot CLI, and compare the two critiques.
- Resize the ticket. Decide the price filter is large work, replace `size:medium` with `size:large`, and write down what the lane would produce in place of the short spec.
