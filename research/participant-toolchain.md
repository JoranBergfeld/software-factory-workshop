# Participant toolchain and preflight checks

Research for issue #21 (feeds #17 "Participant setup and preflight"). Researched 2026-12-10 against primary sources. Each fact carries a source number; the date given is the page's own date (ms.date, release date, or last commit), or "undated" when the page shows none, in which case it was read on 2026-12-10.

Builds on `research/copilot-surfaces-off-github.md` (branch `research/copilot-surfaces-off-github`), which already covers which Copilot surfaces work off GitHub, `copilot -p` headless auth in CI, ADO/Rovo MCP auth modes and plan gates. Those facts are not repeated here. GitHub Models is retired and out of scope.

**Not executed.** Nothing here was run inside the workshop dev container. Every command below comes from documentation or a vendor repo. The preflight checks need one dry run on a Windows (x64) and an Apple Silicon (arm64) host before they are trusted.

## TL;DR

- **Everything core runs inside the Linux dev container.** Copilot CLI, `gh`, `az`, `azd`, the Azure MCP server, the ADO MCP server, Playwright MCP, CodeQL and the coverage tools all have Linux x64 and arm64 builds. None of them needs the host, except a browser for the device-code page.
- **Auth inside the container is device code or an env var.** Copilot CLI, `az`, `azd` and `gh` default to (or offer) device code in a dev container. For an unattended preflight, a fine-grained PAT with the *Copilot Requests* permission in `COPILOT_GITHUB_TOKEN` is the documented path. Classic `ghp_` PATs do not work [C2].
- **Smallest delegated-job smoke test:** `copilot -p '…' -s --allow-tool='shell(git:*)' --no-ask-user` against the eShop checkout. Exit 0 plus a non-empty answer is the pass. Free plan: omit `--model` (auto model only) [C1][C4].
- **Prompt mode does not load workspace MCP servers or repo hooks unless the folder is trusted.** Use `--trust-folder` or `GITHUB_COPILOT_PROMPT_MODE_WORKSPACE_MCP=true` for `.mcp.json` / `.github/mcp.json`. `.vscode/mcp.json` is not read by the CLI at all [C4][T1].
- **Precedence differs between agents and skills.** A personal agent (`~/.copilot/agents/`) beats a repo agent with the same ID. A repo skill beats a personal skill with the same name [C5][C6].
- **eShop already ships Copilot config.** The pinned snapshot has `.github/skills/dotnet-inspect`, `.github/skills/playwright-cli` and a `.github/copilot/settings.json` that enables the `aspire@aspire-skills` plugin. Workshop skills must not collide with these names [E3].
- **The Aspire dev container template asks for 8 CPUs, 32 GB RAM and 64 GB disk, and pins .NET 10.** The workshop container must override the `dotnet` feature to `11.0`. On a laptop `hostRequirements` only warns; on Codespaces it picks an 8-core machine, which turns the 120 free hours into 15 [A1][A2][X1].
- **`aspire deploy` does not need azd.** It uses `az login` credentials by default [Z6].
- **The Azure SRE Agent has no preview banner, but there is no GA announcement either.** Its docs disagree on regions (22 vs 3) and on the role needed to create one. It bills 4 AAU per hour per agent from creation until deletion, even when stopped. One shared agent per workshop is feasible, because it has its own per-user RBAC [Z10–Z15].
- **CodeQL is permitted on eShop (MIT) but not on proprietary code without GHAS**, and its docs list C# up to 14 / .NET 10 only. eShop is .NET 11. A C#-only bundle (150 MB) exists. Semgrep CE + gitleaks is the licence-free fallback; Semgrep's `--config auto` refuses to run with metrics off [Q1][Q6][Q10][Q12].
- **eShop tests run on Microsoft.Testing.Platform**, so coverlet.collector/msbuild are out. MTP CodeCoverage (already in MSTest.Sdk) → Cobertura → `diff-cover --compare-branch=main` is the smallest diff-coverage gate [E1][V1][V3][V5].

## 1. Copilot CLI inside the dev container

### Install

| Option | Detail | Source |
|---|---|---|
| Dev container feature | `ghcr.io/devcontainers/features/copilot-cli:1` (feature 1.1.4). Option `version`: `latest` (default), `prerelease` or a version string. Its `postStartCommand` runs `copilot update` only if `/etc/devcontainer-copilot-cli/auto-update` exists. | [C7] |
| npm | `npm install -g @github/copilot`. Needs Node.js 22+. | [C3] |
| Install script | `curl -fsSL https://gh.io/copilot-install \| bash`, `VERSION=` pins a version, `PREFIX=` sets the location. | [C3] |
| Release tarball | v1.0.124 (2026-12-09): `copilot-linux-x64.tar.gz` 179 MB, `copilot-linux-arm64.tar.gz` 172 MB. | [C8] |

- Linux needs the OpenSSL 3 (or 1.1.1) runtime libraries [C3]. The Ubuntu 24.04 base image used by the Aspire template has them (not separately verified).
- The CLI auto-updates itself. For a pinned workshop, set `COPILOT_AUTO_UPDATE=false` (or `--no-auto-update`); otherwise a newer cached version runs instead of the installed one [C4].
- The page lists no CPU architectures. The release ships linux x64, linux arm64 and musl builds [C3][C8].

### Auth

- **Interactive:** `copilot login` (or `/login`). In "a remote terminal (for example, SSH, GitHub Codespaces, or a dev container) or in CI" it defaults to the OAuth device code flow. `--device-code` forces it. `--with-token` reads a token from stdin [C4].
- **Env var precedence:** `COPILOT_GITHUB_TOKEN` > `GH_TOKEN` > `GITHUB_TOKEN` > stored OAuth token > `gh auth token`. "An environment variable silently overrides a stored OAuth token" [C2].
- **Codespaces exception:** the injected `GITHUB_TOKEN` (`ghu_`/`ghs_`) does not beat a stored `/login` account, unless `COPILOT_GITHUB_TOKEN` or `GH_TOKEN` is set [C2][C4]. So in Codespaces the participant still needs `copilot login` once, or an explicit token.
- **Token types:** `gho_` (OAuth) yes; `github_pat_` (fine-grained) yes, but only if owned by a personal account and granted the *Copilot Requests* account permission; `ghu_` yes via env var; `ghp_` (classic) **no** [C2].
- **Storage:** the OS keychain (Secret Service on Linux). On a headless Linux box without a Secret Service keyring, the CLI *prompts* to store the token in plaintext at `~/.copilot/config.json` [C2]. In a dev container this means: either accept plaintext (and persist `~/.copilot` in a volume so it survives a rebuild), or use the env var. The docs do not say what happens to that prompt in `-p` mode.
- **No non-interactive status command is documented.** The docs only give `/user` inside a session [C2]. The smoke test below doubles as the auth check.
- **Gotcha:** if the participant also exports `GH_TOKEN` for `gh` (for example a token without *Copilot Requests*), Copilot CLI picks it up over a working `copilot login`. Recommend `COPILOT_GITHUB_TOKEN` for Copilot and `GH_TOKEN` only for `gh`, or neither.

