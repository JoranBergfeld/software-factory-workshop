# Azure provisioning

This folder sets up the optional Azure environment for the Deploy and Operate walkthroughs. You bring your own Azure subscription and run one command before the workshop day and one after it. No lab time goes to provisioning, and you can skip this folder entirely: see [Without Azure](#without-azure).

To work through it:

1. Read [Before you start](#before-you-start) and sign in with `az login`.
2. Run the provisioning command in [Provision](#provision), at least an hour before the workshop.
3. Run the checks in [Check the environment](#check-the-environment).
4. After the workshop, run the command in [Tear down](#tear-down).

Every command is shown twice: first for bash, then for PowerShell 7. Both versions take the same options and print the same lines. The words used here are defined in the [glossary](../../GLOSSARY.md).

When provisioning has finished, the environment has a Static Web App named `shop` on the Free plan. The GitHub workflow [`.github/workflows/azure-static-web-apps.yml`](../../.github/workflows/azure-static-web-apps.yml) uploads the files in `app/` with `skip_app_build: true`. A pull request gets a preview environment. Free includes three of those, and it does not split traffic by percentage. The smoke job runs the two-product checkout against the preview URL. Require that job before merging to `main`: the merge is what updates production.

Set the repository secret `AZURE_STATIC_WEB_APPS_API_TOKEN` to the app's deployment token:

```bash
az staticwebapp secrets list --name shop --resource-group rg-software-factory-workshop --query properties.apiKey --output tsv
```

The same smoke check runs locally. `SHOP_URL` is `http://localhost:5045` or the preview URL. A faulty revision blanks checkout for two products. Redeploying the known-good files and running the check again is the recovery. The static host has no `/api/orders/draft` route.

## Without Azure

You need none of this. Without Azure you do the local Deployment lab and follow the guided checkpoints in the Deploy and Operate lanes in place of the Azure walkthroughs. The Operate lab then uses captured telemetry and a recovery check that runs locally.

## Before you start

- An Azure subscription in which you can create resource groups. Contributor on the subscription is enough to provision. Granting the rights in step 4 needs Owner or User Access Administrator; without them the step prints a warning and you keep the rights you have.
- The workshop dev container. It has the Azure CLI, Node.js and PowerShell 7. On a Windows host outside the container, the PowerShell commands need the same tools installed; a missing tool stops the command with an error that names it.
- A signed-in Azure CLI: run `az login` inside the dev container, then `az account show` to see which subscription is current.

## Provision

Run this from the repository root, at least an hour before the workshop:

```bash
bash workshop/azure/provision.sh
```

```powershell
pwsh workshop/azure/provision.ps1
```

The command creates one Static Web App on the Free plan. It does not build the shop. The options are:

| Option | Environment variable | Default |
| --- | --- | --- |
| `--subscription <id>` | `AZURE_SUBSCRIPTION_ID` | The Azure CLI's current subscription |
| `--location <region>` | `AZURE_LOCATION` | `swedencentral` |
| `--resource-group <name>` | `AZURE_RESOURCE_GROUP` | `rg-software-factory-workshop` |
| `--assignee <object id>` | | The signed-in user, or the signed-in service principal |
| `--probe-timeout <seconds>` | | 300 |
| `--alert-email <address>` | | Accepted, and unused. The Free plan path creates no alert. |

The checkout probe and teardown read the same environment variables, so set them once if you change the defaults.

The command prints a numbered line per step:

1. It creates the resource group with the tag `workshop=software-factory-workshop`. `teardown.sh` deletes only a group with that tag. The group uses `--location` (default `swedencentral`).
2. It creates the static web app `shop` with `az staticwebapp create --sku Free --location westeurope`. Free is not offered in every region, so the app's region is fixed and the resource group can stay where you asked.
3. It lists the app's preview environments with `az staticwebapp environment list`. Free includes three preview environments per app. It does not split traffic by percentage. Percentage splitting is a Standard plan feature.
4. It grants the assignee four roles on the resource group, and skips a role the assignee already has:

   | Role | What it allows |
   | --- | --- |
   | Container Apps Contributor | Create revisions, activate and deactivate them, and change traffic weights. |
   | AcrPush | Push a new image to the registry for a new revision. |
   | Monitoring Reader | Read the Azure Monitor metrics of each revision. |
   | Log Analytics Reader | Query the container logs in the Log Analytics workspace. |

   The sample rollout command still uses these roles. The Static Web Apps deploy itself uses the deployment token in step 9, not these roles. `--assignee` grants the roles to someone else. The roles are scoped to this one resource group.
5. It runs the two-product checkout smoke against `https://<defaultHostname>`. The smoke is `workshop/operate/mitigation/checks/checkout-probe.sh`. It opens the shop in a browser, adds two products and fails when checkout is blank. It waits up to `--probe-timeout` seconds. A site with no files deployed yet fails this step. Deploy once with the workflow, then run the command again.

Steps 6 to 9 print the deploy rules. They create nothing.

6. The GitHub workflow uploads `app/` with `skip_app_build: true`.
7. A pull request gets a preview. The smoke job on that preview must pass before the merge to `main`. The merge updates production.
8. Free includes three preview environments and does not split traffic.
9. It prints `az staticwebapp secrets list ... --query properties.apiKey`. Put that value in the repository secret `AZURE_STATIC_WEB_APPS_API_TOKEN`. The command does not print the token itself.

The last line is `PROVISIONED: shop https://<hostname> in <resource group>. Production updates when main does. A pull request gets a preview, and the smoke check must pass before that merge.` and the exit code is 0. A failed step prints `NOT PROVISIONED:` and exits 3, or 4 when only the probe failed. `NOT SIGNED IN` (exit 2) means `az login` is needed, and nothing was created.

Running the command a second time finds the resource group and the static web app already there. `az group create` and `az staticwebapp create` update them in place. The role step skips roles already granted.

## What it creates

Everything is in the one resource group. A second run reuses the static web app.

| Resource | Type | Created by |
| --- | --- | --- |
| `rg-software-factory-workshop` | Resource group | Step 1 |
| `shop` | `Microsoft.Web/staticSites`, Free plan, in `westeurope` | Step 2 |
| 4 role assignments for the assignee | `Microsoft.Authorization/roleAssignments` on the resource group | Step 4 |

A pull request preview is an environment of `shop`, created by the GitHub workflow when a pull request opens. Free includes three. The workflow closes the preview when the pull request closes.

This list has not been checked against a real run; see the last section. After a run, this command lists what is in the group:

```bash
az resource list --resource-group rg-software-factory-workshop --query '[].{name:name, type:type}' --output table
```

## Cost per day

The Free plan has no charge for the static web app. Bandwidth past the free grant is billed. The [Static Web Apps pricing page](https://azure.microsoft.com/pricing/details/app-service/static/) lists the grant and the paid plans. Delete the resource group when the workshop is over. The sample rollout command is not part of this environment, so it adds no Container Apps cost here.

## Check the environment

Run these after provisioning. They are the checks behind the four promises at the top of this file.

The checkout probe passes:

```bash
bash workshop/azure/checkout-probe.sh
```

```powershell
pwsh workshop/azure/checkout-probe.ps1
```

`checkout-probe.sh` in this folder asks `POST /api/orders/draft` for one item. A static site has no such route, so that line fails against the hostname. The check for the deployed files is the two-product smoke. Set `SHOP_URL` to the hostname from the `PROVISIONED` line:

```bash
SHOP_URL=https://<hostname> bash workshop/operate/mitigation/checks/checkout-probe.sh
```

```powershell
$env:SHOP_URL = 'https://<hostname>'
pwsh workshop/operate/mitigation/checks/checkout-probe.ps1
```

The line starts with `PASS: checkout rendered` when checkout shows both products. A blank checkout prints `FAIL: checkout panel is blank` and exits 1. The same command is the smoke job on a pull request preview. List the previews with:

```bash
az staticwebapp environment list --name shop --resource-group rg-software-factory-workshop --output table
```

## Tear down

Run this after the workshop:

```bash
bash workshop/azure/teardown.sh
```

```powershell
pwsh workshop/azure/teardown.ps1
```

It takes the same `--subscription` and `--resource-group` options as provisioning. It:

1. refuses, with `REFUSED` and exit code 5, if the resource group exists without the tag `workshop=software-factory-workshop`;
2. deletes the resource group with `az group delete` and waits until Azure reports it done;
3. purges any key vault that was in the group, because a deleted key vault stays soft-deleted for 90 days and keeps its name;
4. removes role assignments on the group's scope that are left behind;
5. signs Docker out of the group's container registry, which `checkout-revision.sh build` signed in to;
6. checks that the group no longer exists.

The static web app is in the resource group, so step 2 deletes it, including its preview environments. The walkthrough also leaves files in the repository: the incidents in `workshop/operate/incidents/`, the telemetry and drafts in `workshop/operate/runs/`, and the prevention ticket in the tracker. Teardown leaves those; `git status` lists them.

The last line is `TORN DOWN: <resource group> deleted` and the exit code is 0. A second run prints `TORN DOWN: <resource group> does not exist`. `NOT TORN DOWN` (exit 3) means the deletion failed or the group is still there; run the command again.

To confirm by hand that teardown finished:

```bash
az group exists --name rg-software-factory-workshop
az resource list --tag workshop=software-factory-workshop --output table
az role assignment list --all --query "[?contains(scope, '/resourceGroups/rg-software-factory-workshop')]" --output table
```

The first prints `false`, and the other two print nothing.

## Files in this folder

Each script has a bash version (`.sh`) and a PowerShell 7 version (`.ps1`) beside it, with the same options, output and exit codes.

| Path | What it is |
| --- | --- |
| `provision.sh`, `provision.ps1` | Creates the environment. Safe to run again. |
| `checkout-probe.sh`, `checkout-probe.ps1` | Asks one preview, or production, for a priced one-item draft. The sample rollout uses it. A static site has no such route. The browser smoke is `workshop/operate/mitigation/checks/checkout-probe.sh`. |
| `teardown.sh`, `teardown.ps1` | Deletes everything provisioning created and confirms it is gone. |
| `checkout-revision.sh`, `checkout-revision.ps1` | Builds the image of a checkout revision from `workshop/operate/revisions/`, or makes a revision take all traffic. Provisioning and the [Azure walkthrough of the Operate lane](../operate/README.md#optional) use it. |
| `preventive-monitor.sh`, `preventive-monitor.ps1` | Creates the preventive monitor at the end of the Operate walkthrough, and prints its latest results. |
| `tests/azure-test.sh` | Tests of provisioning, teardown and the checkout probe, with stand-ins for `az` and `curl`. They need no subscription. |
| `tests/operate-walkthrough-test.sh` | Tests of `checkout-revision`, `preventive-monitor` and one incident of the Operate walkthrough, with the stand-in in `tests/stubs/az`. |

Each test file runs the bash versions, and with `WORKSHOP_SHELL=pwsh` the PowerShell versions (see `workshop/test-helpers.sh`). The stand-ins are bash scripts; a `.ps1` beside each one runs it with bash, because PowerShell on Windows does not run a file without an extension.

## Runs on a real subscription

| Date | Subscription type | Result |
| --- | --- | --- |
| | | Not run. |

The scripts in this folder, in both versions, have been run only against the stand-ins in `tests/azure-test.sh` and `tests/operate-walkthrough-test.sh`. The Free plan facts (three preview environments, no percentage traffic split, `skip_app_build`) are from the Static Web Apps documentation and have not been checked on a subscription. The first real run should fill in this table and correct the resource list from `az resource list`.
