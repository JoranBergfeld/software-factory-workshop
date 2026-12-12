# Workshop

This folder holds the workshop. The words used here are defined in the [glossary](../GLOSSARY.md).

## What the workshop is for

You already know how to ask an agent to finish a ticket. In this workshop you practise building the machinery around that agent: what it needs to know, what it may touch, which checks guard it, how one activity hands work to the next, and what evidence would justify giving it more autonomy.

That machinery is a software factory: the agent-assisted path a team runs from intake of work to operating it in production. It has seven lanes, Intake, Specification, Build, Test, Review, Deploy and Operate, and each lane owns one outcome. You build it with GitHub Copilot around a sample application, one lane at a time. The core runs with a local checkout, local git and a tracker made of Markdown files. A hosted tracker, a git host or Azure are choices you make once, in workshop setup.

In each lane you build the lane's agents, skills, checks and policies, then play the trigger on seeded work and see what your machinery does with it. You do not do the lane's work by hand. A sample ticket that passes through only proves the loop works.

You leave able to explain each lane's maturity curve, having practised some of its maturity steps, and able to judge where a person or evidence is needed before you let an agent do more. There is no assessment and no number of labs you have to finish.

## Shop, the sample application

The sample application is the shop in [app/](../app/index.html). It is one HTML page, a stylesheet and JavaScript modules: a catalog, a basket, checkout and orders. Data stays in the browser. Open `app/index.html`, or from the repository root run `node app/serve.mjs` and open `http://localhost:5045/`. There is no build.

The labs work in `app/js/`. Catalog search compares case, the price filter ignores its minimum, and an out-of-stock product can be added to the basket. Those are the brownfield bugs. Checkout pricing, including free delivery from 50, is the business rule Deploy and Operate exercise.

## How to work through it

### The arc

You start with one greenfield ticket: add product reviews to the shop with Copilot. It is the one ticket you work by hand. When its time is up you set the work aside, finished or not, and every later lab starts from the brownfield checkpoint, the repository as it was before you began. An unfinished greenfield service never blocks what follows. The [greenfield guide](greenfield/README.md) has the steps for both.

