# Copilot surfaces off GitHub

Research for issue #5 (child of #2 "Wayfinder: software factory workshop"). Researched 2026-12-09 against primary sources (docs.github.com, Microsoft Learn / Azure DevOps blog, Atlassian developer docs, microsoft/azure-devops-mcp repo).

**Question:** Which GitHub Copilot surfaces work when the tracker is Azure DevOps (ADO), Jira, or local, and when the git remote is not GitHub or absent? What plan does each need, and can each run non-interactively (CI/script)?

## TL;DR

- **Local-first surfaces are platform-agnostic.** Copilot CLI and IDE agent mode (VS Code etc.) operate on a local working tree; they don't care where (or whether) the remote lives. Trackers come in via MCP servers (ADO, Atlassian Rovo) or plain files.
- **Copilot CLI is the only surface that is both platform-agnostic and CI-capable** (`copilot -p ... --allow-tool ...`, token via env var). It can even run without GitHub auth using BYOK / `COPILOT_OFFLINE=true`.
- **Copilot cloud agent (ex "coding agent") requires the repo to be hosted on GitHub.** ADO Boards and Jira can *trigger* it, but it always opens a PR on a GitHub repo.
- **Copilot code review** exists on GitHub PRs *and* now on **Azure Repos PRs** (public preview, billed via Azure subscription). For other remotes/no remote, use CLI `/review` or IDE review.
- **GitHub Models is retired (30 Jul 2026)** — drop it from the workshop.

## Matrix

Legend: ✅ works · ⚠️ works with caveats · ❌ not supported

| Surface / feature | ADO tracker | Jira tracker | Local tracker (files) | Non-GitHub git remote | No remote | Plan required | Non-interactive / CI |
|---|---|---|---|---|---|---|---|
| **IDE agent mode** (VS Code, VS, JetBrains…) | ✅ via ADO MCP server | ✅ via Atlassian Rovo MCP | ✅ | ✅ | ✅ | Any Copilot plan; Free = "Limited" agents, auto model only [1] | ❌ interactive only (use CLI for automation) |
| **Copilot CLI** | ✅ via ADO MCP | ✅ via Rovo MCP | ✅ | ✅ | ✅ | All Copilot plans incl. Free [1][6]; **no GitHub plan needed with BYOK / Entra** [3] | ✅ `-p` + `--allow-tool`/`--allow-all-tools`; auth via `COPILOT_GITHUB_TOKEN`/`GH_TOKEN` (fine-grained PAT with *Copilot Requests*) — works in Azure Pipelines/Jenkins etc.; in GitHub Actions can use `GITHUB_TOKEN` + `copilot-requests: write` [3][4][5] |
| **Custom instructions / custom agents / skills** (`.github/copilot-instructions.md`, `.github/agents`, `.github/skills`, `~/.copilot/…`) | ✅ | ✅ | ✅ | ✅ (files in repo) | ✅ | Same as host surface | ✅ when hosted by CLI [6][7] |
| **ADO MCP server** (Microsoft) | ✅ | n/a | n/a | ✅ | ✅ | ADO org; **remote** server needs Entra-backed org (no MSA orgs) [8]; Copilot plan of the client | ⚠️ Remote = OAuth (interactive). **Local** `@azure-devops/mcp` supports `--authentication pat` / `envvar` / `azcli` → CI-capable [9] |
| **Atlassian Rovo MCP server** | n/a | ✅ (Jira Cloud) | n/a | ✅ | ✅ | Atlassian Cloud site; Copilot plan of the client | ⚠️ Default OAuth 2.1; **API-token auth** (Basic email:token or service-account Bearer key) if admin enables it → CI-capable; some tools OAuth-only [10] |
| **Copilot cloud agent** (coding agent / "Copilot in the cloud") | ⚠️ trigger from Azure Boards work item → PR on **GitHub** repo [11] | ⚠️ trigger from Jira (needs Jira Cloud + Rovo enabled) → PR on **GitHub** repo [12] | ❌ (GitHub issues/chat only) | ❌ repo must be on GitHub [6] | ❌ | Paid plans only (Pro, Pro+, Max, Business, Enterprise) [6][11][12] | ⚠️ async by design; start from GitHub issue/integrations or CLI `/delegate` (needs GitHub auth) [3] |
| **Copilot code review** (PR reviewer) | ✅ **Azure Repos PRs** (public preview; enable at org/project/repo; branch-policy auto-review; billed to Azure subscription) [13][14] | ⚠️ only if code is on GitHub or Azure Repos | ⚠️ local review via CLI `/review` / IDE | ❌ for other hosts (GitLab/Bitbucket) — use CLI `/review` | ⚠️ CLI `/review` only | GitHub: paid plans; orgs on Business/Enterprise can enable for unlicensed members [15]. Azure Repos: Azure subscription billing [14] | ✅ auto-review on PR (GitHub ruleset / ADO branch policy); or `copilot -p '/review …'` in any CI [4][16] |
| **GitHub Models** | — | — | — | — | — | **Retired 30 Jul 2026** [17] | — |

## Key caveats

