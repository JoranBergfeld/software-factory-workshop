# GitHub Issues

With the `github` tracker, tickets are issues in one GitHub repository, and state labels are issue labels.

```bash
bash workshop/setup/setup.sh --tracker github --repository <owner>/<name>
```

```powershell
pwsh workshop/setup/setup.ps1 --tracker github --repository <owner>/<name>
```

## Before the day

- A GitHub repository with issues turned on. It can be the participant's fork of the workshop or an empty repository.
- At least one issue in it. Preflight's `tracker` check lists one issue, and it fails on a repository with none. A pull request counts, because GitHub's issues API lists pull requests too.
- A fine-grained personal access token for that repository with the Issues permission set to read and write. The tracker commands need write access to replace labels and add comments.

## The token

The environment variable is `GITHUB_MCP_TOKEN`. The GitHub MCP server reads it, and so do the tracker commands, which pass it to `gh` as `GH_TOKEN` for each call. Set it in the terminal that starts Copilot:

```bash
export GITHUB_MCP_TOKEN=github_pat_...
```

Do not set `GH_TOKEN` itself. Copilot CLI takes `GH_TOKEN` as its own sign-in.

The tracker commands need `gh` and `jq`. The dev container has both.

## How labels appear

The state labels are issue labels with the same names as on the Markdown tracker, `escalate to human` included. Other labels, such as `type:bug`, sit next to them. Replacing labels creates a label that the repository does not have yet.

| Command | Request |
| --- | --- |
| `labels <number>` | `GET repos/<owner>/<name>/issues/<number>` |
| `set-labels <number> ...` | `PUT repos/<owner>/<name>/issues/<number>/labels`, which replaces every label |
| `comment <number> <author>` | `POST repos/<owner>/<name>/issues/<number>/comments`. The comment is posted as the token's owner, so its first line names the author and the time. |
| `path <number>` | The issue's address |
| `probe` | `GET repos/<owner>/<name>/issues?state=all&per_page=1` |

## Not verified

`labels`, `path`, `probe` and preflight's `tracker` check ran against this workshop's repository on 2026-12-11. `set-labels` and `comment` did not. That the labels endpoint creates a missing label comes from GitHub's REST documentation and was not tried.
