# Optional tracker setup

Skip this for the [local rehearsal](../MAINTAINERS.md#generate-the-exercise). The setup scripts write `workshop/config.yml` and `.github/mcp.json`, then run [preflight](../preflight/README.md).

| Option | Configuration |
| --- | --- |
| `--tracker` | `tracker` defaults to Markdown. Hosted choices use `repository`, `project` or `site` and a `tracker-token-variable`. |
| `--organization` | `organization` for Azure DevOps |
| `--remote` | Git `remote` |
| `--lanes` | Optional `lanes` include `azure`, `playwright-mcp` and `hosted-review`. |

The `labels` section names the tracker `field` and its label `map`.

## Which tracker paths ran against a real account

The rehearsal uses Markdown. Tests use stand-ins for [GitHub](github.md), [Azure DevOps](azure-devops.md) and [Jira](jira.md).
