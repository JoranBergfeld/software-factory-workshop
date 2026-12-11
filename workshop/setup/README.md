# Workshop setup

Workshop setup is the one-time step where a participant chooses their tracker, their git remote and their optional lanes. Later labs read the answers from `workshop/config.yml` and never ask again.

Setup has two parts. The `workshop-setup` skill asks the three questions in Copilot. The setup script takes the answers, writes `workshop/config.yml` and `.github/mcp.json`, and runs preflight as its last step. The skill runs the script; a participant can also run the script by hand. The script has a Bash version, `setup.sh`, and a PowerShell 7 version, `setup.ps1`, with the same options, output and exit codes. The commands below show the Bash version first and the PowerShell version second.

## Run it

Ask Copilot to run workshop setup. It loads the `workshop-setup` skill, asks the questions and runs the script.

To run the script yourself, from the repository root:

```bash
bash workshop/setup/setup.sh
```

```powershell
pwsh workshop/setup/setup.ps1
```

With no options it takes every default: the Markdown tracker, no remote and no optional lanes. The checkpoint ships the two files that this command writes, so the labs work before setup has run.

With every answer given:

```bash
bash workshop/setup/setup.sh --tracker github --repository contoso/eshop --remote github --lanes playwright-mcp,hosted-review
```

```powershell
pwsh workshop/setup/setup.ps1 --tracker github --repository contoso/eshop --remote github --lanes playwright-mcp,hosted-review
```

