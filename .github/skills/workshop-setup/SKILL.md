---
name: workshop-setup
description: "Workshop setup for the software factory workshop. Asks the participant three questions (tracker, git remote, optional lanes), records the answers in workshop/config.yml, writes the repository-level MCP configuration and runs preflight. Use when the participant asks to set up the workshop, to run workshop setup, or to change their tracker, remote or optional lanes."
---

# Workshop setup

You run workshop setup once for the participant. Ask three questions, then run one script with the answers. The script writes the files and runs preflight. Do not write `workshop/config.yml` or `.github/mcp.json` yourself.

Do not ask which model to use. The workshop uses the participant's Copilot model.

## Ask the three questions

Ask them one at a time. Show the default and accept it when the participant just confirms.

1. Which tracker holds your tickets?
   - `markdown`, the local Markdown tracker in `workshop/tracker/`. This is the default, and every lab runs on it.
   - `github` for GitHub Issues. Also ask for the repository, written `owner/name`.
   - `azure-devops` for Azure DevOps Boards. Also ask for the organization name, the part after `https://dev.azure.com/`, and the project name.
   - `jira` for Jira Cloud. Also ask for the site, such as `contoso.atlassian.net`, and the project key, such as `ESHOP`.
2. Where is your git remote?
   - `none`, local git only. This is the default.
   - `github` for a repository on GitHub.
   - `azure-repos` for a repository in Azure Repos.
   - Any other host is recorded as `none`. Say so when the participant names one.
   You can suggest an answer from `git remote get-url origin`, but ask.
3. Which optional lanes do you want on? Any of these, or `none`, the default:
   - `azure` turns on Azure for the Deploy and Operate walkthroughs. The participant needs their own Azure subscription.
   - `playwright-mcp` turns on Playwright MCP for work on the web app in the Build lab.
   - `hosted-review` turns on Copilot Code Review, GitHub Actions and GitHub Advanced Security in the Review lab. It needs the `github` remote.

Never ask for a token, a password or any other secret, and never write one to a file. When the participant offers one, tell them to put it in the environment variable that setup names instead.

## Run setup

Run this from the repository root with the answers. Leave out an option to take its default.

```bash
bash workshop/setup/setup.sh --tracker <tracker> --remote <remote> --lanes <lane>,<lane>
```

When the terminal is PowerShell, run the PowerShell version with the same options. It writes the same files and prints the same lines:

```powershell
pwsh workshop/setup/setup.ps1 --tracker <tracker> --remote <remote> --lanes <lane>,<lane>
```

Add the answers that say where the tickets are: `--repository <owner/name>` for `github`, `--organization <name> --project <name>` for `azure-devops`, and `--site <site> --project <KEY>` for `jira`. With every default accepted, run `bash workshop/setup/setup.sh` or `pwsh workshop/setup/setup.ps1` with no options.

The script exits 2 and writes nothing when an answer cannot work, for example `hosted-review` without the `github` remote. Tell the participant what it printed and ask again.

Preflight is the script's last step, and on the first run in a new container it can take a few minutes.

## Report

Tell the participant:

- what was recorded: the tracker, the remote and the optional lanes;
- for a hosted tracker, the field its state labels are stored in, the environment variable they have to set, as the script printed it, and the page `workshop/setup/<tracker>.md`, which says what the variable holds and what they need before the day;
- the result of preflight. When it failed, give the `FAIL` lines and point to `workshop/preflight/README.md`, which says what to do for each.

To change an answer later, run setup again. `workshop/setup/README.md` describes every question and every field of `workshop/config.yml`.
