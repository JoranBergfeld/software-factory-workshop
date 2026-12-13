# Follow one change

The agent proposes a change. People define what it may touch and when it may proceed. Each check leaves evidence on a ticket or in a release folder.

## Set up once

Use a fresh Git clone, Node.js 24, Python with pipx, jq and Bash 5. Run commands from the repository root.

| Platform | Terminal | Tools |
| --- | --- | --- |
| macOS | Terminal | With Homebrew, run `brew install git node@24 bash coreutils jq pipx`. Put Homebrew's Bash, coreutils and Node on PATH with `export PATH="$(brew --prefix coreutils)/libexec/gnubin:$(brew --prefix)/bin:$(brew --prefix node@24)/bin:$PATH"`. |
| Windows | Git Bash from Git for Windows | Install Node.js 24, Python, pipx and jq. Use a short checkout path such as `C:\work\shop`. Install Python packages with pipx on PATH. Open a new Git Bash after installation. |

```bash
pipx install diff-cover==12.0.0
pipx ensurepath
```

Reopen the terminal if PATH changed. Confirm `bash --version` reports 5 and `diff-cover --version` reports 12.0.0.

```bash
npm ci
npx playwright install chromium
npm test
npm run test:e2e
```

The tests exercise the starting shop over HTTP and from disk. Keep port 5045 free.

## 1. Submit the price-sort request

Read the [request](demo/issue/body.md), then run the rehearsal. It uses [recorded agent responses](demo/tests/recorded) and runs the checks on a real candidate in an isolated Git repository.

```bash
bash workshop/demo/rehearse.sh
```

Open `.factory/production/index.html`. Choose descending prices and reload. The tent should stay first. Compare the ticket in `.factory/tickets/` with the handoffs below.

| Lane | What decides the next move? | Evidence |
| --- | --- | --- |
| [Intake](intake/README.md) | Is the request clear and how big is it? | Feature, medium |
| [Specification](specification/README.md) | Can someone verify every criterion? | Five checks and a critique |
| [Build](build/README.md) | Did the agent stay in scope and add tests? | Candidate commit |
| Test | Does that commit work? | Node and Chromium results |
| [Review](review/README.md) | Do findings, coverage, security and risk allow a merge? | Decision for that commit |
| [Deploy](deploy/README.md) | Does the preview match the merge and pass checkout? | Two screenshots and a verified snapshot |

## 2. Inject a checkout fault

```bash
node workshop/operate/incident.mjs
```

Compare `.factory/fault.png` and `.factory/recovery.png`. Reload the shop. The sort control remains and checkout works again. [Operate](operate/README.md) links the incident to one new ticket marked `needs-triage`.

Run the same command again. The ticket numbers should stay the same. To start over, rename the generated `.factory` folder before submitting another request.

## Explore a decision

Which check should catch the checkout failure earlier? Follow the [Review exercises](review/review/README.md) or inspect the [escalation rules](escalation/README.md). For live agents see the [instructor runbook](demo/README.md).
