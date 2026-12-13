# Instructor guide

Download **shop-workshop** under **Artifacts** in a [successful workshop run](https://github.com/JoranBergfeld/software-factory-workshop/actions/workflows/workshop-tests.yml). Give everyone a copy before class. They can open START.txt and the four shops offline. To make the ZIP yourself, see [Generate the exercise](../MAINTAINERS.md#generate-the-exercise).

## Where to pause

- Before opening the preview, ask how to test equal prices. The starter has no price ties. The [unit test](tests/recorded/price.patch) supplies its own pair.
- After the first checkout succeeds, ask whether one product is enough to approve a release. Add the boots.
- After recovery, try two pairs of goggles. Both go on one basket line. The [fault](../operate/revisions/checkout-3.js) only fires when the basket has more than one line.

## Optional live agents on GitHub

Use a dedicated private copy with trusted contributors and a `main` branch. These templates can push and merge. Keep them out of the workshop repository's active workflows.

1. Enable Actions, issues and merge commits. Sign in with GitHub CLI in the demo copy. Set `COPILOT_TOKEN` for Copilot CLI only. Set a separate `FACTORY_TOKEN` with demo repository contents, issues, pull requests and commit statuses write access. Its events start subsequent workflows.
2. Run `bash workshop/demo/labels.sh` and `bash workshop/demo/install.sh` from Git Bash or Bash 5. Inspect and commit the installed agents, skills, checks and seven workflows to the demo's main branch. Review the [policy grants](policy) with the owner. Keep policies and secrets under human control.
3. Submit the prepared issue. Watch its labels, linked candidate PR and the Deploy run. Build and Review use the real model. Review uses CodeQL for JavaScript. The local rehearsal checks the exact recorded patch and search escaping instead.

```bash
gh issue create --label needs-triage --title "$(cat workshop/demo/issue/title.txt)" --body-file workshop/demo/issue/body.md
```

4. In Actions, run **Inject checkout fault and recover** on main with the successful Deploy run ID. It downloads `verified-shop` into a disposable directory. Compare screenshots in the incident artifact and follow the prevention link back to Intake.

If a check stops the run, read the ticket before [resuming](../escalation/README.md). Use a fresh demo copy for another group.

## Optional Azure Static Web Apps Free

Use an existing app with PR previews enabled. Remove any generated production workflow. Set the repository variable `FACTORY_MODE` to `azure` and the Actions secret `SWA_TOKEN` to the deployment token. The default mode is local.

```text
PR head → SWA preview → verify files + checkout → preview artifact
                                                       ↓
accepted head + merged shop → compare → publish artifact → verify production
```

Missing credentials or evidence block publication. Fault injection only changes the downloaded copy. The hosted workflows and live Azure deployment have not been exercised here.