1. **Cloud agent is the hard GitHub dependency.** Any lane that wants "assign ticket → agent opens PR in the background" needs a GitHub-hosted repo. Platform-neutral alternative: run Copilot CLI headless in the customer's own CI (e.g. an Azure Pipelines job triggered by a work-item state), which then pushes a branch to any remote.
2. **CLI without GitHub auth loses** `/delegate`, the GitHub MCP server and GitHub code search [3]. Everything local (edit, shell, MCP to ADO/Jira, skills, agents, `/review`) still works.
3. **CI auth for CLI:** classic PATs (`ghp_`) are not supported; use a fine-grained PAT owned by a personal account with *Copilot Requests* permission [3]. In GitHub Actions, `GITHUB_TOKEN` usage in org repos is metered to the org and needs the "Allow use of Copilot CLI billed to the organization" policy [5].
4. **Tool approvals in headless runs** must be pre-granted (`--allow-tool`, `--allow-all-tools`); docs warn this gives Copilot your full shell/file access — sandbox the runner [2].
5. **ADO remote MCP** is the recommended path but OAuth/Entra-only; for scripted use pick the local stdio server with PAT/bearer token [8][9].
6. **Rovo MCP API-token auth** must be enabled by an Atlassian org admin; service-account keys need `read:me` and `read:account` scopes [10].
7. **Plans changed in 2026**: plans are now metered in *GitHub AI Credits* (Free, Student, Pro, Pro+, Max, Business, Enterprise, "Copilot access"); all plans include Copilot CLI and the Copilot app; Copilot is not available on GitHub Enterprise Server [1].
8. **Copilot code review for Azure Repos** runs on Microsoft-hosted agents or Managed DevOps Pools; self-hosted agents not supported (preview) [13].

## Implications for the workshop

- Make **Copilot CLI + IDE agent mode + repo-level customizations (instructions/agents/skills) + MCP** the default track; it works for ADO, Jira, local trackers and any/no remote.
- Use **CLI headless (`copilot -p`)** as the "automation" rung of each lane's maturity curve (intake triage, spec drafting, test generation, `/review`, ops summaries) — portable to any CI.
- Treat **cloud agent** and **GitHub/ADO PR code review** as optional, platform-specific "upgrades" on the maturity curve.
- Remove GitHub Models from scope.

## Sources

1. Plans for GitHub Copilot — https://docs.github.com/en/copilot/get-started/plans
2. GitHub Copilot CLI (modes, `-p`, approvals, sandbox) — https://docs.github.com/en/copilot/concepts/copilot-surfaces/copilot-cli
3. Authenticating GitHub Copilot CLI (BYOK, Entra, offline mode, token types, env vars) — https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/authenticate-copilot-cli
4. Running Copilot CLI programmatically — https://docs.github.com/en/copilot/how-tos/copilot-cli/automate-copilot-cli/run-cli-programmatically
5. Copilot CLI in GitHub Actions — https://docs.github.com/copilot/concepts/agents/copilot-cli/copilot-cli-in-github-actions and https://docs.github.com/en/copilot/how-tos/copilot-cli/use-copilot-cli-in-actions
6. Agent skills (also states cloud agent availability: paid plans, repos stored on GitHub; CLI on all plans) — https://docs.github.com/copilot/concepts/customizations/agent-skills
7. Custom agents (supported surfaces) — https://docs.github.com/en/copilot/concepts/customizations/custom-agents
8. Azure DevOps MCP Server overview — https://learn.microsoft.com/en-us/azure/devops/mcp-server/mcp-server-overview?view=azure-devops
9. microsoft/azure-devops-mcp README and getting started (auth modes) — https://github.com/microsoft/azure-devops-mcp and https://github.com/microsoft/azure-devops-mcp/blob/main/docs/GETTINGSTARTED.md
10. Atlassian Rovo MCP — getting started and API-token auth — https://developer.atlassian.com/cloud/rovo-mcp/guides/getting-started/ and https://developer.atlassian.com/cloud/rovo-mcp/guides/configuring-authentication-via-api-token/
11. Integrating Copilot cloud agent with Azure Boards — https://docs.github.com/copilot/how-tos/use-copilot-agents/coding-agent/integrate-coding-agent-with-azure-boards
12. Integrating Copilot cloud agent with Jira — https://docs.github.com/en/copilot/how-tos/copilot-integrations/integrate-cloud-agent-with-jira
13. Copilot Code Reviews for Azure Repos (public preview), 26 Aug 2026 — https://devblogs.microsoft.com/devops/copilot-code-reviews-for-azure-repos-public-preview/
14. Get started with Copilot code review for pull requests – Azure Repos — https://learn.microsoft.com/en-us/azure/devops/repos/git/copilot-code-reviews?view=azure-devops
15. GitHub Copilot code review (availability, unlicensed users) — https://docs.github.com/en/copilot/concepts/agent-capabilities/agent-powered-workflows-and-operations/code-review
16. Requesting a code review with Copilot CLI — https://docs.github.com/en/copilot/how-tos/copilot-cli/use-copilot-cli/agentic-code-review
17. GitHub Models (retired) — https://docs.github.com/en/github-models
