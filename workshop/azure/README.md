# Azure provisioning

This folder holds the optional Azure environment for the Deploy and Operate walkthroughs. You bring your own Azure subscription, run one command before the workshop day and one command after it. No lab time goes to provisioning. The words used here are defined in the [glossary](../../GLOSSARY.md).

| Path | What it is |
| --- | --- |
| `provision.sh` | Creates the environment. Safe to run again. |
| `checkout-probe.sh` | Asks the deployed checkout endpoint for a priced order. Provisioning runs it as its last step, and the walkthroughs use it as their probe. |
| `teardown.sh` | Deletes everything `provision.sh` created and confirms it is gone. |
| `tests/azure-test.sh` | Tests of the three scripts, with stand-ins for `az`, `aspire` and `curl`. They need no subscription. |

When provisioning has finished, the environment has:

- eShop on Azure Container Apps, with `ordering-api`, the checkout service, in multiple revision mode so two revisions can split traffic;
- Azure Monitor metrics for each revision of `ordering-api`;
- the rights for you to deploy a revision and change its traffic;
- an external address for `ordering-api`, where the checkout probe gets a 200 from `POST /api/orders/draft`, the same endpoint the local [Deployment lab](../deploy/deployment/README.md) uses.

## Without Azure

You need none of this. Without Azure you do the local Deployment lab and follow the guided checkpoints in the Deploy and Operate lanes in place of the Azure walkthroughs. The Operate lab then uses captured telemetry and a recovery check that runs locally.

## Before you start

- An Azure subscription in which you can create resource groups. Contributor on the subscription is enough to provision. Granting the rights in step 4 needs Owner or User Access Administrator; without them the step prints a warning and you keep the rights you have.
- The workshop dev container. It has the Azure CLI, the Aspire CLI, .NET 11 and Docker, which `aspire deploy` uses to build eShop's images.
- A signed-in Azure CLI: run `az login` inside the dev container, then `az account show` to see which subscription is current.

## Provision

Run this from the repository root, at least an hour before the workshop:

```bash
bash workshop/azure/provision.sh
```

Most of the time goes to `aspire deploy`, which builds and pushes eShop's images. The options are:

| Option | Environment variable | Default |
| --- | --- | --- |
| `--subscription <id>` | `AZURE_SUBSCRIPTION_ID` | The Azure CLI's current subscription |
| `--location <region>` | `AZURE_LOCATION` | `swedencentral` |
| `--resource-group <name>` | `AZURE_RESOURCE_GROUP` | `rg-software-factory-workshop` |
| `--assignee <object id>` | | The signed-in user, or the signed-in service principal |
| `--probe-timeout <seconds>` | | 300 |

`checkout-probe.sh` and `teardown.sh` read the same environment variables, so set them once if you change the defaults.

The command prints a numbered line per step:

1. It creates the resource group with the tag `workshop=software-factory-workshop`. `teardown.sh` deletes only a group with that tag.
2. It runs `aspire deploy --non-interactive` with `Azure__SubscriptionId`, `Azure__Location`, `Azure__ResourceGroup` and `Azure__CredentialSource=AzureCli` set, so the deployment signs in through the Azure CLI and asks nothing. The AppHost already adds an Azure Container Apps environment (`builder.AddAzureContainerAppEnvironment("aca")` in `src/eShop.AppHost/AppHost.cs`). Aspire builds eShop's images, pushes them to a new container registry and creates one container app per AppHost resource.
3. It sets `ordering-api` to multiple revision mode and gives it external ingress, with `az containerapp revision set-mode` and `az containerapp ingress update`. Aspire leaves every app in the default single revision mode and keeps `ordering-api` internal, as the AppHost gives it no external endpoint, so these changes come after the deployment.
4. It grants the assignee four roles on the resource group, and skips a role the assignee already has:

   | Role | What it allows |
   | --- | --- |
   | Container Apps Contributor | Create revisions, activate and deactivate them, and change traffic weights. |
   | AcrPush | Push a new image to the registry for a new revision. |
   | Monitoring Reader | Read the Azure Monitor metrics of each revision. |
   | Log Analytics Reader | Query the container logs in the Log Analytics workspace. |

   `--assignee` grants them to someone else, for example the identity an agent runs as. That is how an agent gets the rights to deploy and roll back. The roles are scoped to this one resource group.
