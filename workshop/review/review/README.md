# Review a candidate

## Lab

### Part 1: Compare the policies

[checks/merge-policy.yml](checks/merge-policy.yml) starts empty. Compare [samples/merge-policy.yml](samples/merge-policy.yml) with the [demo grant](../../demo/policy/merge-policy.yml). The successful handoff is `ready-for-review -> ready-for-deploy`.

### Part 2: Predict the checks

| Patch | Expected evidence |
| --- | --- |
| [Price helper](seed/clean-change.patch) | Both directions tested |
| [Name helper](seed/uncovered-change.patch) | `coverage: failed` |
| [Unescaped search](seed/vulnerable-change.patch) | `security: failed` |

Only people edit `workshop/review/coverage.yml`. The [checks exercise](tests/checks-test.sh) uses recorded scanner results.

### Part 3: Read findings

Compare [unsafe search](tests/recorded/vulnerable-change.json) with [malformed output](tests/recorded/malformed-no-blocking.json). The first reports `1 blocking`. The second must `escalate to human (the review findings do not match the schema)`.

### Part 4: Install in a disposable copy

The [instructor installer](../../demo/install.sh) copies these files. To install just the review pair in Bash, run from the root.

```bash
mkdir -p .github/agents .github/instructions
cp workshop/review/review/samples/candidate-review.agent.md .github/agents/candidate-review.agent.md
cp workshop/review/review/samples/review.instructions.md .github/instructions/review.instructions.md
```

## Optional

Find checkout in `workshop/review/review/checks/risk-paths.txt`. A candidate cannot lower its own risk because the assessment reads the base commit. The demo runs the sample directly. For a separate copy in checks use Bash.

```bash
cp workshop/review/review/samples/assess-risk.sh workshop/review/review/samples/assess-risk.ps1 workshop/review/review/checks/
```

Compare [GitHub](hosted-github.md) and [Azure Repos](hosted-azure-repos.md).
