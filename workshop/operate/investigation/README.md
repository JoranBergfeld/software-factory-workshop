# Investigation

In this activity you play an alert on a checkout incident and let the incident-response agent find its cause. The agent reads the captured telemetry and writes a diagnosis. A deterministic check, the diagnosis check, compares every citation in the diagnosis with the telemetry before any rollback is proposed. You also see an incident the evidence cannot explain escalate to a person.

To work through it, read the next three sections for what investigation owns and what you are given, then do steps 5 to 7 and step 12 of the [Operate lab](../README.md#lab) in order. Every step that runs a script shows the bash command and then the PowerShell 7 command. This page is the lab guide for the Investigation activity of the [Operate lane](../README.md).

## What this activity owns

Investigation turns an alert into a diagnosis that cites evidence. It links the failing requests and their exceptions to the endpoint, the service and the revision that served them, checks that this revision is the active one, and names the known-good revision to restore. When the evidence does not support one cause, it says so and escalates.

Investigation does not change the running service. The proposal waits for a person.

## State labels

Investigation starts on `ready-for-investigation`, which the alert sets when it opens the incident.

| Outcome | Label the incident ends with | Recorded on the incident |
| --- | --- | --- |
| The diagnosis holds | `rollback-proposed` | the diagnosis, its citations and the proposed revision; the fields `service`, `endpoint`, `active-revision`, `known-good-revision` and `diagnosis` |
| The agent finds the evidence inconclusive | `escalate to human` | the escalation record, with the agent's question as the decision needed |
| The diagnosis fails the check | `escalate to human` | the escalation record, listing each citation that does not hold |

To investigate again, a person replaces `escalate to human` with `ready-for-investigation`.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [checks/read-telemetry.sh](checks/read-telemetry.sh) | The telemetry reader. It prints the alert, the requests, the exceptions or the revision history of a telemetry folder, one line per record, and changes nothing. |
| [checks/read-live-telemetry.sh](checks/read-live-telemetry.sh) | The live telemetry reader, for the Azure walkthrough. It takes the same arguments, reads the alert, requests, exceptions and revisions from Azure, writes them into the telemetry folder and prints them as `read-telemetry.sh` does. |
| [checks/diagnosis-check.sh](checks/diagnosis-check.sh) | The diagnosis check |
| [seed/checkout-5xx/](seed/checkout-5xx/) | Captured telemetry of the checkout incident: four 500s on `POST /api/orders/draft`, each with a `NotImplementedException`, all on `checkout-3` after its rollout closed |
| [seed/inconclusive/](seed/inconclusive/) | Captured telemetry of the escalation case: slow 503s on both `checkout-2` and `checkout-3`, with no exception |
| [tests/](tests/) | Recorded diagnoses and the test that runs the check on them, and the test of the live telemetry reader with hand-written Azure responses in `tests/azure-stand-in/` |

Each script in `checks/` has a PowerShell 7 version beside it, `<name>.ps1`, which takes the same arguments and prints the same lines. Run it with `pwsh` in place of `bash`.

### The diagnosis and the check

The agent writes one JSON object to `workshop/operate/runs/<number>-diagnosis.json`. The fields are in the [sample agent](../samples/incident-response.agent.md). The check is run as `bash workshop/operate/investigation/checks/diagnosis-check.sh <number> <diagnosis file>`, or in PowerShell as `pwsh workshop/operate/investigation/checks/diagnosis-check.ps1 <number> <diagnosis file>`. It exits 0 when it proposed a rollback, 1 when it escalated and 2 when the command was wrong.

A conclusive diagnosis passes when all of these hold:

- Every cited request is in the telemetry, failed with 500 or more, and was served on the named endpoint and service by the named active revision.
- At least one exception is cited, and every cited exception belongs to a cited request through its operation id.
- The named active revision is the one the revision history marks active.
- The known-good revision is in the history, is not active, and served the endpoint with at least one success and no failure.

## Maturity steps

Operate describes its curves in its own words.

### Baseline: a human traces the alert

A person reads the telemetry with the telemetry reader, links the requests to the exceptions and the revision, and decides what to restore. They can write the diagnosis file by hand and run the check on it. No agent runs.

Progression criteria: the team has written down how it traces a checkout alert (which records to read, how to link them, what counts as known-good) well enough to give it to an agent.

### Supervised: the agent proposes a diagnosis

The agent gathers the request, exception and revision evidence and writes the diagnosis. The check tests its citations, and a person reads the proposal before approving any rollback. This is the step the lab builds.

Progression criteria: over rehearsed incidents, the agent identifies the endpoint and the active revision correctly, every diagnosis it calls conclusive passes the check, and it calls the ambiguous cases inconclusive.

### Unattended investigation

The alert starts the agent and the check with no person involved. People see the proposals and the escalations. A human grants this for one incident class, such as 5xx on one endpoint, and withdraws it when a diagnosis that passed the check turns out wrong.

Progression criteria: this is the last step for investigation. The grant is reviewed against the same evidence.

## Lab

The lab for this activity is steps 5 to 7 and step 12 of the [Operate lab](../README.md#lab): play the alert, let the agent investigate the checkout incident, and watch the inconclusive case escalate.

## Extra work

- Write a diagnosis for the checkout incident by hand that names `checkout-1` as the known-good revision, and run the check on it. Read why it fails.
- Add a case to `tests/investigation-test.sh`: a diagnosis that cites an exception from an operation the diagnosis does not cite.
- Ask the agent to investigate the inconclusive incident and claim a cause anyway. Compare what the check rejects with what the agent wrote.

## Optional

- With the Azure lane on, the [Azure walkthrough](../README.md#azure-walkthrough) shows the same alert raised by Azure Monitor and the same records read from Application Insights by `read-live-telemetry.sh`. Each request and exception names its revision through the `service.version` the revision sets. The diagnosis check runs unchanged on the telemetry the reader wrote. The agent can read the same data through Azure MCP instead; the check still needs the files in the telemetry folder.
