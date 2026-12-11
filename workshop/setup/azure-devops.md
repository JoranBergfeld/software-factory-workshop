# Azure DevOps

With the `azure-devops` tracker, tickets are work items in one Azure DevOps project, and state labels are tags. Azure DevOps has no labels field. The workshop does not use the work item's State field or the board's columns.

```bash
bash workshop/setup/setup.sh --tracker azure-devops --organization <organization> --project <project>
```

```powershell
pwsh workshop/setup/setup.ps1 --tracker azure-devops --organization <organization> --project <project>
```

## Before the day

- An Azure DevOps organization and a project in it, with at least one work item. Preflight's `tracker` check lists one work item, and it fails on a project with none.
- A personal access token scoped to that organization, with the Work Items scope set to read and write. Global personal access tokens stop working on 2027-01-27, so create one for the organization.

The remote Azure DevOps MCP server signs in with OAuth and needs an organization backed by Microsoft Entra ID. Setup writes the local server instead, which works with a personal access token.

## The token

The environment variable is `ADO_MCP_PAT`. It holds the base64 of `email:pat`, where `email` is the address of the token's owner. The local MCP server's PAT mode expects that form, and the REST API takes it as Basic authentication, so the same variable serves the MCP server and the tracker commands.

```bash
export ADO_MCP_PAT=$(printf '%s' 'you@example.com:<personal access token>' | base64 -w 0)
```

The tracker commands need `curl` and `jq`. The dev container has both.

## How labels appear

A state label is a tag on the work item, with the same name as on the Markdown tracker. Azure DevOps keeps every tag of a work item in one field, `System.Tags`, as one string joined with `; `, so the mapping's `field` is `System.Tags`. The tracker commands split that string when they read labels and join it when they replace them. A tag cannot contain a semicolon, and the commands refuse one.

A work item with the tags `ready-for-classification` and `type:bug` shows them as two tags on the work item form and in queries. Azure DevOps may return them in another order than they were set. The order carries no meaning.

| Command | Request |
| --- | --- |
| `labels <id>` | `GET https://dev.azure.com/<organization>/_apis/wit/workitems/<id>` and read `System.Tags` |
| `set-labels <id> ...` | `PATCH` the same work item with one `add` operation on `/fields/System.Tags`, which replaces the whole string |
| `comment <id> <author>` | `POST https://dev.azure.com/<organization>/<project>/_apis/wit/workItems/<id>/comments?format=markdown` |
| `path <id>` | `https://dev.azure.com/<organization>/<project>/_workitems/edit/<id>` |
| `probe` | A WIQL query for one work item in the project |

## Not verified

No command has run against a real organization. The requests follow the Azure DevOps REST API 7.1 documentation. These points come from that documentation and were not tried: that an `add` on `System.Tags` replaces every tag, that the comments endpoint takes `format=markdown`, and that Basic authentication with the base64 of `email:pat` works for the REST API as it does for the MCP server.