From there you go lane by lane, in the order of the [index of labs](#index-of-labs). Most of the hands-on time goes to Intake, Specification, Build and Review. Test has no lab of its own: verifying the unit you change is part of Build and Review. Deploy and Operate have shorter labs. No lab needs one ticket to pass through every lane: each lab brings its own seeded work.

Each lane folder has a `README.md` that says what the lane owns, lists its activities and names the state labels it consumes and sets. Read it before the lane's first lab. Operate, and the Azure walkthrough of Deploy, keep their numbered steps in the lane README, and the activity guides point there.

### Using a lab guide

Every activity has a lab guide with the same sections, in this order:

1. What this activity owns: the decisions the activity makes and the ones it leaves to others.
2. State labels: the trigger label the activity starts on and the labels it sets. Playing the trigger means putting seeded work on that label and letting your machinery run. In Operate the trigger is an alert, which you play the same way.
3. What the checkpoint provides: the files you start with, such as seeded tickets, sample agents and skills, and checks.
4. Maturity steps: the activity's maturity curve, from baseline to graduation. Each step says what the person does, what the agent does, and the progression criteria for the next step. Read them before the lab: the Lab section says which step it works at.
5. Lab: numbered steps, run from the repository root in the dev container. Each step ends with what you should see. When you see something else, stop there and compare before going on, because later steps build on it.
6. Extra work: more to build when you finish early.
7. Optional: parts that need a choice from workshop setup, such as a hosted tracker, Azure or Playwright MCP. Skip them when that choice is off.

A sample agent or skill becomes active when you copy it to `.github/agents/` or `.github/skills/`, as the lab tells you.

### Bash or PowerShell

Every workshop script has a Bash version, `<name>.sh`, and a PowerShell 7 version, `<name>.ps1`, in the same folder. The two take the same arguments, print the same lines and exit with the same codes. A lab step that runs a script shows the Bash command first and the PowerShell command second:

```bash
bash workshop/tracker/tracker.sh list
```

```powershell
pwsh workshop/tracker/tracker.ps1 list
```

The dev container has both shells, so pick the one you work in. Outside the container, on Windows, use the PowerShell commands. A script that needs a tool the host does not have, such as Node or the Azure CLI, stops with a line that names the tool.

### When an activity escalates

When an agent's output fails a check, or the activity runs out of retries or needs a decision it may not make, it replaces the trigger label with `escalate to human` and writes a record on the ticket. You resume by putting the trigger label back. The [escalation contract](escalation/README.md) describes the record, who is told and the limits.

## Before the first lab

1. Open the repository in the dev container, or in Codespaces. The definition is in `.devcontainer/` and pulls a prebuilt image that has every tool the labs use. [workshop/preflight/README.md](preflight/README.md#before-the-workshop) lists what to do before the day.
2. Run workshop setup: ask Copilot to run workshop setup. The `workshop-setup` skill asks for your tracker, your git remote and your optional lanes, writes `workshop/config.yml` and runs preflight. To accept every default without Copilot, run the setup script. [workshop/setup/README.md](setup/README.md) describes each question and each field of the configuration.

   ```bash
   bash workshop/setup/setup.sh
   ```

   ```powershell
   pwsh workshop/setup/setup.ps1
   ```

3. Run preflight again whenever you want to check the container. It prints one line per check and exits 0 when the container is fit for the labs. [workshop/preflight/README.md](preflight/README.md) describes each check and how to read a failure.

   ```bash
   bash workshop/preflight/preflight.sh
   ```

   ```powershell
   pwsh workshop/preflight/preflight.ps1
   ```

To start the shop yourself, run `node app/serve.mjs` at the repository root. It prints `shop http://127.0.0.1:5045/`. The process serves a snapshot taken at start, so an edit to `app/` is not visible until the deploy command publishes it. Stop it with Ctrl-C. Opening `app/index.html` in a browser skips the snapshot and needs no Node.

## Index of labs

A row gets a link to its lab guide when the guide is added.

| Lane | Lab | Folder |
| --- | --- | --- |
| | Workshop setup | [workshop/setup/](setup/README.md) |
| | Preflight | [workshop/preflight/](preflight/README.md) |
| | Greenfield introduction | [workshop/greenfield/](greenfield/README.md) |
| Intake | Triage | [workshop/intake/triage/](intake/triage/README.md) |
| Intake | Classification | [workshop/intake/classification/](intake/classification/README.md) |
| Specification | Spec writing | [workshop/specification/spec-writing/](specification/spec-writing/README.md) |
| Build | Implementation | [workshop/build/implementation/](build/implementation/README.md) |
| Review | Review | [workshop/review/review/](review/review/README.md) |
| Deploy | Deployment | [workshop/deploy/deployment/](deploy/deployment/README.md) |
| Deploy | Rollout verification | [workshop/deploy/rollout-verification/](deploy/rollout-verification/README.md) |
| Deploy | Release control | [workshop/deploy/release-control/](deploy/release-control/README.md) |
| Operate | Investigation | [workshop/operate/investigation/](operate/investigation/README.md) |
| Operate | Mitigation and recovery verification | [workshop/operate/mitigation/](operate/mitigation/README.md) |
| Operate | Prevention handoff | [workshop/operate/prevention-handoff/](operate/prevention-handoff/README.md) |
| | Escalation | [workshop/escalation/](escalation/README.md) |

## Time envelope

The core is 150 minutes, with an optional 30 minutes after it. The table is a planning envelope. It is not an agenda.

| Area | Core minutes |
| --- | ---: |
| Setup and orientation | 10 |
| Greenfield introduction | 15 |
| Intake | 25 |
| Specification | 25 |
| Build and Review, including verification of the unit | 35 |
| Deploy and Operate | 25 |
| Wrap-up and next steps | 15 |

Maintainers of these materials: the shop, the repository layout and the tests are in [MAINTAINERS.md](MAINTAINERS.md).