### Non-interactive smoke test

Flags confirmed in the command reference [C4]:

- `-p/--prompt` exits after completion, "with a nonzero status if the run is interrupted or the model returns a completely empty final response". 130 on Ctrl+C, 143 on SIGTERM.
- `-s/--silent` prints only the agent response.
- `--allow-tool` / `--deny-tool` take `Kind(argument)` patterns: `shell(git:*)`, `write`, `write(src/*.ts)`, `read`, `url(github.com)`, `MyMCP(tool)`, `MyMCP`. Deny beats allow, even with `--allow-all`.
- `--no-ask-user`, `--agent=AGENT`, `--model=MODEL` (`auto` allowed), `--output-format=json` (JSONL), `--available-tools`, `--excluded-tools`, `--add-dir`, `--additional-mcp-config=@file`, `--disable-builtin-mcps`, `--trust-folder`, `--share=<path>`, `--no-custom-instructions`.
- `COPILOT_TASK_WAIT_TIMEOUT_SECONDS` (default 600) caps how long `-p` waits for background shells/agents.

Candidate checks, smallest first (run from the eShop checkout root):

```bash
# 1. Version (no auth): pass = exit 0, prints "GitHub Copilot CLI <version>"
copilot --version

# 2. Auth + model reachable: pass = exit 0 and output contains PONG
copilot -p 'Reply with the single word PONG and nothing else.' -s --no-ask-user

# 3. Delegated job using a tool: pass = exit 0 and output equals `git rev-parse --short HEAD`
copilot -p 'Run git rev-parse --short HEAD and reply with only its output.' \
  -s --no-ask-user --allow-tool='shell(git:*)'

# 4. Custom agent + skill load: pass = exit 0 and output names the agent/skill
copilot -p 'Which skills are available to you? List their names only.' -s --no-ask-user
copilot -p 'Say which agent you are.' -s --no-ask-user --agent=<workshop-agent-id>
```

Checks 3–4 are composed from documented flags; their exact output is model-dependent, so the pass condition should be a `grep`, not equality. The docs do not give a deterministic "list skills" command, but `copilot skill list` exists as a terminal subcommand [C6] and is the better check for check 4 if it works without a session (not verified).

`copilot mcp list --json` lists configured servers grouped by source (no auth needed per the docs) and is the MCP-config check [C4].

### Where the CLI reads customisations (repo vs user)

| Thing | Repo level | User level | Precedence / notes | Source |
|---|---|---|---|---|
| Custom instructions | `CLAUDE.md`, `GEMINI.md`, `AGENTS.md`, `.github/copilot-instructions.md`, `.github/instructions/**/*.instructions.md`, `.claude/rules/**/*.md` (each in Git root **and** cwd) | `$HOME/.copilot/copilot-instructions.md`, `$HOME/.copilot/instructions/**/*.instructions.md`; extra dirs via `COPILOT_CUSTOM_INSTRUCTIONS_DIRS` | All merged. `--no-custom-instructions` disables. `@path` imports work in AGENTS.md, CLAUDE.md, copilot-instructions.md | [C4] |
| Custom agents | `.github/agents/` (also `.claude/` via `--add-dir`) | `~/.copilot/agents/` | **Personal wins** on same ID. ID = file name minus `.agent.md`/`.md` | [C5][C4] |
| Skills | `.github/skills/`, `.claude/skills/`, `.agents/skills/` | `~/.copilot/skills/`, `~/.agents/skills/`; extra via `COPILOT_SKILLS_DIRS` or `skillDirectories` setting | **Project wins** on same name | [C6][C9] |
| MCP servers | `.mcp.json` and `.github/mcp.json`, from cwd up to Git root; **only if folder trusted**. `.vscode/mcp.json` is not read | `~/.copilot/mcp-config.json` | `--additional-mcp-config` > plugins > workspace > user | [C4][T1] |
| Settings | `.github/copilot/settings.json` (overridable keys only), `.github/copilot/settings.local.json` | `~/.copilot/settings.json` | `model`/`effortLevel` overrides only apply in a trusted folder | [C4][C9] |
| Hooks | `.github/hooks/` | `~/.copilot/hooks/`, or `hooks` in settings.json | Repo hooks load in `-p` only if trusted, `COPILOT_ALLOW_ALL=true`, or `GITHUB_COPILOT_PROMPT_MODE_REPO_HOOKS=true` | [C4][C9] |
| Trusted folders | — | `trustedFolders` array in `~/.copilot/config.json` | Setup can pre-seed this for `/workspaces/eShop` instead of passing `--trust-folder` every time | [C10] |

`COPILOT_HOME` relocates everything under `~/.copilot` [C4].

**Implication for setup:** the participant's tracker choice is a repo-level fact (MCP server in `.github/mcp.json`, instructions/skills in `.github/`), so it travels with the checkout. Secrets go in env vars referenced as `${VAR}` in the MCP config (the docs say variable expansion is supported in `env` and `headers`) [C4][T1]. Personal overrides belong in `~/.copilot`, which should be a named volume in the dev container so it survives rebuilds.

**Docs gap:** the reference says `--trust-folder` trusts "hooks, workspace MCP servers, and repository plugin settings", and `COPILOT_ALLOW_ALL=true` trusts the folder's "skills, plugins, MCP servers, and hooks" [C4]. Whether repo *skills and agents* load in `-p` mode in an untrusted folder is not stated. Treat it as unknown and pre-trust the folder.

### Plan gates (Copilot Free)

