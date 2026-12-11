# Deployment

This is the lab guide for the Deployment activity of the [Deploy lane](../README.md). You edit one file in eShop, ask the running service for the result and get the old response. Then you build one command that makes the change live and proves it. The old response before and the new response after are the evidence.

Go to the [lab](#lab) and work through its steps in order; the sections before it explain what the lab builds and what the checkpoint gives you. You can work in bash or in PowerShell 7. Each step that runs a script shows the bash command first and the PowerShell command after it.

## What this activity owns

Deployment puts an accepted revision into its target environment so it can be verified and released. In this lab the target is the Ordering API running in your local AppHost, and the revision is your edit to one file.

Deployment owns the gap between changing code and serving it. A change that is merged, or saved in an editor, is not deployed until the running service returns what the change says it should. The deploy command you build checks that: it exits 0 only when the live endpoint returns the new response.

## State labels

Deployment starts on `ready-for-deploy`, which Review sets on merge. When a deployment cannot go on, for example because the service does not become ready, it sets `escalate to human`.

This lab uses no ticket and sets no label. It needs only the running service and the file edit.

## What the checkpoint provides

The checkpoint is the eShop snapshot with these settings for this lab.

Hot reload is off. Aspire's watch mode would restart a C# project when its source changes, so an edit would reach the running service without any deploy step. The checkpoint turns it off in the project's own Aspire configuration, `aspire.config.json` at the repository root:

```json
"features": {
  "defaultWatchEnabled": false
}
```

Project settings override global ones, so this holds even if `aspire config set features.defaultWatchEnabled true --global` was run on your machine. `aspire config get features.defaultWatchEnabled` prints the value in force. Start eShop with `aspire start` from a terminal. An editor that runs the AppHost under its debugger brings its own hot reload, which this setting does not control.

The checkout endpoint answers without a sign-in. The Ordering API requires a signed-in user on every endpoint. The checkpoint marks one of them, `POST /api/orders/draft`, with `AllowAnonymous()` in `src/Ordering.API/Apis/OrdersApi.cs`, so `curl` can ask it. The endpoint prices the basket items in the request and stores nothing. The Ordering API listens on `http://localhost:5224`.

The checkpoint also provides:

| Path | What it is |
| --- | --- |
| `samples/deploy-checkout.sh`, `samples/deploy-checkout.ps1` | A working deploy command, in bash and in PowerShell. Compare yours with it, or use it if you run out of time. |
| `tests/deploy-command-test.sh` | Tests of the sample's exit codes, with stand-ins for `aspire` and `curl`. They run against both versions in CI inside the dev container. |

For the optional Azure walkthrough in the [lane README](../README.md#azure-walkthrough), it also provides:

| Path | What it is |
| --- | --- |
| `samples/deploy-revision.sh`, `samples/deploy-revision.ps1` | The starter deployment script, in bash and in PowerShell. `deploy` builds the Ordering API from the committed code with a prepared change applied, pushes the image to the environment's registry and creates a revision with no traffic. `traffic` shares the traffic between that revision and the one that served before it. `rollback` gives the one before all the traffic and deactivates the new one. Every change goes through the Azure CLI. Use it as it is. |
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

1. Start eShop from the repository root and wait for the Ordering API:

   ```bash
   aspire start
   aspire wait ordering-api
   ```

   `aspire start` prints the address of the Aspire dashboard. The dashboard lists `ordering-api` as running and healthy.

2. Ask the checkout endpoint to price one basket item:

   ```bash
   curl -s -X POST 'http://localhost:5224/api/orders/draft?api-version=1.0' \
     -H 'Content-Type: application/json' \
     -d '{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'
   ```

   ```powershell
   curl -s -X POST 'http://localhost:5224/api/orders/draft?api-version=1.0' `
     -H 'Content-Type: application/json' `
     -d '{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'
   ```

   You see the old response:

   ```json
   {"orderItems":[{"productId":1,"productName":"Workshop mug","unitPrice":10,"discount":0,"units":1,"pictureUrl":""}],"total":10}
   ```

3. Edit `src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs`. In the `OrderDraftDTO` record, add this line under `Total`:

   ```csharp
   public string Note { get; init; } = "Free delivery on this order";
   ```

   Save the file. The Aspire dashboard shows no restart of `ordering-api`.

4. Run the `curl` command from step 2 again. You see the same old response, with no `note`. The file is changed and the service is not.

5. With Copilot, build one repeatable command that makes the change live and proves it. It must:

   - rebuild and restart the Ordering API inside the running AppHost (`aspire resource ordering-api rebuild` does both);
   - wait until `http://localhost:5224/health` answers 200, and fail if that takes longer than a limit;
   - ask the checkout endpoint again and fail if the response does not contain the text you expect;
   - exit 0 only when the endpoint returns the new response;
   - try again when the response is stale or the service is not ready, as many times as Deploy's retry limit allows. `bash workshop/escalation/limit.sh deploy` prints it, and `pwsh workshop/escalation/limit.ps1 deploy` in PowerShell. It is 1 in [limits.yml](../../escalation/limits.yml).

   Ask Copilot for a Bash or a PowerShell script and tell it the exit codes you want. Put it in `workshop/deploy/deployment/` under a name of your choice. When it is done, read `samples/deploy-checkout.sh` or `samples/deploy-checkout.ps1` and compare.

6. Make your command fail on purpose. Run it with an expected text the edit does not produce, or run the sample:

   ```bash
   bash workshop/deploy/deployment/samples/deploy-checkout.sh --expect '"note":"Next-day delivery"'
   ```

   ```powershell
   pwsh workshop/deploy/deployment/samples/deploy-checkout.ps1 --expect '"note":"Next-day delivery"'
   ```

   The sample rebuilds twice: a line starting `retrying (1 of 1)` follows the first stale response, because Deploy's retry limit is 1. The last line starts with `STALE` and shows the response the endpoint gave. `echo $?` in bash, or `$LASTEXITCODE` in PowerShell, prints 1.

7. Run your command with the text the edit does produce. With the sample:

   ```bash
   bash workshop/deploy/deployment/samples/deploy-checkout.sh --expect '"note":"Free delivery on this order"'
   ```

   ```powershell
   pwsh workshop/deploy/deployment/samples/deploy-checkout.ps1 --expect '"note":"Free delivery on this order"'
   ```

   The first line, `before:`, is the response the service gave before the command ran. The last line starts with `DEPLOYED` and shows the new response, with `"note":"Free delivery on this order"`. `echo $?` or `$LASTEXITCODE` prints 0. The first and last lines are the evidence for this lab.

## Extra work

- Make the readiness check fail. Add `throw new InvalidOperationException("broken on purpose");` as the first line of `src/Ordering.API/Program.cs` and run the command with `--timeout 30`. It exits non-zero and prints no `DEPLOYED` line: `NOT READY` (exit 3), after one `retrying` line, when the rebuild returns and the health endpoint never answers 200, `NOT DEPLOYED` (exit 2) when the rebuild itself reports the failed start. Remove the line and deploy again.
- Make the build fail with a syntax error in the edited file. The sample ends with `NOT DEPLOYED`, exits 2, and the service keeps serving the last good build. It does not retry a failed build, because a second build of the same code fails the same way.
- Run the tests of the sample with `bash workshop/deploy/deployment/tests/deploy-command-test.sh`, and write the same tests for your own command. The tests are bash scripts. `WORKSHOP_SHELL=pwsh bash workshop/deploy/deployment/tests/deploy-command-test.sh` runs them against the PowerShell version.
- Turn the command into a Copilot custom agent or skill that runs it on request and reports the result line. That is the second maturity step. Decide what the agent must do when the command exits non-zero.

## Optional

- Turn watch mode on with `aspire config set features.defaultWatchEnabled true`, restart eShop with `aspire start`, and repeat steps 2 to 4. The edit now reaches the service without the deploy command. Set it back to `false` afterwards.
- With the Azure lane on and the environment from [workshop/azure/](../../azure/README.md) provisioned, the [Azure walkthrough](../README.md#azure-walkthrough) deploys a prepared revision to Azure Container Apps with `samples/deploy-revision.sh` or `samples/deploy-revision.ps1` and builds a rollout command for rollout verification and release control.