The script prints what it wrote, then preflight's lines, then one line with preflight's result. `setup.sh` runs `preflight.sh`, and `setup.ps1` runs `preflight.ps1`. It exits 0 when preflight passes and 1 when preflight fails. The configuration is written before preflight runs, so a failed preflight leaves it in place: fix what the `FAIL` lines say, as [the preflight guide](../preflight/README.md#read-a-failure) describes, and run preflight again: `bash workshop/preflight/preflight.sh` or `pwsh workshop/preflight/preflight.ps1`.

An answer that cannot work stops the script with exit code 2 before it writes anything. It prints what was wrong.

## Run it again

Run setup again, through the skill or the script, to change an answer. It writes both files from the answers it is given and keeps nothing from the earlier run, so give every answer that is not a default. Committing `workshop/config.yml` and `.github/mcp.json` is your choice: no lab depends on it.

## The questions

The skill asks three questions. Each maps to an option of the script.

### Tracker

The option is `--tracker`. It names where tickets live.

| Answer | Tracker | Also needs | Page |
| --- | --- | --- | --- |
| `markdown` | The local Markdown tracker. The default. Every lab runs on it. | Nothing | [workshop/tracker/](../tracker/README.md) |
| `github` | GitHub Issues | `--repository` | [github.md](github.md) |
| `azure-devops` | Azure DevOps Boards | `--organization` and `--project` | [azure-devops.md](azure-devops.md) |
| `jira` | Jira Cloud | `--site` and `--project` | [jira.md](jira.md) |

The answers that say where the tickets are:

- `--repository` is the GitHub repository that holds the issues, written `owner/name`.
- `--organization` is the Azure DevOps organization name, the part after `https://dev.azure.com/`.
- `--project` is the Azure DevOps project name, or the Jira project key, such as `ESHOP`.
- `--site` is the Jira Cloud site, such as `contoso.atlassian.net`.

The script refuses an answer that the chosen tracker does not take, such as `--site` with `github`.

Each hosted tracker has a page that says what a participant needs before the day, which environment variable holds the token and how state labels appear in that tracker. With a hosted tracker, the tracker commands in [workshop/tracker/](../tracker/README.md#hosted-trackers) read labels, replace labels and add comments in that tracker, so the triage lab runs against it. Preflight's `tracker` check proves the token can list one ticket.

### Git remote

The option is `--remote`.

| Answer | Remote |
| --- | --- |
| `none` | Local git only. The default. |
| `github` | A repository on GitHub |
| `azure-repos` | A repository in Azure Repos |

Any other answer, such as `gitlab`, is recorded as `none`, and the script says so.

### Optional lanes

The option is `--lanes`: `none`, the default, or a comma-separated list of these.

| Lane | What it turns on | MCP server it adds |
| --- | --- | --- |
| `azure` | The Azure walkthroughs in Deploy and Operate. It needs the participant's own Azure subscription. | `azure`, the Azure MCP server, signed in through `az login` |
| `playwright-mcp` | Playwright MCP for work on the web app in the Build lab | `playwright`, headless |
| `hosted-review` | Copilot Code Review, GitHub Actions and GitHub Advanced Security in the Review lab | None |

`hosted-review` needs `--remote github`. The script refuses it with any other remote.

Setup asks nothing about models. The workshop uses the participant's Copilot model.

## The configuration file

`workshop/config.yml` with every default accepted:

```yaml
# Workshop configuration, written by workshop setup: bash workshop/setup/setup.sh
# Run setup again to change it. workshop/setup/README.md describes every field.
# No secret belongs in this file.
tracker: markdown
tracker-token-variable: none
remote: none
lanes:
  azure: false
  playwright-mcp: false
  hosted-review: false
labels:
  field: labels
  map:
    "needs-triage": "needs-triage"
    "needs-info": "needs-info"
    "ready-for-classification": "ready-for-classification"
    "size:small": "size:small"
    "size:medium": "size:medium"
    "size:large": "size:large"
    "ready-for-spec": "ready-for-spec"
    "ready-for-build": "ready-for-build"
    "ready-for-review": "ready-for-review"
    "ready-for-deploy": "ready-for-deploy"
    "escalate to human": "escalate to human"
```

| Field | Holds |
| --- | --- |
| `tracker` | The answer to the tracker question: `markdown`, `github`, `azure-devops` or `jira`. |
| `repository` | The GitHub repository, `owner/name`. Present only for the `github` tracker. |
| `organization` | The Azure DevOps organization. Present only for the `azure-devops` tracker. |
| `site` | The Jira Cloud site. Present only for the `jira` tracker. |
| `project` | The Azure DevOps project, or the Jira project key. Present only for those two trackers. |
| `tracker-token-variable` | The name of the environment variable that holds the tracker's token, or `none` for the Markdown tracker. The name only, never the token. |
| `remote` | The answer to the remote question: `none`, `github` or `azure-repos`. |
| `lanes` | One field per optional lane, each `true` or `false`. |
| `azure` | Under `lanes`. The Azure lane is on. |
| `playwright-mcp` | Under `lanes`. The Playwright MCP lane is on. |
| `hosted-review` | Under `lanes`. The hosted review lane is on. |
| `labels` | How the state labels map onto the tracker's field. |
| `field` | Under `labels`. The field of a ticket that holds its labels: `labels` for the Markdown tracker (the front matter field), GitHub Issues and Jira, and `System.Tags` for Azure DevOps, which stores labels as tags. |
| `map` | Under `labels`. One line per state label: the state label, then the value the tracker stores for it. Every tracker stores a state label as itself, except that Jira stores `escalate to human` as `escalate-to-human`, because a Jira label cannot contain a space. |

The state labels mean the same on every tracker. The workshop does not use a tracker's workflow states or board columns.

Scripts read this file through one reader, `config.sh` in this folder, which a Bash script sources, and `config.ps1`, which a PowerShell script dot-sources. The tracker, preflight's tracker check and `workshop/preflight/lane-on.sh` use it, so they read the fields the same way. `tests/config-test.sh` tests it.

The Markdown tracker reads and writes labels through `labels`. When a lab sets `ready-for-classification`, the tracker writes the value that `map` gives for it into the field that `field` names, and reading a ticket's labels turns the stored values back into state labels. A label that `map` does not name, such as `type:bug`, is stored as it is. To see the mapping work, change a value in `map`, create a ticket with `bash workshop/tracker/tracker.sh create bug "Test"` or `pwsh workshop/tracker/tracker.ps1 create bug "Test"`, and look at the ticket file. Setup writes the mapping again when it runs, so edit the file by hand only to try this.

## The MCP configuration

Setup writes the repository-level MCP configuration to `.github/mcp.json`. Copilot CLI reads it when the folder is trusted. With the Markdown tracker and no optional lanes it has no servers:

```json
{ "mcpServers": {} }
```

A hosted tracker adds one server, and the `azure` and `playwright-mcp` lanes add theirs, as the table of lanes shows.

The three local servers, `azure-devops`, `azure` and `playwright`, start from commands that the dev container image installs at fixed versions: `mcp-server-azuredevops` from `@azure-devops/mcp` 2.11.1, `azmcp` from `@azure/mcp` 3.0.3, and `playwright-mcp` from `@playwright/mcp` 0.0.87, which runs the Chromium in the image. Copilot starts them without a download. The versions are in `.devcontainer/Dockerfile`.

| Tracker | Server | Environment variable | What the variable holds |
| --- | --- | --- | --- |
| `github` | `github-issues`, GitHub's remote MCP server | `GITHUB_MCP_TOKEN` | A fine-grained personal access token with read and write access to the repository's issues |
| `azure-devops` | `azure-devops`, the local `@azure-devops/mcp` server for the organization, in its PAT mode | `ADO_MCP_PAT` | `email:pat`, base64-encoded, for a personal access token scoped to the organization |
| `jira` | `jira`, the Atlassian Rovo MCP server | `JIRA_MCP_AUTH` | `email:api-token`, base64-encoded. An Atlassian organization admin has to allow API-token sign-in. |

The tracker commands and preflight read the same variable, so one token serves the MCP server and the scripts. Set the variable in the terminal that starts Copilot, for example in your shell profile inside the dev container. Do not use `GH_TOKEN` for it: Copilot CLI takes `GH_TOKEN` as its own sign-in.

## Secrets

Setup writes no secret to any file. A token lives in an environment variable. `workshop/config.yml` records the variable's name in `tracker-token-variable`, and `.github/mcp.json` refers to it as `${VARIABLE}`, which Copilot reads from the environment when it starts the server. The skill never asks for a token. The tests set fake tokens in the environment, run setup for every tracker, and fail if a token appears in either file.

## Which tracker paths ran against a real account

The tests run every tracker path against stand-ins for `gh` and `curl`, which keep tickets the way each REST API returns them. Only part of one path has run against a real tracker.

| Tracker | Run against a real account | Not run |
| --- | --- | --- |
| Markdown | Everything. It needs no account. | |
| GitHub Issues | On 2026-12-11, against this workshop's own repository with a token from `gh auth token`: `probe`, `labels` and `path`, and preflight's `tracker` check, which passed. | `set-labels` and `comment`, which write to the repository. The triage lab against GitHub. |
| Azure DevOps | Nothing. No account was available. | Every command, preflight's `tracker` check and the triage lab. |
| Jira | Nothing. No account was available. | Every command, preflight's `tracker` check and the triage lab. |

Each tracker's page lists the requests whose behaviour was taken from the documentation and not tried.

## Not verified

- The MCP entries follow the documentation summarised in [the toolchain research](../../docs/research/participant-toolchain.md). No hosted tracker server has been started from them. Whether Copilot CLI expands a variable inside a longer header value, such as `Bearer ${GITHUB_MCP_TOKEN}`, is not tested.
- No local server has been started by Copilot from these entries. Each command prints its version inside the image: see [the tools check](../preflight/README.md#the-image).
- VS Code reads MCP servers from `.vscode/mcp.json`, not from `.github/mcp.json`. Setup does not write that file.

## Tests

```bash
bash workshop/setup/tests/setup-test.sh
WORKSHOP_SHELL=pwsh bash workshop/setup/tests/setup-test.sh
```

The first command tests `setup.sh` and the second `setup.ps1`. The tests run setup into an empty folder, set with `SETUP_ROOT`, with a stand-in for preflight, set with `SETUP_PREFLIGHT`. `SETUP_PREFLIGHT` names the Bash stand-in, and `setup.ps1` runs the `.ps1` beside it. They check the defaults and that the checkpoint ships them, the label mapping, that preflight runs last and its result is reported, that no secret reaches a file, the hosted trackers with their label mappings, the remote and the lanes, and the answers that are refused. They also check that `.github/skills/workshop-setup/SKILL.md` is a copy of `workshop/setup/SKILL.md` and that no other skill in `.github/skills/`, such as eShop's `dotnet-inspect` and `playwright-cli`, has its name. The tracker's own tests check that it reads labels through the mapping, and `workshop/tracker/tests/hosted-test.sh` runs the tracker commands and the triage lab against each hosted tracker's stand-in.

## Change the skill

The source is `workshop/setup/SKILL.md`. Copilot loads the copy in `.github/skills/workshop-setup/SKILL.md`. After a change, copy it there:

```bash
cp workshop/setup/SKILL.md .github/skills/workshop-setup/SKILL.md
```

```powershell
Copy-Item workshop/setup/SKILL.md .github/skills/workshop-setup/SKILL.md
```
