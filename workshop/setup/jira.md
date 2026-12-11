# Jira

With the `jira` tracker, tickets are issues in one Jira Cloud project, and state labels are issue labels. The workshop does not use Jira's workflow statuses or board columns.

```bash
bash workshop/setup/setup.sh --tracker jira --site <site>.atlassian.net --project <KEY>
```

```powershell
pwsh workshop/setup/setup.ps1 --tracker jira --site <site>.atlassian.net --project <KEY>
```

A ticket number is the number in the issue key. Ticket 12 in project `ESHOP` is `ESHOP-12`, and the tracker commands take `12`.

## Before the day

- A Jira Cloud site and a project in it, with at least one issue. Preflight's `tracker` check lists one issue, and it fails on a project with none.
- An Atlassian API token for an account that can edit issues and add comments in the project.
- An organization admin has to allow API-token sign-in to the Atlassian Rovo MCP server. Without it, the MCP server accepts only OAuth. The tracker commands use the REST API and work without it.

Setup writes the Rovo MCP server at `https://mcp.atlassian.com/v2/mcp`.

## The token

The environment variable is `JIRA_MCP_AUTH`. It holds the base64 of `email:api-token`. The MCP server and the REST API both take it as Basic authentication, so the same variable serves the MCP server and the tracker commands.

```bash
export JIRA_MCP_AUTH=$(printf '%s' 'you@example.com:<API token>' | base64 -w 0)
```

The tracker commands need `curl` and `jq`. The dev container has both.

## How labels appear

A state label is an issue label. A Jira label cannot contain a space, so the mapping stores `escalate to human` as `escalate-to-human`. The tracker commands turn it back into `escalate to human` when they read labels, so the labs see the same state label on every tracker. Every other state label is stored as itself. A label outside the mapping that contains a space is refused.

| Command | Request |
| --- | --- |
| `labels <number>` | `GET https://<site>/rest/api/3/issue/<KEY>-<number>?fields=labels` |
| `set-labels <number> ...` | `PUT https://<site>/rest/api/3/issue/<KEY>-<number>` with every label in `fields.labels` |
| `comment <number> <author>` | `POST https://<site>/rest/api/2/issue/<KEY>-<number>/comment`. Version 2 takes plain text, and version 3 needs Atlassian Document Format. |
| `path <number>` | `https://<site>/browse/<KEY>-<number>` |
| `probe` | `GET https://<site>/rest/api/3/search/jql?jql=project=<KEY>&maxResults=1` |

## Not verified

No command has run against a real Jira site. The requests follow the Jira Cloud REST API documentation. That a label with a space is rejected is how Jira's issue editor behaves, and the REST API's answer to one was not tried.