- All plans include Copilot CLI. Free = "Agents: Limited" and auto model selection only. MCP is included on Free (both in the Agents and Customization tables). Repo and personal custom instructions are included on Free [C1].
- The plans page does not list custom agents or agent skills per plan. No Free-plan limit on them is documented [C1].
- Free has "an allowance of GitHub AI Credits"; the number is not given on the plans or billing pages [C1][C11]. A 2–3 hour workshop's usage against that allowance is unknown and is the real Free-plan risk.
- The plans page contradicts itself on cloud agent: a note says "Copilot in the cloud is available on all plans, including Copilot Free", while the table marks it "Not included" for Free [C1]. Not relevant to the local lanes.
- An org Copilot MCP policy that disables MCP also stops the built-in GitHub MCP server [C4]. Participants on a company Copilot Business seat may have MCP or CLI disabled by policy.

### Built-in GitHub MCP server

`github-mcp-server` is configured automatically when auth is available and the account's MCP policy allows it. The CLI exposes a default subset (the command reference lists issue, PR, file, commit, Actions and label tools); `--add-github-mcp-toolset`, `--enable-all-github-mcp-tools` and `--disable-builtin-mcps` change it [C4][T2]. For a local-tracker participant, `--disable-builtin-mcps` keeps it out of the way.

## 2. Azure: CLI, azd, Azure MCP, SRE Agent

### Azure CLI

- Feature `ghcr.io/devcontainers/features/azure-cli:1` (1.3.0): options `version` (default `latest`), `extensions`, `installBicep`, `bicepVersion`, `installUsingPython` [Z1].
- Since az 2.61.0, `az login` opens a browser on Linux/macOS and falls back to device code when it can't; `--use-device-code` forces it [Z2]. In a dev container, use `az login --use-device-code`.
- MFA has been required for user sign-in to the CLI since September 2025; service principals and managed identities are exempt [Z3].
- Non-interactive alternatives: `--service-principal` (secret or certificate), `--federated-token`, `--identity` [Z2].
- Check: `az account show`. The docs define no exit-code contract; a pass condition of "exit 0 and `.id` equals the workshop subscription id" is ours.

### azd

- Feature `ghcr.io/azure/azure-dev/azd` (0.2.0): `version` (default `stable`), `extensions`. A sibling `azd-persistence` feature keeps `~/.azd` in a volume [Z4].
- `azd auth login --use-device-code`; `azd auth login --check-status` checks without logging in [Z5].
- `azd config set auth.useAzCliAuth true` reuses the `az login` session [Z5].
- **Not needed for `aspire deploy`.** Aspire's Azure deploy uses Azure CLI credentials by default; `Azure:CredentialSource` can switch to `AzureDeveloperCli` and others. It also needs `Azure:SubscriptionId`, `Azure:Location`, `Azure:ResourceGroup` (via `aspire secret set` or prompted) [Z6]. Drop azd from the core list unless a lane uses azd templates.
- Codespaces: "certain Azure security policies" can break `azd auth login` there; the documented workaround goes through `az login` [Z7].

### Azure MCP server

- Status: the repo README says "Azure MCP Server 2.0 is now generally available"; npm `@azure/mcp` latest is 3.0.3 [Z8].
- Install: `npx -y @azure/mcp@latest server start` (docs say Node LTS; the package declares `engines.node >=22`), `dnx Azure.Mcp` (.NET 10 SDK), `uvx --from msmcp-azure`, or the image `mcr.microsoft.com/azure-sdk/azure-mcp` [Z8][Z9].
- Auth chain for local stdio: Environment → VisualStudio → VisualStudioCode → AzureCli → AzurePowerShell → AzureDeveloperCli → InteractiveBrowser. `AZURE_TOKEN_CREDENTIALS=AzureCliCredential` pins it to the `az login` session, which is what the dev container should do [Z9].
- The docs disagree on browser fallback: the SRE Agent MCP page says interactive fallback is off in server mode [Z12]; the repo's Authentication.md lists InteractiveBrowser last with no caveat [Z9]. Pinning to AzureCliCredential sidesteps it.
- Size: not documented. npm metadata (not a doc) shows `@azure/mcp-linux-x64` 3.0.3 unpacked at about 158 MB.
- **No documented headless smoke command.** The docs only show natural-language prompts ("list resource groups"). Candidate: `copilot -p 'Using the Azure MCP server, list my resource groups. Reply with the count only.' -s --no-ask-user --allow-tool='azure'` with the server in `~/.copilot/mcp-config.json` as `azure`. Pass = exit 0 and a number. Composed, not documented.

### Azure SRE Agent

