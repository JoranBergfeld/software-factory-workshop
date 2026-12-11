# Deployment

This is the lab guide for the Deployment activity of the [Deploy lane](../README.md). You edit one file in the shop, ask the running site for the result and get the old response. Then you build one command that makes the change live and proves it. The old response before and the new response after are the evidence.

Go to the [lab](#lab) and work through its steps in order; the sections before it explain what the lab builds and what the checkpoint gives you. You can work in bash or in PowerShell 7. Each step that runs a script shows the bash command first and the PowerShell command after it.

## What this activity owns

Deployment puts an accepted revision into its target environment so it can be verified and released. In this lab the target is the shop served by `node app/serve.mjs` at `http://localhost:5045/`, and the revision is your edit to `app/js/checkout.js`.

Deployment owns the gap between changing code and serving it. A change that is merged, or saved in an editor, is not deployed until the running service returns what the change says it should. The deploy command you build checks that: it exits 0 only when the live endpoint returns the new response.

## State labels

Deployment starts on `ready-for-deploy`, which Review sets on merge. When a deployment cannot go on, for example because the service does not become ready, it sets `escalate to human`.

This lab uses no ticket and sets no label. It needs only the running service and the file edit.

## What the checkpoint provides

The checkpoint is the shop in `app/`.

`node app/serve.mjs` copies `app/` into `.shop-publish` and serves that copy at `http://localhost:5045/`. Saving `app/js/checkout.js` does not change the running site. `node app/publish.mjs` refreshes the copy. That is the deploy step. There is no compile step.

`POST /api/orders/draft` on that server prices the basket in the request and stores nothing. It exists only while `serve.mjs` is running. Opening `app/index.html` from disk does not provide it. The route listens on `http://localhost:5045`.

The checkpoint also provides:

| Path | What it is |
| --- | --- |
| `samples/deploy-checkout.sh`, `samples/deploy-checkout.ps1` | A working deploy command, in bash and in PowerShell. Compare yours with it, or use it if you run out of time. |
| `tests/deploy-command-test.sh` | Tests of the sample's exit codes, with stand-ins for the publish command and `curl`. They run against both versions in CI. |

For the optional Azure walkthrough in the [lane README](../README.md#azure-walkthrough), it also provides:

| Path | What it is |
| --- | --- |
| `samples/deploy-revision.sh`, `samples/deploy-revision.ps1` | A local stand-in for a rollout. The optional cloud host is Azure Static Web Apps Free, which uploads `app/` with no image and no traffic split. The script is what the recorded runs exercise. |
| `seed/1-free-delivery-note.md`, `seed/free-delivery-note.patch` | A work ticket and its accepted change, the same edit as this lab's step 3. Its revision is healthy. |
| `seed/2-delivery-estimate.md`, `seed/delivery-estimate.patch` | A work ticket and its accepted change, which throws on every draft order. Its revision starts and fails the checkout probe. |
| `tests/deploy-revision-test.sh` | Tests of both versions of the starter deployment script, with stand-ins for `az` and `dotnet`. |

## Maturity steps

Deployment describes its curve in its own words.

### Baseline: a developer runs the command

The developer runs the deploy command and checks the response it prints. In the Azure walkthrough, the developer runs the starter deployment script and checks the revision it created. The agent helps write the command and does not run it. The next step needs evidence that the agent reliably picks the accepted revision and the intended target. This lab builds the baseline.

### Agent execution on request

A developer asks the agent to deploy, and the agent runs the command and reports its result line and exit code. The developer still decides when to deploy. The next step needs supervised evidence that a retry is safe and that every failure escalates instead of being retried until it passes.

### Automatic deployment for an eligible class

`ready-for-deploy` on a ticket of an eligible class starts the deployment with no human. A failed or stale deployment sets `escalate to human`. A human grants this for one class of work at a time, and an escaped failure takes it away.

## Lab

1. Start the shop from the repository root:

   ```bash
   node app/serve.mjs
   ```

   You should see `shop http://127.0.0.1:5045/`. Leave that process running. The address you ask is `http://localhost:5045/`.

2. Ask the checkout route to price one basket item:

   ```bash
   curl -s -X POST 'http://localhost:5045/api/orders/draft?api-version=1.0' \
     -H 'Content-Type: application/json' \
     -d '{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'
   ```

   ```powershell
   curl -s -X POST 'http://localhost:5045/api/orders/draft?api-version=1.0' `
     -H 'Content-Type: application/json' `
     -d '{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'
   ```

   You see a priced order with `"total":10` and no `note`. The server prices the mug in the request. The product name in the catalog is not required for this route.

3. Edit `app/js/checkout.js`. In the object `draftOrder` returns, add this field next to `revision`:

   ```javascript
   note: "Free delivery on this order",
   ```

   Save the file. The server does not restart.

4. Run the `curl` command from step 2 again. You see the same old response, with no `note`. The file is changed and the site is not.

5. With Copilot, build one repeatable command that makes the change live and proves it. It must:

   - publish the snapshot (`node app/publish.mjs` refreshes the copy `serve.mjs` is serving);
   - wait until `http://localhost:5045/health` answers 200, and fail if that takes longer than a limit;
   - ask the checkout route again and fail if the response does not contain the text you expect;
   - exit 0 only when the route returns the new response;
   - try again when the response is stale or the site is not ready, as many times as Deploy's retry limit allows. `bash workshop/escalation/limit.sh deploy` prints it, and `pwsh workshop/escalation/limit.ps1 deploy` in PowerShell. It is 1 in [limits.yml](../../escalation/limits.yml).

   Ask Copilot for a Bash or a PowerShell script and tell it the exit codes you want. Put it in `workshop/deploy/deployment/` under a name of your choice. When it is done, read `samples/deploy-checkout.sh` or `samples/deploy-checkout.ps1` and compare.

6. Make your command fail on purpose. Run it with an expected text the edit does not produce, or run the sample:

   ```bash
   bash workshop/deploy/deployment/samples/deploy-checkout.sh --expect '"note":"Next-day delivery"'
   ```

   ```powershell
   pwsh workshop/deploy/deployment/samples/deploy-checkout.ps1 --expect '"note":"Next-day delivery"'
   ```

   The sample publishes twice: a line starting `retrying (1 of 1)` follows the first stale response, because Deploy's retry limit is 1. The last line starts with `STALE` and shows the response the route gave. `echo $?` in bash, or `$LASTEXITCODE` in PowerShell, prints 1.

7. Run your command with the text the edit does produce. With the sample:

   ```bash
   bash workshop/deploy/deployment/samples/deploy-checkout.sh --expect '"note":"Free delivery on this order"'
   ```

   ```powershell
   pwsh workshop/deploy/deployment/samples/deploy-checkout.ps1 --expect '"note":"Free delivery on this order"'
   ```

   The first line, `before:`, is the response the service gave before the command ran. The last line starts with `DEPLOYED` and shows the new response, with `"note":"Free delivery on this order"`. `echo $?` or `$LASTEXITCODE` prints 0. The first and last lines are the evidence for this lab.

## Extra work

- Stop the shop and run the sample with `--timeout 5`. It exits 3 and prints `NOT READY`, after one `retrying` line. Start the shop again and deploy.
- Point the publish step at a command that exits 1. The sample ends with `NOT DEPLOYED` and exits 2, and the site keeps serving the last snapshot. It does not retry a failed publish.
- Run the tests of the sample with `bash workshop/deploy/deployment/tests/deploy-command-test.sh`, and write the same tests for your own command. The tests are bash scripts. `WORKSHOP_SHELL=pwsh bash workshop/deploy/deployment/tests/deploy-command-test.sh` runs them against the PowerShell version.
- Turn the command into a Copilot custom agent or skill that runs it on request and reports the result line. That is the second maturity step. Decide what the agent must do when the command exits non-zero.

## Optional

- Run `node app/serve.mjs` with `SHOP_SNAPSHOT=0`. Repeat steps 2 to 4. The edit is visible without the deploy command, because the process serves `app/` itself. Stop it and start again without that variable.
- With the Azure lane on, the optional host is a Static Web App on the Free plan. The workflow uploads `app/` and the pull-request preview must pass the two-product smoke before a merge to `main`. See [workshop/azure/](../../azure/README.md).