5. It runs the checkout probe against the address of `ordering-api` and waits until it passes.

The last line is `PROVISIONED: ordering-api https://<address> in <resource group>` and the exit code is 0. A failed step prints `NOT PROVISIONED:` with the step and exits 3, or 4 when only the probe failed. `NOT SIGNED IN` (exit 2) means `az login` is needed, and nothing was created.

Running the command a second time finds every name it uses already there. `az group create` and `aspire deploy` update the existing resources in place, the role step skips the roles already granted, and nothing is duplicated. A second run can leave `ordering-api` with one active revision that takes all the traffic, because the Aspire deployment runs before step 3 sets multiple revision mode again.

## What it creates

Everything is in the one resource group. The container apps take their names from the AppHost resources. Aspire names the other resources itself, and a second run reuses them.

| Resource | Type | Created by |
| --- | --- | --- |
| `rg-software-factory-workshop` | Resource group | Step 1 |
| Container Apps environment, from `aca` in the AppHost | `Microsoft.App/managedEnvironments`, consumption plan | `aspire deploy` |
| Log Analytics workspace | `Microsoft.OperationalInsights/workspaces`, the environment's log destination | `aspire deploy` |
| Container registry | `Microsoft.ContainerRegistry/registries`, Basic | `aspire deploy` |
| Managed identity | `Microsoft.ManagedIdentity/userAssignedIdentities`, with AcrPull on the registry | `aspire deploy` |
| Aspire dashboard | A component of the Container Apps environment | `aspire deploy` |
| 10 project apps: `identity-api`, `basket-api`, `catalog-api`, `ordering-api`, `order-processor`, `payment-processor`, `webhooks-api`, `webhooksclient`, `webapp`, `mobile-bff` | `Microsoft.App/containerApps` | `aspire deploy` |
| 3 container apps for eShop's backing services: `redis`, `eventbus` (RabbitMQ), `postgres` | `Microsoft.App/containerApps` | `aspire deploy` |
| 4 role assignments for the assignee | `Microsoft.Authorization/roleAssignments` on the resource group | Step 4 |

PostgreSQL, Redis and RabbitMQ run as containers, as they do locally, and keep no data across a restart. The AppHost declares no key vault and no volumes, so no key vault or storage account is expected. Teardown purges a key vault if one turns up. The AppHost's Foundry and Ollama options stay off.

This list is worked out from the AppHost and from Aspire's documentation of [Azure Container Apps deployment](https://aspire.dev/deployment/azure/container-apps/). It has not been checked against a real run; see the last section. After a run, this command lists what is in the group:

```bash
az resource list --resource-group rg-software-factory-workshop --query '[].{name:name, type:type}' --output table
```

## Cost per day

Roughly 5 to 20 USD a day while the environment exists. Delete it the same day if you can.

The container apps are nearly all of it. The figures are the consumption plan's retail prices in `swedencentral` in December 2026, from the [Azure Retail Prices API](https://learn.microsoft.com/rest/api/cost-management/retail-prices/azure-retail-prices), assuming each of the 13 apps runs one replica of 0.5 vCPU and 1 GiB:

| Item | Price | 13 apps for 24 hours |
| --- | --- | ---: |
| vCPU, active | 0.000024 USD per vCPU-second | 13.48 USD |
| vCPU, idle | 0.000003 USD per vCPU-second | 1.68 USD |
| Memory, active or idle | 0.000003 USD per GiB-second | 3.37 USD |
| Container registry, Basic | about 5 USD a month | 0.17 USD |
| Log Analytics ingestion | per GB; a quiet environment sends well under 1 GB a day | under 1 USD |

