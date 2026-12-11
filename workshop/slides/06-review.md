# Review

Review owns one outcome: a decision to merge the change or return it to Build.

::: notes
Review starts on ready-for-review. A merge sets ready-for-deploy. A rejection sets ready-for-build again, with the findings attached.
:::

## Review activities

One activity, review. `ready-for-review` starts two things at once.

| Half | What runs |
| --- | --- |
| Deterministic | The tests, 100% diff coverage and a security scan, through a local checks runner |
| Probabilistic | A review agent, with quality and security as dimensions of its instructions |

::: notes
100% diff coverage means every changed or added line is exercised by a test. The threshold lives in configuration a human owns, so the agent cannot edit it to pass.

Locally the checks runner stands in for a hosted CI run. CodeQL CLI is the scanner. Its licence allows it on eShop, but not on your private code without GHAS. Semgrep, gitleaks and osv-scanner are licence-free alternatives.
:::

## The merge policy

A change merges when:

1. every required check is green,
2. the review has no blocking findings, and
3. a human approves or, for a graduated category, the risk of the diff is within policy.

No review, approval or policy can merge a change with a failed required check. After a configurable number of rounds back to Build, the work escalates.

::: notes
Trust the deterministic layer before you trust any agent judgement. That is why a failed required check cannot be bypassed by anyone, including a human approver.

The round limit stops Build and Review from looping forever.

Review does not route review depth by risk. The risk of the diff matters only as the key for auto-merge.
:::

## Review maturity steps

| Maturity step | Review |
| --- | --- |
| 0 Baseline | A human reviews the PR |
| 1 Decoration | The developer self-reviews with an agent before opening the PR, and a human still reviews |
| 2 Augmentation | An agent reviews every PR, and a human reads the findings and approves |
| 3 Graduation | A human-owned policy merges a graduated category without human approval |

::: notes
Decoration has no exercise of its own. You do it in the lab when you run your own review agent before you set ready-for-review.
:::

## Review progression criteria

| Maturity step | Evidence that moves it |
| --- | --- |
| 0 Baseline | Up to decoration when the developer acts on agent findings and does not dismiss them as noise |
| 1 Decoration | Up to augmentation when the agent already catches the findings human reviewers raise |
| 2 Augmentation | Up to graduation when the override rate is low and few problems escape for a given risk |
| 3 Graduation | Down again when a problem escapes in the category: a revert or an incident |

::: notes
Graduation in Review can be lost. One escaped problem in a graduated category sends it back to human approval. That is the evidence loop running in both directions.
:::

## In the Review lab

The checkpoint provides a checks runner that starts on `ready-for-review` with the tests wired in, an empty merge policy, and three seeded changes.

1. Add the diff-coverage check and the security scan to the runner.
2. Author the review agent and shared review instructions, with structured findings.
3. Write the merge policy.
4. Play the trigger on the three changes.

| Seeded change | What your machinery should do |
| --- | --- |
| A clean change | Merges |
| A change with uncovered lines | Fails diff coverage and returns to Build |
| A planted vulnerability in Catalog | The scan, the agent or both catch it |

::: notes
The same instruction files steer every Copilot surface, so the review agent behaves the same in the CLI and in the editor.

Optional on a GitHub-hosted repository: run the same loop with Copilot Code Review, Actions and GHAS. On Azure Repos, Copilot Code Review through a branch policy.
:::

## Not built in the Review lab

- Graduation. The optional exercise adds a risk assessment with a risk-path floor and an auto-merge policy for one category.
- Changes to risk paths (auth, payments, migrations) always count as high risk and never auto-merge.
- Routing review depth by risk is out of scope.

::: notes
If someone does the optional exercise, check that their policy keeps the risk-path floor. A change to an auth path should never merge on policy alone, whatever the agent says about it.
:::
