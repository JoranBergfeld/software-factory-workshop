# Run the workshop automation

Participants can use the [browser exercise](README.md) offline. To produce another ZIP, run **Workshop tests** in GitHub Actions or follow the steps below in a fresh clone.

## Local setup for maintainers

Run commands from the repository root with Git, Bash 5, jq, Node.js 24 and diff-cover 12.0.0 on PATH. The shell test suite also needs PowerShell 7.

| Platform | Setup |
| --- | --- |
| macOS | With Homebrew, run `brew install git node@24 bash coreutils jq pipx`. Set `export PATH="$(brew --prefix coreutils)/libexec/gnubin:$(brew --prefix)/bin:$(brew --prefix node@24)/bin:$PATH"`. |
| Windows | Use Git Bash from Git for Windows. Install Node.js 24, jq, Python and pipx. Use a short path such as `C:\work\shop`. |

```bash
pipx install diff-cover==12.0.0
pipx ensurepath
```

Reopen the terminal if PATH changed. Check `diff-cover --version` and `bash --version`. Keep port 5045 free.

```bash
npm ci
npx playwright install chromium
npm test
npm run test:e2e
```

## Generate the exercise

```bash
bash workshop/demo/rehearse.sh
node workshop/operate/incident.mjs
node workshop/demo/pack.mjs
```

The first command applies the recorded price-sort patch in a disposable clone, runs Review and verifies the release. The second injects the faulty checkout, restores the release and files a prevention ticket. Run it twice to check that the ticket numbers stay the same.

The last command checks all four shops from disk. Zip the contents of `.factory/shop-workshop/` for participants. Rename `.factory` before starting a fresh run.

## Check the scripts and links

```bash
bash workshop/run-tests.sh
bash docs/tests/docs-test.sh
node --test workshop/demo/tests/release.test.mjs
```

Use `bash workshop/run-tests.sh bash` or `bash workshop/run-tests.sh pwsh` for one shell. The test driver needs Bash in both cases.

Only people edit [grants](demo/policy), [risk paths](review/review/checks/risk-paths.txt), [coverage](review/coverage.yml) and [retry limits](escalation/limits.yml).

## Bash drivers

| Script | Why |
| --- | --- |
| `workshop/run-tests.sh` | Runs both shells |
| `workshop/test-helpers.sh` | Sourced by the Bash test driver |
| `.devcontainer/check-tools.sh` | Linux image check |