A day with every app busy costs about 17 USD (active vCPU plus memory), a day with every app idle about 5 USD. Each subscription gets a monthly free grant of 180,000 vCPU-seconds, 360,000 GiB-seconds and 2 million requests, which takes a few USD off the first day of the month. Prices differ per region; the [Container Apps pricing page](https://azure.microsoft.com/pricing/details/container-apps/) has the current ones.

## Check the environment

Run these after provisioning. They are the checks behind the four promises at the top of this file.

The checkout probe passes:

```bash
bash workshop/azure/checkout-probe.sh
```

The line starts with `PASS:` and shows the priced order, `"total":10`. `--revision <name>` asks one revision through its own address, which skips the traffic split. A probe that does not pass prints `FAIL:` with the last status and body and exits 1.

Two revisions split traffic. Make a second revision from the first, give each half the traffic, and probe each one:

```bash
rg=rg-software-factory-workshop
first=$(az containerapp revision list --name ordering-api --resource-group $rg --query '[?properties.active].name | [0]' --output tsv)
az containerapp revision copy --name ordering-api --resource-group $rg --revision-suffix split-check
az containerapp ingress traffic set --name ordering-api --resource-group $rg --revision-weight "$first=50" ordering-api--split-check=50
az containerapp ingress traffic show --name ordering-api --resource-group $rg --output table
bash workshop/azure/checkout-probe.sh --revision "$first"
bash workshop/azure/checkout-probe.sh --revision ordering-api--split-check
```

The traffic table shows both revisions at 50, and both probes pass. Put the traffic back and deactivate the extra revision:

```bash
az containerapp ingress traffic set --name ordering-api --resource-group $rg --revision-weight "$first=100"
az containerapp revision deactivate --name ordering-api --resource-group $rg --revision ordering-api--split-check
```

A revision suffix can be used once, so a second check needs a different suffix.

Azure Monitor has health data per revision. Container Apps sends its platform metrics to Azure Monitor with no setup. The `Requests` metric has the dimensions `revisionName`, `statusCode` and `statusCodeCategory` ([supported metrics](https://learn.microsoft.com/azure/azure-monitor/reference/supported-metrics/microsoft-app-containerapps-metrics)):

```bash
app_id=$(az containerapp show --name ordering-api --resource-group $rg --query id --output tsv)
az monitor metrics list --resource "$app_id" --metric Requests --aggregation Total --interval PT1M --offset 1h \
  --filter "revisionName eq '*' and statusCodeCategory eq '*'" --output table
```

After the probes above, the table has rows for both revisions with status code category `2xx`. In the portal, open `ordering-api`, then Metrics, pick Requests and split by Revision. The metrics take a few minutes to appear.

## Tear down

Run this after the workshop:

```bash
bash workshop/azure/teardown.sh
```

It takes the same `--subscription` and `--resource-group` options as `provision.sh`. It:

1. refuses, with `REFUSED` and exit code 5, if the resource group exists without the tag `workshop=software-factory-workshop`;
2. deletes the resource group with `az group delete` and waits until Azure reports it done;
3. purges any key vault that was in the group, because a deleted key vault stays soft-deleted for 90 days and keeps its name;
4. removes role assignments on the group's scope that are left behind;
5. checks that the group no longer exists.

The last line is `TORN DOWN: <resource group> deleted` and the exit code is 0. A second run prints `TORN DOWN: <resource group> does not exist`. `NOT TORN DOWN` (exit 3) means the deletion failed or the group is still there; run the command again.

To confirm by hand that teardown finished:

```bash
az group exists --name rg-software-factory-workshop
az resource list --tag workshop=software-factory-workshop --output table
az role assignment list --all --query "[?contains(scope, '/resourceGroups/rg-software-factory-workshop')]" --output table
```

The first prints `false`, and the other two print nothing. A deleted Log Analytics workspace stays recoverable for 14 days and is not billed in that time.

`aspire deploy` also keeps its settings on your machine, in `~/.aspire/deployments/`, including the generated PostgreSQL password in plain text. Delete that folder when you are done with the environment.

## Runs on a real subscription

| Date | Subscription type | Result |
| --- | --- | --- |
| | | Not run. |

`provision.sh`, `teardown.sh` and `checkout-probe.sh` have been run only against the stand-ins in `tests/azure-test.sh`. The resource list and the costs above are worked out from the AppHost, Aspire's documentation and the retail prices, and have not been checked against a deployment. The first real run should fill in this table and correct the resource list from `az resource list`.
