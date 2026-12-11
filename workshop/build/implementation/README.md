# Implementation

You take a starter implementation agent and adapt it to the Catalog API. You decide what it reads, what it may do, which checks it runs and how it hands work over. The lab is about building the agent. Running a ticket through it is optional, and is in [Optional](#optional).

To work through it, read the next three sections for what implementation owns and what you are given, then follow the [Lab](#lab) step by step. Every step that runs a script shows the bash command and then the PowerShell 7 command. Use whichever shell you work in.

## What this activity owns

Implementation turns a ticket on `ready-for-build` into a candidate: the branch `candidate/<n>` with the change and the tests for the unit it changes. Review judges the candidate. The [candidate](../../review/README.md#the-candidate) is defined in the Review lane.

The agent writes unit tests and integration tests for the unit it changes, and contract tests where the change touches an API or an event another service uses. The Catalog API has no unit test project in eShop. Its functional tests in `tests/Catalog.FunctionalTests` start the API with a PostgreSQL container, so they are its integration tests.

The agent stops instead of guessing. It stops when it needs an authority its limits do not give it, when it meets a decision it cannot make, such as an acceptance criterion that two readings fit, and when a check still fails after its last retry. It then sets `escalate to human` and records what happened, what it tried and the decision needed.

## State labels

Implementation starts on `ready-for-build`.

| Outcome | Labels the ticket ends with | Comment added |
| --- | --- | --- |
| A candidate with its tests | `ready-for-review`, which replaces `ready-for-build` | a `handoff` block with the candidate, its revision and its base, from `implementation` |
| The agent stops | `escalate to human`, which replaces `ready-for-build` | the escalation record, from `implementation` |
| The handoff command refuses | no change | none |

The other labels on the ticket, such as `size:small` and `type:bug`, stay. A person resumes an escalated ticket by replacing `escalate to human` with `ready-for-build`. The [escalation contract](../../escalation/README.md) is the same in every lane.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [samples/implementation.agent.md](samples/implementation.agent.md) | The starter agent, a Copilot custom agent named `implementation` |
| [samples/implementation-config/SKILL.md](samples/implementation-config/SKILL.md) | The starter configuration, a skill named `implementation-config` with four empty sections |
| [samples/implement.sh](samples/implement.sh), [samples/implement.ps1](samples/implement.ps1) | The invocation, in bash and in PowerShell: one headless Copilot CLI run of the agent on one ticket, with the tool limits as flags |
| [checks/handoff.sh](checks/handoff.sh), [checks/handoff.ps1](checks/handoff.ps1) | The handoff command. It sets `ready-for-review` only when the ticket has a candidate. |
| [checks/escalate.sh](checks/escalate.sh), [checks/escalate.ps1](checks/escalate.ps1) | The escalation command. It puts the agent's three-part record on the ticket and sets `escalate to human`. |
| [seed/catalog-name-search-ignores-case.md](seed/catalog-name-search-ignores-case.md) | A small Catalog ticket for `ready-for-build`: the name filter is case-sensitive |
| [tests/implementation-test.sh](tests/implementation-test.sh) | The test of the two commands, the invocation and the samples, run once against the bash versions and once against the PowerShell versions. It calls no model and runs no dotnet. |
| [tests/recorded/retries-used-up.md](tests/recorded/retries-used-up.md) | A recorded escalation record: the agent used its 3 retries and the functional test still failed |

### The agent and its configuration

The agent file holds what every implementation run does: check that the ticket is eligible, create `candidate/<n>` from `main`, change the code, write the tests, run the checks, then hand over or escalate. The configuration holds what is particular to one service and one team: the service context, the limits, the checks and the handoff. The agent reads the configuration first and escalates when a section it needs says `Not written yet.`. A person owns the configuration, and the agent never edits it.

The agent reads its retry limit with `bash workshop/escalation/limit.sh build`. The limit lives in [limits.yml](../../escalation/limits.yml), which a person owns. It is 3 in the checkpoint: a first run of the checks and 3 retries.

### The handoff command

`bash workshop/build/implementation/checks/handoff.sh <n>`, or `pwsh workshop/build/implementation/checks/handoff.ps1 <n>`, runs on a ticket that carries `ready-for-build` and not `escalate to human`.

| Exit code | Meaning |
| --- | --- |
| 0 | Handed over: `ready-for-build` became `ready-for-review`, and a `handoff` comment names the candidate's branch, revision and base |
| 1 | Refused, and nothing changed: there is no branch `candidate/<n>`, the branch has no commit of its own, it changes no file under `tests/`, or it changes `workshop/review/coverage.yml`, the diff-coverage threshold that a person owns |
| 2 | Nothing changed: a wrong command, or a ticket that is not eligible for implementation |

`--agent <name>` names the author of the comment. The default is `implementation`. `REVIEW_REPO` and `REVIEW_TARGET` name another repository and target branch, as they do for `candidate.sh`.

### The escalation command

`bash workshop/build/implementation/checks/escalate.sh <n> <record file>`, or `pwsh workshop/build/implementation/checks/escalate.ps1 <n> <record file>`, runs on the same eligible tickets. The record file has three lines, in this order, each with text after the colon:

```
What happened: ...
What was tried: ...
Decision needed: ...
```

It replaces `ready-for-build` with `escalate to human`, adds the record as a comment with a last line that says how to resume, and exits 0. It exits 2 and changes nothing when a part is missing or empty, or when the ticket is not eligible. The agent writes its record to `workshop/tracker/runs/<n>-implementation-escalation.md`.

### The invocation

`bash workshop/build/implementation/samples/implement.sh <n>`, or `pwsh workshop/build/implementation/samples/implement.ps1 <n>`, checks that the ticket is eligible and then runs:

```bash
copilot -p "Implement ticket <n> from the Markdown tracker. ..." --agent=implementation --no-ask-user \
  --allow-tool=read --allow-tool=write --allow-tool='shell(git:*)' --allow-tool='shell(dotnet:*)' --allow-tool='shell(bash:*)' --allow-tool='shell(pwsh:*)' \
  --deny-tool='shell(git push:*)' --deny-tool='shell(git commit --amend:*)' --deny-tool='shell(git commit --no-verify:*)' ...
```

The two files hold the same lists. A deny beats an allow. When `copilot` is not installed, both print a line that names it and exit 127. The flags are the part of the limits that Copilot CLI enforces, and the agent cannot change them. A deny pattern matches the start of a command, so `git commit -a --no-verify` and a command wrapped in `bash -c` get past it. The agent's instructions forbid those too, and the dev container is the boundary for the rest. The allow list is wide on purpose, so that an agent can run the lab end to end. Narrow it in your copy.

## Maturity steps

Build describes its curve in three steps. A workshop run shows what the evidence for each step looks like. It does not produce that evidence.

### 1. Developer-triggered, with developer-supplied context

This is the baseline. A developer picks the ticket, opens a Copilot chat and types the context into the prompt each time: which service, which files, where the tests live, what not to touch, what to run before committing. The agent implements inside that chat, and the developer commits and hands over.

What the developer types again and again is what the starter agent has to capture. Steps 3 to 6 of the lab write it down.

Progression criteria: a developer can inspect the configuration and confirm that it covers the service's expected work and its handoff, without adding context in the prompt.

### 2. Developer-triggered, with a reusable implementation agent

A developer runs the invocation on a ticket. The agent reads its configuration, works inside its limits, runs its checks and either hands over a candidate or escalates. The developer reads the candidate or the escalation record before anything else happens. The lab builds this step.

Progression criteria: supervised runs show that the agent respects its limits, escalates when it should and rarely needs a human override. An override is a person redoing or undoing what the agent did: a candidate rewritten before review, or an escalation that the person answers with "you could have decided that".

### 3. Automatically triggered for an eligible category

A human authorizes a category of work, such as `size:small` and `type:bug` in the Catalog API, and its boundaries: the limits and checks of the configuration. The state label fires the agent: a ticket in the category that gets `ready-for-build` starts the invocation, with no developer in the loop until Review. Tickets outside the category wait for a developer as in step 2.

The checkpoint has nothing that watches labels. On a hosted tracker the trigger is a workflow on the label event. This lab does not build it.

Progression criteria: this is the last step. A run that goes beyond its limits, or a missed escalation, takes the category back to step 2.

## Lab

Run every command from the repository root, on `main`, in the dev container or in PowerShell 7 on your own machine. Each step that runs a command shows it for bash and then for PowerShell. The two do the same thing to the tracker, so use the shell you work in. This lab works at maturity step 2: you build the reusable agent. Steps 3 to 6 are the four additions to the starter.

1. Import the seeded ticket and give it the labels Intake would leave on small work.

   ```bash
   n=$(bash workshop/tracker/tracker.sh import workshop/build/implementation/seed/catalog-name-search-ignores-case.md)
   bash workshop/tracker/tracker.sh set-labels "$n" ready-for-build size:small type:bug
   bash workshop/tracker/tracker.sh list
   ```

   ```powershell
   $n = pwsh workshop/tracker/tracker.ps1 import workshop/build/implementation/seed/catalog-name-search-ignores-case.md
   pwsh workshop/tracker/tracker.ps1 set-labels $n ready-for-build size:small type:bug
   pwsh workshop/tracker/tracker.ps1 list
   ```

   You should see a line with the ticket's number, `ready-for-build, size:small, type:bug` and `Catalog name search ignores case`. The rest of the lab calls that number `$n`. Set it again if you open a new shell.

2. Activate the starter agent and its configuration by copying them to where Copilot discovers agents and skills.

   ```bash
   mkdir -p .github/agents .github/skills/implementation-config
   cp workshop/build/implementation/samples/implementation.agent.md .github/agents/implementation.agent.md
   cp workshop/build/implementation/samples/implementation-config/SKILL.md .github/skills/implementation-config/SKILL.md
   ```

   ```powershell
   New-Item -ItemType Directory -Force .github/agents, .github/skills/implementation-config | Out-Null
   Copy-Item workshop/build/implementation/samples/implementation.agent.md .github/agents/implementation.agent.md
   Copy-Item workshop/build/implementation/samples/implementation-config/SKILL.md .github/skills/implementation-config/SKILL.md
   ```

   You should see an agent named `implementation` in the agent picker of your Copilot surface: `/agent` in Copilot CLI, or the agents list of the chat view in VS Code. Select it and ask `What does your configuration tell you about the service you work on?`. It should answer that the service context is not written yet, and that it would escalate. That gap is what the baseline step fills by hand in every prompt.

3. Addition 1, service context. Open `.github/skills/implementation-config/SKILL.md` and replace `Not written yet.` under `## Service context` with what the agent needs to know about the Catalog API. Read `src/Catalog.API` to write it. Cover at least these:

   - The service is the Catalog API in `src/Catalog.API`. Its routes are in `Apis/CatalogApi.cs`, under two API versions, 1.0 and 2.0.
   - It reads and writes PostgreSQL through Entity Framework Core. A query has to translate to SQL.
   - Its tests are the functional tests in `tests/Catalog.FunctionalTests`. They start PostgreSQL in a container, so Docker must be running.
   - The web app in `src/WebApp` and the Ordering API call it. A change to a route's request or response is a contract change.

   You should see the agent, asked the same question as in step 2, answer from your section: the folder, the routes file, the test project and the services that call it.

4. Addition 2, limits. Replace `Not written yet.` under `## Limits` with three lists.

   - What it can touch. For example: `src/Catalog.API/` and `tests/Catalog.FunctionalTests/` only; the branch `candidate/<n>` only, never `main`; no new or upgraded package.
   - What it can invoke. For example: no network beyond restoring packages that are already referenced, no secret and no environment variable that holds one, and shell commands limited to `git`, `dotnet` and the workshop's scripts, through `bash` or `pwsh`.
   - What it must never do silently. For example: force-push, skip a hook with `--no-verify`, amend or rebase a commit it did not make, or change a label other than through the two commands.

   Then open `workshop/build/implementation/samples/implement.sh` and compare its `allow` and `deny` lists with what you wrote. Add a deny for anything you forbade that a command pattern can catch. Make the same change to `implement.ps1`, which has the same lists.

   You should see the agent, asked `May you change src/Ordering.API to fix a Catalog ticket?`, answer that the path is outside its limits and that it would stop and escalate.

5. Addition 3, checks. Replace `Not written yet.` under `## Checks` with the commands the agent runs before it hands over, in order. For example:

   ```
   dotnet build src/Catalog.API/Catalog.API.csproj
   dotnet test --project tests/Catalog.FunctionalTests/Catalog.FunctionalTests.csproj
   ```

   Write what passing means for each: exit code 0. Do not write a retry count. Check the one the agent reads:

   ```bash
   bash workshop/escalation/limit.sh build
   ```

   ```powershell
   pwsh workshop/escalation/limit.ps1 build
   ```

   You should see `3`. The agent may run the checks once and retry 3 times. A person changes that number in `workshop/escalation/limits.yml`, and the agent never edits it.

6. Addition 4, handoff. Replace `Not written yet.` under `## Handoff` with what the agent hands over: the branch `candidate/<n>` from `main` with the change and its tests, committed with messages that start `Ticket <n>:`, then `bash workshop/build/implementation/checks/handoff.sh <n>` from `main`, then a message to the person with the branch, the revision, the checks that ran and the tests added. On a hosted git provider the candidate is a pull request from `candidate/<n>` into `main`. Then run the handoff command yourself on the ticket, which has no candidate yet:

   ```bash
   bash workshop/build/implementation/checks/handoff.sh "$n"; echo "exit code $?"
   bash workshop/tracker/tracker.sh labels "$n"
   ```

   ```powershell
   pwsh workshop/build/implementation/checks/handoff.ps1 $n; "exit code $LASTEXITCODE"
   pwsh workshop/tracker/tracker.ps1 labels $n
   ```

   You should see `handoff refused, ready-for-review not set: there is no candidate` and `exit code 1`. The labels are still `ready-for-build`, `size:small` and `type:bug`. Only a candidate moves the ticket.

7. See an escalation. Hand the escalation command the recorded record of a run that used up its retries on this ticket, as the agent would:

   ```bash
   bash workshop/build/implementation/checks/escalate.sh "$n" workshop/build/implementation/tests/recorded/retries-used-up.md
   bash workshop/tracker/tracker.sh show "$n"
   ```

   ```powershell
   pwsh workshop/build/implementation/checks/escalate.ps1 $n workshop/build/implementation/tests/recorded/retries-used-up.md
   pwsh workshop/tracker/tracker.ps1 show $n
   ```

   You should see `ready-for-build -> escalate to human`. The ticket ends with a comment from `implementation` with three lines, `What happened:`, `What was tried:` and `Decision needed:`, then a last line that says to resume by replacing `escalate to human` with `ready-for-build`. The labels are `escalate to human`, `size:small` and `type:bug`. The recorded run counted its retries against the limit from step 5.

8. Resume the ticket as the person who made the decision, by replacing the escalation label with the trigger label.

   ```bash
   bash workshop/tracker/tracker.sh set-labels "$n" ready-for-build size:small type:bug
   bash workshop/escalation/eligible.sh "$n" implementation
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 set-labels $n ready-for-build size:small type:bug
   pwsh workshop/escalation/eligible.ps1 $n implementation
   ```

   You should see `ticket <number> is eligible for implementation: it carries ready-for-build.` Your agent can now run on it. Compare your configuration with the four steps above, and check that a developer could read it and confirm it covers the Catalog API's work and handoff. That is the progression criterion of step 1.

## Extra work

- Write a scope check for `checks/`: it reads the paths in your Limits section and fails when the candidate changes a file outside them (`git diff --name-only <base> <revision>`). Write it as a `.sh` and a `.ps1` with the same arguments and output. Add a case for it to `tests/implementation-test.sh`, call it through `ws_run`, and run `bash workshop/run-tests.sh`, which runs the test against both versions. Then add it to your Checks section.
- Write a second recorded record for a decision the agent cannot make: the seeded ticket's criteria name both API versions, so write a ticket whose criteria name only one, and record what the agent asks.
- Add a service context for the Ordering API next to the Catalog one, and decide whether one configuration should hold two services or each service should have its own.

## Optional

### Run the ticket through your agent

This needs Copilot CLI signed in and Docker running. On a resumed ticket from step 8:

```bash
bash workshop/build/implementation/samples/implement.sh "$n"
```

```powershell
pwsh workshop/build/implementation/samples/implement.ps1 $n
```

You should see the agent create `candidate/<n>`, change `src/Catalog.API/Apis/CatalogApi.cs`, add a functional test, run your checks and end with `ready-for-build -> ready-for-review (candidate/<n> at <commit>)`. `bash workshop/review/candidate.sh show "$n"`, or `pwsh workshop/review/candidate.ps1 show $n`, prints the candidate. When the agent escalates instead, read its record: it may have met a limit you wrote. The [Review lab](../../review/review/README.md#lab) starts from a ticket on `ready-for-review`, from step 6.

The invocation was composed from Copilot CLI's documented flags and has not been run against a model in this repository.

### Playwright MCP (optional)

Playwright MCP gives the agent a browser, so that it can look at the local Catalog page of the web app after a change. Scripted browser tests are not part of the lab.

The prerequisite is the `playwright-mcp` optional lane, chosen in workshop setup: run `bash workshop/setup/setup.sh --lanes playwright-mcp`, or `pwsh workshop/setup/setup.ps1 --lanes playwright-mcp`, with your other answers too, such as `--tracker`, because setup writes every field again, or ask Copilot to run workshop setup again and turn the lane on. Setup adds the `playwright` server to `.github/mcp.json`. The server is the `playwright-mcp` command in the dev container image, and it runs the image's Chromium headless. eShop must be running: `aspire start`, with the web app at `http://localhost:5045`.

1. Add the server's tools to the agent. In `.github/agents/implementation.agent.md`, add `"playwright/*"` to `tools`.
2. Allow the tool in the invocation: add `playwright` to the `allow` list of `implement.sh` and of `implement.ps1`.
3. Add a line to your Service context: after a change to what the catalog shows, open `http://localhost:5045`, search or browse to the changed items and describe what the page shows.

You should see the agent, asked `Open the catalog page and tell me the names of the first three items`, open the page in a headless browser and list three item names, such as `Wanderer Black Hiking Boots`.
