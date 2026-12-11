# Workshop setup

Workshop setup is the one-time step where a participant chooses their tracker, their git remote and their optional lanes. Later labs read the answers from `workshop/config.yml` and never ask again.

Setup has two parts. The `workshop-setup` skill asks the three questions in Copilot. The script `setup.sh` takes the answers, writes `workshop/config.yml` and `.github/mcp.json`, and runs preflight as its last step. The skill runs the script; a participant can also run the script by hand.

## Run it

Ask Copilot to run workshop setup. It loads the `workshop-setup` skill, asks the questions and runs the script.

To run the script yourself, from the repository root:

```bash
bash workshop/setup/setup.sh
```

With no options it takes every default: the Markdown tracker, no remote and no optional lanes. The checkpoint ships the two files that this command writes, so the labs work before setup has run.

With every answer given:

```bash
bash workshop/setup/setup.sh --tracker github --remote github --lanes playwright-mcp,hosted-review
```

The script prints what it wrote, then preflight's lines, then one line with preflight's result. It exits 0 when preflight passes and 1 when preflight fails. The configuration is written before preflight runs, so a failed preflight leaves it in place: fix what the `FAIL` lines say, as [the preflight guide](../preflight/README.md#read-a-failure) describes, and run `bash workshop/preflight/preflight.sh` again.

An answer that cannot work stops the script with exit code 2 before it writes anything. It prints what was wrong.

## Run it again

Run setup again, through the skill or the script, to change an answer. It writes both files from the answers it is given and keeps nothing from the earlier run, so give every answer that is not a default. Committing `workshop/config.yml` and `.github/mcp.json` is your choice: no lab depends on it.

## The questions

The skill asks three questions. Each maps to an option of the script.

### Tracker

The option is `--tracker`. It names where tickets live.

| Answer | Tracker |
| --- | --- |
| `markdown` | The local Markdown tracker in [workshop/tracker/](../tracker/README.md). The default. Every lab runs on it. |
| `github` | GitHub Issues |
| `azure-devops` | Azure DevOps Boards. It also needs `--organization`. |
| `jira` | Jira Cloud |

`--organization` is the Azure DevOps organization name, the part after `https://dev.azure.com/`. The script refuses it for any other tracker.

This version makes the Markdown tracker complete. For a hosted tracker, setup records the choice and writes the tracker's MCP server, and says that the label mapping for that tracker is not available yet. Until it is, the labs run on the Markdown tracker.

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
| `organization` | The Azure DevOps organization. Present only for the `azure-devops` tracker. |
| `tracker-token-variable` | The name of the environment variable that holds the tracker's token, or `none` for the Markdown tracker. The name only, never the token. |
| `remote` | The answer to the remote question: `none`, `github` or `azure-repos`. |
| `lanes` | One field per optional lane, each `true` or `false`. |
| `azure` | Under `lanes`. The Azure lane is on. |
| `playwright-mcp` | Under `lanes`. The Playwright MCP lane is on. |
| `hosted-review` | Under `lanes`. The hosted review lane is on. |
| `labels` | How the state labels map onto the tracker's field. |
| `field` | Under `labels`. The field of a ticket that holds its labels. For the Markdown tracker it is `labels`, the front matter field. It is `none` for a tracker whose mapping is not available yet. |
| `map` | Under `labels`. One line per state label: the state label, then the value the tracker stores for it. For the Markdown tracker every state label is stored as itself. |

The Markdown tracker reads and writes labels through `labels`. When a lab sets `ready-for-classification`, the tracker writes the value that `map` gives for it into the field that `field` names, and reading a ticket's labels turns the stored values back into state labels. A label that `map` does not name, such as `type:bug`, is stored as it is. To see the mapping work, change a value in `map`, create a ticket with `bash workshop/tracker/tracker.sh create bug "Test"`, and look at the ticket file. Setup writes the mapping again when it runs, so edit the file by hand only to try this.

## The MCP configuration

Setup writes the repository-level MCP configuration to `.github/mcp.json`. Copilot CLI reads it when the folder is trusted. With the Markdown tracker and no optional lanes it has no servers:

```json
{ "mcpServers": {} }
```

A hosted tracker adds one server, and the `azure` and `playwright-mcp` lanes add theirs, as the table of lanes shows.

| Tracker | Server | Environment variable | What the variable holds |
| --- | --- | --- | --- |
| `github` | `github-issues`, GitHub's remote MCP server | `GITHUB_MCP_TOKEN` | A fine-grained personal access token with read and write access to the repository's issues |
| `azure-devops` | `azure-devops`, the local `@azure-devops/mcp` server for the organization | `ADO_MCP_AUTH_TOKEN` | A bearer token for Azure DevOps |
| `jira` | `jira`, the Atlassian Rovo MCP server | `JIRA_MCP_AUTH` | `email:api-token`, base64-encoded. An Atlassian organization admin has to allow API-token sign-in. |

Set the variable in the terminal that starts Copilot, for example in your shell profile inside the dev container. Do not use `GH_TOKEN` for it: Copilot CLI takes `GH_TOKEN` as its own sign-in.

## Secrets

Setup writes no secret to any file. A token lives in an environment variable. `workshop/config.yml` records the variable's name in `tracker-token-variable`, and `.github/mcp.json` refers to it as `${VARIABLE}`, which Copilot reads from the environment when it starts the server. The skill never asks for a token. The tests set fake tokens in the environment, run setup for every tracker, and fail if a token appears in either file.

## Not verified

- The MCP entries follow the documentation summarised in [the toolchain research](../../docs/research/participant-toolchain.md). No hosted tracker server has been started from them. Whether Copilot CLI expands a variable inside a longer header value, such as `Bearer ${GITHUB_MCP_TOKEN}`, is not tested.
- The `azure-devops`, `azure` and `playwright` servers start with `npx`, and the dev container does not install Node.js yet.
- VS Code reads MCP servers from `.vscode/mcp.json`, not from `.github/mcp.json`. Setup does not write that file.

## Tests

```bash
bash workshop/setup/tests/setup-test.sh
```

The tests run `setup.sh` into an empty folder, set with `SETUP_ROOT`, with a stand-in for preflight, set with `SETUP_PREFLIGHT`. They check the defaults and that the checkpoint ships them, the label mapping, that preflight runs last and its result is reported, that no secret reaches a file, the hosted trackers, the remote and the lanes, and the answers that are refused. They also check that `.github/skills/workshop-setup/SKILL.md` is a copy of `workshop/setup/SKILL.md` and that no other skill in `.github/skills/`, such as eShop's `dotnet-inspect` and `playwright-cli`, has its name. The tracker's own tests check that it reads labels through the mapping.

## Change the skill

The source is `workshop/setup/SKILL.md`. Copilot loads the copy in `.github/skills/workshop-setup/SKILL.md`. After a change, copy it there:

```bash
cp workshop/setup/SKILL.md .github/skills/workshop-setup/SKILL.md
```
