# Check the workshop

Use the [participant setup](README.md) plus PowerShell 7. Start in a clean worktree. The workshop tests use temporary trackers and Git repositories.

```bash
bash workshop/run-tests.sh
bash docs/tests/docs-test.sh
node --test workshop/demo/tests/release.test.mjs
```

Use `bash workshop/run-tests.sh bash` or `bash workshop/run-tests.sh pwsh` for one shell. The test driver needs Bash in both cases. Run the [two local triggers](README.md) after changing the shop or a handoff. The price patch must apply to the unmodified starter.

Only people edit [grants](demo/policy), [risk paths](review/review/checks/risk-paths.txt), [coverage](review/coverage.yml) and [retry limits](escalation/limits.yml).

## Bash drivers

| Script | Why |
| --- | --- |
| `workshop/run-tests.sh` | Runs both shells |
| `workshop/test-helpers.sh` | Sourced by the Bash test driver |
| `.devcontainer/check-tools.sh` | Linux image check |