- **Status:** core pages carry no preview banner, but no GA announcement was found; the `az sre` CLI extension is explicitly preview [Z10][Z11].
- **Regions — docs disagree.** The supported-regions page (2026-08-19) lists 22 regions including Sweden Central, France Central, UK South, East US 2 [Z13]; the FAQ (2026-06-02) lists only Sweden Central, East US 2 and Australia East [Z14]. An empty region dropdown means the subscription isn't registered, and registration is requested through a GitHub issue [Z14].
- **Who can create one — docs disagree.** "Owner, or Contributor + User Access Administrator" [Z15] vs "Owner or User Access Administrator" plus `Microsoft.App` registered [Z14]. The CLI path also needs `Microsoft.ManagedIdentity` registered and az ≥ 2.75.0 [Z11]. The browser must reach `*.azuresre.ai` and `sre.azure.com`.
- **Provisioning:** "typically two to five minutes", plus several minutes for role propagation [Z15].
- **Creation paths:** portal (sre.azure.com), `az sre agent create`, Bicep/ARM `Microsoft.App/agents`, Terraform, azd templates, Azure MCP `sreagent_*` tools. Chat is portal-only [Z11].
- **Pricing:** 4 AAU per hour per agent, fixed, until the agent is deleted (stopping doesn't end it), plus per-token usage. New customers get 30 days without the fixed charge [Z16].
- **Sharing:** one agent serves many users through four roles (Reader, Standard User, Author, Administrator), assigned with `az role assignment create`. Azure Owner/Contributor does not imply them [Z17].
- **What a participant needs:** if the facilitator pre-creates one agent per workshop, a participant needs only a browser, an Entra identity in the tenant, and the *Standard User* (chat) or *Author* role on the agent. If each participant creates their own, they need Owner (or Contributor + UAA) on a subscription in a supported region with the two providers registered, which is a tenant gate most corporate participants won't pass.

## 3. Static analysis: CodeQL CLI and licence-free alternatives

### CodeQL CLI

- **Version and size:** bundle v2.27.6 (2026-11-24). `codeql-bundle-linux64.tar.gz` 696 MB, `.tar.zst` 559 MB, a **C#-only `codeql-bundle-csharp-linux64.tar.zst` 150 MB**; bare CLI zip 419 MB. Extracted size not documented. The bundle includes `codeql/csharp-queries` [Q1].
- **No dev container feature** for CodeQL on containers.dev. Install by downloading and unpacking the bundle in the Dockerfile or `postCreateCommand` [Q2].
- **Build modes:** `--build-mode none` is GA for C# since 2024-08-28 [Q3]. Docs rate accuracy none "Good", autobuild "Good", manual "Best"; with `none`, generated code is not analysed [Q4]. For C#, `none` restores dependencies heuristically, "can use only one version" when several are referenced, and needs nuget.org or a private feed [Q5]. Autobuild runs `dotnet build` on the root-most solution [Q5].
- **.NET 11 gap:** the supported-languages page lists "C# up to 14" and .NET 5–10. **.NET 11 and C# 15 are not listed** [Q6]. eShop targets .NET 11. Extraction will probably still run in `none` mode, but the result is outside the documented support.
- **Commands** [Q7][Q8]:

  ```bash
  codeql database create /tmp/cq-db --language=csharp --build-mode=none --source-root src/Catalog.API
  codeql database analyze /tmp/cq-db codeql/csharp-queries --format=sarif-latest --output=catalog.sarif
  ```

  `--download` is only needed for packs not on disk; the bundle already has the C# packs. `none` mode still needs network for NuGet restore.
- **Hardware:** under 100K LOC: 8 GB RAM, 2 cores; 100K–1M LOC: 16 GB, 4–8 cores; an SSD with ≥14 GB free. `--threads` defaults to 1; `--threads=0` uses all cores [Q9]. **No eShop timing is documented**; measure one project and the full repo during the dry run.
- **Licence:** the CodeQL Terms allow anyone to "perform analysis on the Open Source Codebase", "perform academic research" and "demonstrate the Software", but not use "in connection with any codebase that is not an Open Source Codebase (e.g., code in a private repo in GitHub)" without a GitHub Advanced Security / Code Security licence [Q10]. dotnet/eShop is MIT, so analysing the eShop snapshot is permitted. **Pointing CodeQL at a participant's own proprietary code is not**, unless their org licenses GHAS. A local-only checkout of eShop with workshop edits is still eShop (our reading).

### Licence-free alternatives

| Tool | Version | Install | Size | Check | Gate |
|---|---|---|---|---|---|
| Semgrep CE | 1.189.0 (2026-12-09) | `pipx install semgrep` / `uv tool install semgrep`; image `semgrep/semgrep`; community feature `ghcr.io/sonikro/devcontainer-features/semgrep:1` | 75 MB wheel | `semgrep scan --config p/csharp --metrics=off --error` | Engine LGPL-2.1. CE is single-file/single-function analysis only. **`--config auto` refuses to run with metrics off.** Registry rules are under the Semgrep Rules License ("internal business use only"). The docs describe C# support only for the paid product ("up to C# 13") [Q11][Q12][Q13] |
| gitleaks | 8.30.1 (2026-03-21) | release binary, brew, `ghcr.io/gitleaks/gitleaks`; community features exist | 8.2 MB tarball | `gitleaks dir -v .` or `gitleaks git -v .` (exit 0 = no leaks) | MIT [Q14] |
| osv-scanner | 2.7.1 (2026-11-09) | release binary, `go install`, brew | 58 MB binary | `osv-scanner scan source -r .` | Apache-2.0. **Docs and source disagree on .NET:** docs list only `deps.json`, `packages.config`, `packages.lock.json`; source on main also has `dotnet/csproj` and `dotnet/nugetcpm` (reads `Directory.Packages.props`). eShop has no `packages.lock.json`. Whether the 2.7.1 binary includes the CPM extractor is unverified [Q15][Q16] |
| `dotnet package list --vulnerable` | in SDK | none | 0 | `dotnet package list --vulnerable --include-transitive --format json` | Needs network for nuget.org vulnerability data [Q17] |

Semgrep `p/csharp` is fetched from the registry at run time; pre-download the rules into the container (`semgrep --config p/csharp --dump-config` style workflows are not documented, so vendoring a rules directory is the safe route).

## 4. .NET diff coverage

**What eShop uses** [E1]: `global.json` sets `"test": {"runner": "Microsoft.Testing.Platform"}`. Unit-test projects use `Sdk="MSTest.Sdk"` (4.5.3); functional-test projects use `Microsoft.NET.Sdk` + `xunit.v3.mtp-v2`; `tests/Directory.Build.props` sets `UseMicrosoftTestingPlatformRunner=true`. Everything is on **Microsoft.Testing.Platform (MTP)**, which rules out the classic VSTest collectors.

| Option | Prerequisite | Command | Notes |
|---|---|---|---|
| **Microsoft.Testing.Extensions.CodeCoverage** | Already in MSTest.Sdk's default profile; add the package to the xunit.v3 projects | `dotnet test -- --coverage --coverage-output-format cobertura --results-directory-layout per-module` | Formats `coverage`, `xml`, `cobertura`. "Closed-source free to use". Without per-module layout, reports from several projects can overwrite each other silently [V1][V2] |
| coverlet.MTP (coverlet 10.1.1, 2026-11-15) | Package in each test project; .NET 8+ | `dotnet test --coverlet --coverlet-output-format cobertura` | "coverlet.collector and coverlet.msbuild cannot be used with the Microsoft Testing Platform." coverlet.console works with `--no-build` [V3] |
| ReportGenerator 5.6.3 (2026-12-05) | `dotnet tool install -g dotnet-reportgenerator-globaltool` | merges Cobertura, HTML/Markdown summary | Has history deltas, risk hotspots, thresholds. **No git-diff / changed-lines coverage documented** [V4] |
| **diff-cover** 12.0.0 (2026-12-04) | Python ≥3.11, `pipx install diff-cover` | `diff-cover coverage.cobertura.xml --compare-branch=main --fail-under=80` | Reads Cobertura, exits non-zero below threshold. Default compare branch is `origin/main`; the source passes `<branch>...HEAD` to git, so a local `main` should work with no remote (inferred from source, not run). `--diff-file` also exists [V5] |
| .NET-native diff-coverage tools | — | — | Only 0.x NuGet tools with tiny download counts (Sanet.Cocodif, dotnet-diff-coverage, dotnet-covdiff, CoverageX). None established; maintenance not checked [V6] |

**Recommended minimal combo:** MTP CodeCoverage (no new package for MSTest projects) → Cobertura → `diff-cover --compare-branch=<workshop base ref>`. Python 3.11+ is already in the Aspire template via the `python` feature (version `os-provided`; Ubuntu 24.04 ships 3.12, not separately verified) [A2]. ReportGenerator is optional, for a human-readable report.

## 5. Tracker access: list one work item

The default tracker is local Markdown and needs nothing. Hosted trackers are optional.

### GitHub Issues

- `gh`: feature `ghcr.io/devcontainers/features/github-cli:1` (1.1.3) [C7]. Auth: `GH_TOKEN` then `GITHUB_TOKEN` override stored credentials; `GH_PROMPT_DISABLED` stops prompts [T3]. Fine-grained PAT needs *Issues: read* on the repo [T4].
- GitHub MCP server: built into Copilot CLI (section 1), so no extra config is needed. Standalone: remote `https://api.githubcopilot.com/mcp/` with `Authorization: Bearer <PAT>`, or local `ghcr.io/github/github-mcp-server` (now defaults to an OAuth browser login when no PAT is given) [T2].

```bash
# pass = exit 0 and prints an issue number (seed one issue first; an empty repo prints nothing)
gh auth status >/dev/null && gh issue list -R OWNER/REPO --limit 1 --state all \
  --json number --jq '.[0].number' | grep -Eq '^[0-9]+$'
```

### Azure DevOps

- Local `@azure-devops/mcp`: Node 20+; `npx -y @azure-devops/mcp ORG -a <mode> -d core work work-items`. Modes: `interactive` (default), `azcli`, `env` (DefaultAzureCredential), `envvar` (reads `ADO_MCP_AUTH_TOKEN`, a bearer token), `pat` (reads `PERSONAL_ACCESS_TOKEN`, which must be **base64 of `email:pat`**) [T5]. In the dev container, `-a azcli` reuses `az login`.
- Remote: `https://mcp.dev.azure.com/{org}`, streamable HTTP, Entra OAuth only; headers `X-MCP-Toolsets`, `X-MCP-Readonly: true`. The repo README still says "preview"; Learn is silent on status [T5][T6].
- Global PATs stop working on 2027-01-27; use org-scoped PATs [T7].

```bash
# pass = prints a numeric id. PAT scope: Work Items (Read)
curl -fsS -u ":$AZURE_DEVOPS_EXT_PAT" -H 'Content-Type: application/json' \
  -d '{"query":"SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project"}' \
  "https://dev.azure.com/ORG/PROJECT/_apis/wit/wiql?\$top=1&api-version=7.1" | jq -e '.workItems[0].id'
```

Alternative: `az boards query --org https://dev.azure.com/ORG --project PROJECT --wiql "…"` with the `azure-devops` az extension and `AZURE_DEVOPS_EXT_PAT` [T8].

### Jira (Atlassian Rovo MCP)

- Endpoint is now **`https://mcp.atlassian.com/v2/mcp`**. "On March 1, 2027 any existing utilization of v1 will automatically start to expose and utilize v2 tools." GitHub Copilot CLI is a listed client [T9].
- API-token auth (admin must enable it): `Authorization: Basic base64(email:api_token)` or `Bearer <service-account key>`. Tokens aren't site-bound, so tools need an explicit `cloudId`; the tool set can be smaller than with OAuth [T10].
- Jira REST: `/rest/api/3/search` is "Currently being removed"; use `GET /rest/api/3/search/jql` [T11].
- `acli` (official Atlassian CLI) has amd64 and arm64 builds and `acli jira workitem search --jql … --limit 1 --json`, but Atlassian now points to a newer CLI and plans to deprecate acli [T12]. Use curl.

```bash
# pass = prints a key like PROJ-1
curl -fsS -u "$JIRA_EMAIL:$JIRA_API_TOKEN" -H 'Accept: application/json' \
  "https://SITE.atlassian.net/rest/api/3/search/jql?jql=project%3DKEY&maxResults=1&fields=summary" \
  | jq -e -r '.issues[0].key'
```

These REST checks prove the account and token. Proving the *MCP* path needs a Copilot prompt that calls the server, e.g. `copilot -p 'Using the ado MCP server, give the id of one work item in PROJECT. Reply with the id only.' -s --no-ask-user --allow-tool='ado'` (composed from documented flags; not tested).

## 6. Playwright MCP inside the container

- Package `@playwright/mcp`, Node 20+. Headed by default; use `--headless`, `--isolated`, and `--no-sandbox` when running as root [T13][T14].
- `--browser` is documented as `chrome|firefox|webkit|msedge`; `chromium` is undocumented but used in the README's Docker example and confirmed by a maintainer [T13][T15].
- **Apple Silicon trap:** branded Chrome does not install on linux/arm64 ("ERROR: not supported on Linux Arm64"). Use `--browser chromium` on every host so x64 and arm64 behave the same [T15].
- Install: `npx playwright install --with-deps chromium` (`--only-shell` for headless-only). Cache: `~/.cache/ms-playwright`, override with `PLAYWRIGHT_BROWSERS_PATH` [T16].
- Sizes (Playwright's own figures, measured on macOS): Chromium 281 MB, Firefox 187 MB, WebKit 180 MB. Headless-shell size not documented [T16].
- Running Chromium as root disables its sandbox; Docker guidance is `--init --ipc=host`. Alpine is not supported [T17].
- Image `mcr.microsoft.com/playwright/mcp` supports headless Chromium only; arm64 availability not verified [T13].
- **eShop already has Playwright** (`playwright.config.ts`, `e2e/`, a `playwright-cli` skill, and a CI job that runs `npx playwright install --with-deps chromium`). Base URL is `http://localhost:5045` with Desktop Chrome device settings [E3][E4]. The MCP and the existing e2e suite can share one Chromium download.

```bash
# pass = exit 0
npx -y @playwright/mcp@latest --help >/dev/null && ls ~/.cache/ms-playwright | grep -q '^chromium'
```

## 7. Pre-download list

| Item | Rough size | Source / note |
|---|---|---|
| .NET SDK 11.0.101 (latest; eShop's `global.json` pins `11.0.100` with `rollForward: latestFeature`) | 211 MB (linux-x64 tar.gz), 204 MB (arm64) | [E1][E2]. .NET 11 is STS, released 2026-12-08 as 11.0.1 |
| Copilot CLI 1.0.124 | 179 MB (linux-x64), 172 MB (arm64) | [C8] |
| eShop container images | `redis:8.10` 65 MB, `rabbitmq:4.4` 134 MB, `ankane/pgvector:latest` 160 MB (compressed, per arch) | Tags from Aspire 17.0 [E5]; sizes from Docker Hub API [E6]. **`ankane/pgvector:latest` was last pushed 2023-10-11** |
| Playwright Chromium | ~281 MB | [T16] |
| Azure MCP (npm, linux-x64) | ~158 MB unpacked | npm metadata, not a doc |
| CodeQL bundle v2.27.6 | 150 MB (C#-only `.tar.zst`) or 559–696 MB (full) | [Q1]; extracted size not documented |
| Semgrep CE + `p/csharp` rules | 75 MB wheel + rules | [Q11]; rules must be vendored to run offline |
| NuGet restore for eShop | not documented; measure once | |
| Built dev container image | not documented; measure once | Aspire template base `mcr.microsoft.com/devcontainers/base:3-ubuntu24.04` + 7 features [A2] |

The images must be pulled **inside** the Docker-in-Docker daemon, not on the host: DinD has its own image store (that is the point of DinD [A1]). Host-side `docker pull` does not help. The docker-in-docker feature keeps `/var/lib/docker` in a volume (not verified for the current feature version), so a pull done during `postCreateCommand` survives container restarts but not a volume prune.

## Couldn't verify / docs silent

- CodeQL run time and memory on eShop; CodeQL accuracy on C# 15 / .NET 11 (unlisted).
- Whether osv-scanner 2.7.1 binaries read `Directory.Packages.props`; Semgrep CE's real C# rule coverage.
- That `diff-cover --compare-branch=main` works with no remote (inferred from source).

- Whether repo skills and custom agents load in `copilot -p` in an untrusted folder (docs only list hooks, MCP and plugin settings).
- The size of Copilot Free's monthly AI-credit allowance, and how much a workshop consumes.
- What the plaintext-token prompt does in `-p` mode on a keyring-less Linux container.
- Whether `copilot skill list` and `copilot mcp list --json` run without auth or a TTY.
- Azure SRE Agent GA date and the definitive region list and creator role (docs disagree).
- A documented headless smoke command for the Azure MCP server.
- Whether the Aspire dev container feature can pin an Aspire CLI version (its options are only `installCli` and `useDailyBuilds`; the template uses `aspire:2`, the README shows `aspire:3`) [A3].
- Rovo `/v1/sse` status, Rovo MCP GA status, ADO remote MCP GA status.
- Whether `mcr.microsoft.com/playwright/mcp` has an arm64 build; Chromium headless-shell size.

## Implications for setup

Pass conditions marked *(ours)* are proposed here, not documented by the vendor.

### Before the workshop (on the participant's machine, at home)

| # | Check | Command | Pass |
|---|---|---|---|
| B1 | Host meets container needs | Docker Desktop (Windows: WSL2 backend) running; `docker info --format '{{.NCPU}} {{.MemTotal}}'` | ≥ 8 CPUs and ≥ 32 GB visible to Docker per the Aspire template [A2]. *(ours: set a lower floor only after the dry run measures eShop)* |
| B2 | Dev container builds | Open repo in container (VS Code or `devcontainer up`) | Build succeeds; `dotnet --version` starts with `11.0.`; `aspire --version` exits 0 |
| B3 | eShop images in the **inner** daemon | `docker image ls --format '{{.Repository}}:{{.Tag}}'` inside the container | lists `redis:8.10`, `rabbitmq:4.4`, `ankane/pgvector:latest` (or what the pinned AppHost resolves to) |
| B4 | eShop restores and runs | `dotnet restore eShop.slnx` then `aspire run` until the dashboard reports resources healthy | exit 0 on restore; webapp reachable on `http://localhost:5045` *(ours)* |
| B5 | Copilot CLI installed | `copilot --version` | exit 0 |
| B6 | Copilot auth + model | `copilot -p 'Reply with the single word PONG and nothing else.' -s --no-ask-user` | exit 0, output contains `PONG` |
| B7 | Copilot ~/.copilot persists | rebuild container, rerun B6 | still passes without re-login (needs `~/.copilot` on a volume, or `COPILOT_GITHUB_TOKEN`) |
| B8 | Static analysis cached | `codeql version` and `ls $CODEQL_HOME/qlpacks` or `semgrep --version` + local rules dir | exit 0; C# packs present *(only if CodeQL is the chosen tool)* |
| B9 | Coverage tool present | `diff-cover --version` | exit 0 |
| B10 | Playwright browser cached (optional lane) | `ls ~/.cache/ms-playwright \| grep -q ^chromium` | exit 0 |
| B11 | Azure (if the deploy lane is in) | `az login --use-device-code` then `az account show --query id -o tsv` | prints the workshop subscription id *(ours)* |
| B12 | Hosted tracker token (if chosen) | the GitHub / ADO / Jira REST check from section 5 | prints one id/key |
| B13 | Codespaces fallback quota (only if used) | GitHub billing page | ≥ 3 h of 8-core time left (= 24 of the 120 included hours) [X1] |

### In the 10-minute slot (inside the dev container, network on)

| # | Check | Command | Pass |
|---|---|---|---|
| S1 | Auth still valid | `copilot -p 'Reply with the single word PONG and nothing else.' -s --no-ask-user` | exit 0, contains `PONG` |
| S2 | Delegated job with a tool | `copilot -p 'Run git rev-parse --short HEAD and reply with only its output.' -s --no-ask-user --allow-tool='shell(git:*)'` | exit 0, output matches `git rev-parse --short HEAD` |
| S3 | Workshop agents/skills visible | `copilot skill list` (if non-interactive) or `copilot -p 'List the names of the skills available to you.' -s --no-ask-user` | names include `to-spec`, `wayfinder`, `grilling` |
| S4 | MCP config resolved | `copilot mcp list --json` | the chosen tracker server (and `azure` if used) listed, enabled |
| S5 | Tracker reachable through Copilot (hosted tracker only) | `copilot -p 'Using the <tracker> MCP server, return the id of one work item. Reply with the id only.' -s --no-ask-user --allow-tool='<server>' --trust-folder` | exit 0, prints an id/key |
| S6 | App up | `aspire run` (background) then `curl -fsS http://localhost:5045 -o /dev/null` | exit 0 *(ours)* |
| S7 | Azure session (deploy lane) | `az account show --query id -o tsv` | the workshop subscription id |
| S8 | SRE Agent access (operate lane, if used) | open the shared agent at sre.azure.com | participant can chat (has *Standard User* or higher) |

S2 is the one that proves "a delegated job runs". S1–S4 together take well under a minute each; S6 depends on container start time, which the dry run must measure.

## Sources

Copilot CLI
- [C1] Plans for GitHub Copilot — https://docs.github.com/en/copilot/get-started/plans (undated)
- [C2] Authenticating GitHub Copilot CLI — https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/authenticate-copilot-cli (undated)
- [C3] Installing GitHub Copilot CLI — https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/install-copilot-cli (undated)
- [C4] GitHub Copilot CLI command reference — https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-command-reference (undated); running programmatically — https://docs.github.com/en/copilot/how-tos/copilot-cli/automate-copilot-cli/run-cli-programmatically (undated)
- [C5] Creating custom agents for Copilot CLI — https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/create-custom-agents-for-cli (undated)
- [C6] Adding agent skills for Copilot CLI — https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-skills (undated); About agent skills — https://docs.github.com/en/copilot/concepts/customizations/agent-skills (undated)
- [C7] devcontainers/features `copilot-cli` 1.1.4 and `github-cli` 1.1.3 manifests — https://github.com/devcontainers/features/tree/main/src (main, read 2026-12-10)
- [C8] github/copilot-cli release v1.0.124 — https://github.com/github/copilot-cli/releases/tag/v1.0.124 (2026-12-09)
- [C9] Copilot CLI configuration directory reference — https://docs.github.com/en/copilot/reference/copilot-cli-reference/cli-config-dir-reference (undated)
- [C10] Configuring Copilot CLI (trusted directories) — https://docs.github.com/en/copilot/how-tos/copilot-cli/set-up-copilot-cli/configure-copilot-cli (undated)
- [C11] Usage-based billing for individuals — https://docs.github.com/en/copilot/concepts/billing-and-usage/individuals/billing (undated)

Aspire, eShop, Codespaces
- [A1] Aspire dev containers — https://aspire.dev/get-started/dev-containers/ (page shows Aspire 17.0.0, released 2026-11-17)
- [A2] microsoft/aspire-devcontainer `.devcontainer/devcontainer.json` — https://github.com/microsoft/aspire-devcontainer/blob/main/.devcontainer/devcontainer.json (main, read 2026-12-10)
- [A3] microsoft/aspire-devcontainer-feature (feature 3.1.0) — https://github.com/microsoft/aspire-devcontainer-feature (main, read 2026-12-10)
- [X1] GitHub Codespaces billing — https://docs.github.com/en/billing/concepts/product-billing/github-codespaces (undated)
- [E1] dotnet/eShop `global.json`, `Directory.Packages.props` — https://github.com/dotnet/eShop (main @ f75cb1d, 2026-11-30)
- [E2] .NET 11 release metadata — https://builds.dotnet.microsoft.com/dotnet/release-metadata/11.0/releases.json (latest release 2026-12-08)
- [E3] dotnet/eShop `.github/skills/`, `.github/copilot/settings.json`, `src/eShop.AppHost/AppHost.cs` (main @ f75cb1d, 2026-11-30)
- [E4] dotnet/eShop `playwright.config.ts`, `.github/workflows/playwright.yml` (main @ f75cb1d)
- [E5] microsoft/aspire `release/17.0` — `src/Aspire.Hosting.{Redis,RabbitMQ,PostgreSQL}/*ContainerImageTags.cs` (read 2026-12-10)
- [E6] Docker Hub tag API — https://hub.docker.com/v2/repositories/{library/redis,library/rabbitmq,ankane/pgvector}/tags/{tag} (read 2026-12-10)

Azure
- [Z1] devcontainers/features `azure-cli` 1.3.0 — https://github.com/devcontainers/features/tree/main/src/azure-cli (commit 2026-05-28)
- [Z2] Sign in interactively with the Azure CLI; `az login` reference — https://learn.microsoft.com/cli/azure/authenticate-azure-cli-interactively, https://learn.microsoft.com/cli/azure/reference-index (2026-09-01)
- [Z3] Get started with Azure CLI (MFA) — https://learn.microsoft.com/cli/azure/get-started-with-azure-cli (2026-09-01)
- [Z4] Azure/azure-dev devcontainer feature `azd` 0.2.0 — https://github.com/Azure/azure-dev/tree/main/ext/devcontainer/src/azd (commit 2026-01-29); install page https://learn.microsoft.com/azure/developer/azure-developer-cli/install-azd (2026-07-27)
- [Z5] azd reference — https://learn.microsoft.com/azure/developer/azure-developer-cli/reference (2026-11-18); `auth.useAzCliAuth` — https://learn.microsoft.com/azure/developer/azure-developer-cli/use-terraform-for-azd (2026-06-11)
- [Z6] Aspire: deploy to Azure — https://aspire.dev/deployment/azure/ (undated)
- [Z7] AKS quickstart with azd (Codespaces caveat) — https://learn.microsoft.com/azure/aks/learn/quick-kubernetes-deploy-azd (date not captured)
- [Z8] microsoft/mcp `servers/Azure.Mcp.Server/README.md` — https://github.com/microsoft/mcp (commit 2026-12-07); Azure MCP overview — https://learn.microsoft.com/azure/developer/azure-mcp-server/overview (2026-12-07)
- [Z9] microsoft/mcp `docs/Authentication.md` — https://github.com/microsoft/mcp/blob/main/docs/Authentication.md (main, undated)
- [Z10] Azure SRE Agent overview — https://learn.microsoft.com/azure/sre-agent/overview (2026-10-28)
- [Z11] SRE Agent get started with CLI; deploy with IaC — https://learn.microsoft.com/azure/sre-agent/get-started-cli (2026-11-20), …/deploy-iac (2026-05-12)
- [Z12] SRE Agent MCP server — https://learn.microsoft.com/azure/sre-agent/mcp-server (2026-06-08)
- [Z13] SRE Agent supported regions — https://learn.microsoft.com/azure/sre-agent/supported-regions (2026-08-19)
- [Z14] SRE Agent FAQ — https://learn.microsoft.com/azure/sre-agent/faq (2026-06-02)
- [Z15] SRE Agent create and set up — https://learn.microsoft.com/azure/sre-agent/create-and-set-up (2026-11-13)
- [Z16] SRE Agent pricing and billing; evaluate — https://learn.microsoft.com/azure/sre-agent/pricing-billing, …/evaluate (2026-10-28)
- [Z17] SRE Agent user roles — https://learn.microsoft.com/azure/sre-agent/user-roles (2026-11-13)

Trackers and Playwright
- [T1] Adding MCP servers for Copilot CLI — https://docs.github.com/en/copilot/how-tos/copilot-cli/customize-copilot/add-mcp-servers (undated)
- [T2] github/github-mcp-server README and `docs/installation-guides/install-copilot-cli.md` — https://github.com/github/github-mcp-server (README main 2026-12-10; guide 2026-06-26)
- [T3] gh environment — https://cli.github.com/manual/gh_help_environment (undated)
- [T4] REST API: issues (fine-grained permissions) — https://docs.github.com/en/rest/issues/issues (API version 2026-03-10)
- [T5] microsoft/azure-devops-mcp README and `docs/GETTINGSTARTED.md` — https://github.com/microsoft/azure-devops-mcp (commit 2026-10-19)
- [T6] Remote Azure DevOps MCP server — https://learn.microsoft.com/azure/devops/mcp-server/remote-mcp-server (undated)
- [T7] Use personal access tokens — https://learn.microsoft.com/azure/devops/organizations/accounts/use-personal-access-tokens-to-authenticate (undated)
- [T8] az devops sign in with PAT; WIQL REST — https://learn.microsoft.com/azure/devops/cli/log-in-via-pat, https://learn.microsoft.com/rest/api/azure/devops/wit/wiql/query-by-wiql (7.1, undated)
- [T9] Get started with the Atlassian remote MCP server — https://support.atlassian.com/atlassian-ai-gateway/docs/get-started-with-the-atlassian-remote-mcp-server/ (modified 2026-12-08)
- [T10] Configure authentication via API token — https://support.atlassian.com/atlassian-ai-gateway/docs/configure-authentication-via-api-token/ (modified 2026-11-25)
- [T11] Jira REST v3 issue search — https://developer.atlassian.com/cloud/jira/platform/rest/v3/api-group-issue-search/ (undated)
- [T12] acli install (Linux) and `jira workitem search` — https://developer.atlassian.com/cloud/acli/guides/install-linux/ (2025-05-23)
- [T13] microsoft/playwright-mcp README — https://github.com/microsoft/playwright-mcp (commit 2026-12-09)
- [T14] Playwright MCP getting started — https://playwright.dev/docs/getting-started-mcp (undated)
- [T15] microsoft/playwright-mcp issue #1515 (Chrome on linux/arm64) — https://github.com/microsoft/playwright-mcp/issues/1515 (closed 2026-04-05)
- [T16] Playwright browsers — https://playwright.dev/docs/browsers (undated)
- [T17] Playwright Docker — https://playwright.dev/docs/docker (undated)

Static analysis and coverage
- [Q1] github/codeql-action releases, codeql-bundle-v2.27.6 — https://github.com/github/codeql-action/releases (2026-11-24)
- [Q2] containers.dev features index — https://containers.dev/features (undated)
- [Q3] Changelog: CodeQL can analyze Java and C# without a build (GA) — https://github.blog/changelog/2024-08-28-codeql-code-scanning-can-analyze-java-and-c-codebases-without-needing-a-build-ga (2024-08-28)
- [Q4] CodeQL for compiled languages — https://docs.github.com/en/code-security/code-scanning/creating-an-advanced-setup-for-code-scanning/codeql-code-scanning-for-compiled-languages (undated)
- [Q5] Build options for compiled languages — https://docs.github.com/en/code-security/reference/code-scanning/codeql/codeql-build-options-and-steps-for-compiled-languages (undated)
- [Q6] CodeQL supported languages and frameworks — https://codeql.github.com/docs/codeql-overview/supported-languages-and-frameworks/ (undated)
- [Q7] Preparing your code for CodeQL analysis — https://docs.github.com/en/code-security/codeql-cli/getting-started-with-the-codeql-cli/preparing-your-code-for-codeql-analysis (undated)
- [Q8] Analyzing your code with CodeQL queries — https://docs.github.com/en/code-security/codeql-cli/getting-started-with-the-codeql-cli/analyzing-your-code-with-codeql-queries (undated)
- [Q9] Recommended hardware resources for running CodeQL — https://docs.github.com/en/code-security/code-scanning/creating-an-advanced-setup-for-code-scanning/recommended-hardware-resources-for-running-codeql (undated)
- [Q10] GitHub CodeQL Terms and Conditions — https://github.com/github/codeql-cli-binaries/blob/main/LICENSE.md (last commit 2026-02-02)
- [Q11] semgrep/semgrep README; PyPI semgrep 1.189.0 — https://github.com/semgrep/semgrep, https://pypi.org/project/semgrep/ (2026-12-09)
- [Q12] Semgrep metrics; `--config auto` guard in `cli/src/semgrep/commands/scan.py` — https://semgrep.dev/docs/metrics (undated)
- [Q13] Semgrep licensing; supported languages — https://semgrep.dev/docs/licensing, https://semgrep.dev/docs/supported-languages (undated)
- [Q14] gitleaks README and v8.30.1 release — https://github.com/gitleaks/gitleaks (2026-03-21)
- [Q15] osv-scanner installation; supported lockfiles — https://google.github.io/osv-scanner/installation/, https://google.github.io/osv-scanner/supported-languages-and-lockfiles/ (undated); v2.7.1 release (2026-11-09)
- [Q16] osv-scanner `internal/scalibrplugin/presets.go`; osv-scalibr `nugetcpm.go` — https://github.com/google/osv-scanner, https://github.com/google/osv-scalibr (main, read 2026-12-10)
- [Q17] `dotnet package list` — https://learn.microsoft.com/dotnet/core/tools/dotnet-package-list (updated 2025-12-17)
- [V1] Microsoft.Testing.Platform code coverage — https://learn.microsoft.com/dotnet/core/testing/microsoft-testing-platform-code-coverage (updated 2026-11-06)
- [V2] MSTest SDK — https://learn.microsoft.com/dotnet/core/testing/unit-testing-mstest-sdk (updated 2026-11-19)
- [V3] coverlet README (coverlet.MTP), v10.1.1 — https://github.com/coverlet-coverage/coverlet (2026-11-15)
- [V4] ReportGenerator README, v5.6.3 — https://github.com/danielpalme/ReportGenerator (2026-12-05)
- [V5] diff_cover README and `diff_cover/git_diff.py`, v12.0.0 — https://github.com/Bachmann1234/diff_cover (2026-12-04)
- [V6] NuGet.org search for diff-coverage tools — https://www.nuget.org/packages?q=diff+coverage (read 2026-12-10)
