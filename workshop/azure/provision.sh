#!/usr/bin/env bash
# Provisions the Azure environment for the Deploy and Operate walkthroughs
# (workshop/azure/README.md). Run it before the workshop day from a signed-in
# Azure CLI (az login). Running it again is safe: every name is fixed, and each
# step creates what is missing and leaves what is there.
#
# Usage:
#   bash workshop/azure/provision.sh [--subscription <id>] [--location <region>]
#        [--resource-group <name>] [--assignee <object id>] [--probe-timeout <seconds>]
#        [--alert-email <address>]
#
#   --subscription <id>        default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --location <region>        default $AZURE_LOCATION, else swedencentral
#   --resource-group <name>    default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --assignee <object id>     who gets the rights to deploy and change traffic
#                              (default: the signed-in user or service principal)
#   --probe-timeout <seconds>  how long the checkout probe waits for the app (default 300)
#   --alert-email <address>    also send the checkout 5xx alert to this address
#
# Steps:
#   1. Create the resource group, tagged workshop=software-factory-workshop.
#   2. Deploy eShop to Azure Container Apps with 'aspire deploy'.
#   3. Put ordering-api, the checkout service, in multiple revision mode and give it external ingress.
#   4. Grant the assignee Container Apps Contributor, AcrPush, Monitoring Reader and
#      Log Analytics Reader on the resource group.
#   5. Run the checkout probe against ordering-api.
#   For the Azure walkthrough of the Operate lane (workshop/operate/README.md, section Optional):
#   6. Create Application Insights on the environment's Log Analytics workspace, and have the
#      environment's OpenTelemetry agent send eShop's traces and logs to it.
#   7. Build images of the checkout revisions checkout-2 (known-good) and checkout-3 (faulty).
#   8. Deploy checkout-2 as the revision ordering-api--checkout-2, with all traffic.
#   9. Create the checkout 5xx alert and its action group.
#
# Prints one result line:
#   PROVISIONED      every step finished and the probe passed. Exit code 0.
#   NOT SIGNED IN    the Azure CLI has no signed-in account. Nothing was created. Exit code 2.
#   NOT PROVISIONED  a step failed. The line names it. Exit code 3, or 4 when only the probe failed.
# A usage error exits 64.
#
# Needs jq. ORDERING_HANDLER_PATH passes through to checkout-revision.sh.

set -u
cd "$(dirname "$0")/../.." || exit 1
here=workshop/azure
tag=workshop=software-factory-workshop
app=ordering-api
insights=appi-shop
action_group=ag-checkout
alert_rule=checkout-5xx
roles=('Container Apps Contributor' AcrPush 'Monitoring Reader' 'Log Analytics Reader')

subscription=${AZURE_SUBSCRIPTION_ID:-}
location=${AZURE_LOCATION:-swedencentral}
resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
assignee=""
probe_timeout=300
alert_email=""

usage() {
  echo "usage: $0 [--subscription <id>] [--location <region>] [--resource-group <name>] [--assignee <object id>] [--probe-timeout <seconds>] [--alert-email <address>]" >&2
  exit 64
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --subscription) [ "$#" -ge 2 ] || usage; subscription=$2; shift 2 ;;
    --location) [ "$#" -ge 2 ] || usage; location=$2; shift 2 ;;
    --resource-group) [ "$#" -ge 2 ] || usage; resource_group=$2; shift 2 ;;
    --assignee) [ "$#" -ge 2 ] || usage; assignee=$2; shift 2 ;;
    --probe-timeout) [ "$#" -ge 2 ] || usage; probe_timeout=$2; shift 2 ;;
    --alert-email) [ "$#" -ge 2 ] || usage; alert_email=$2; shift 2 ;;
    *) usage ;;
  esac
done
case "$probe_timeout" in '' | *[!0-9]*) usage ;; esac

# Commands such as az monitor scheduled-query come from Azure CLI extensions. Install them without asking.
export AZURE_EXTENSION_USE_DYNAMIC_INSTALL=yes_without_prompt

# The Azure CLI on Windows ends its lines with a carriage return.
az_value() { az "$@" --output tsv | tr -d '\r'; }

if ! az account show --output none > /dev/null 2>&1; then
  echo "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
fi
[ -n "$subscription" ] || subscription=$(az_value account show --query id)
scope=(--resource-group "$resource_group" --subscription "$subscription")
group_id="/subscriptions/$subscription/resourceGroups/$resource_group"

echo "1/9 resource group $resource_group in $location"
if ! az group create --name "$resource_group" --location "$location" --tags "$tag" \
  --subscription "$subscription" --output none; then
  echo "NOT PROVISIONED: could not create resource group $resource_group"
  exit 3
fi

echo "2/9 building the shop image and creating the container app (no compile step)"
registry_name=acrswworkshop
if ! az acr create --name "$registry_name" --sku Basic --location "$location" "${scope[@]}" --output none ||
  ! az containerapp env create --name aca-env --location "$location" "${scope[@]}" --output none ||
  ! az acr build --registry "$registry_name" --image "$app:base" --file app/container.Dockerfile . "${scope[@]}" ||
  ! az containerapp create --name "$app" --environment aca-env \
    --image "$registry_name.azurecr.io/$app:base" --target-port 8080 --ingress external "${scope[@]}" --output none; then
  echo "NOT PROVISIONED: the shop image was not built. Its output above says why."
  exit 3
fi

# The Aspire deployment puts every app in single revision mode with internal
# ingress for ordering-api. These two changes come after it, so a second run of
# this command puts them back. Changing the revision mode creates no revision.
echo "3/9 $app: multiple revision mode and external ingress"
if ! az containerapp revision set-mode --name "$app" "${scope[@]}" --mode multiple --output none ||
  ! az containerapp ingress update --name "$app" "${scope[@]}" --type external --output none; then
  echo "NOT PROVISIONED: could not set the revision mode or ingress of $app"
  exit 3
fi

echo "4/9 rights to deploy, change traffic and read health data"
principal_type=User
if [ -z "$assignee" ]; then
  if [ "$(az_value account show --query user.type)" = servicePrincipal ]; then
    principal_type=ServicePrincipal
    assignee=$(az_value ad sp show --id "$(az_value account show --query user.name)" --query id)
  else
    assignee=$(az_value ad signed-in-user show --query id)
  fi
fi
for role in "${roles[@]}"; do
  existing=$(az_value role assignment list --assignee "$assignee" --role "$role" --scope "$group_id" \
    --subscription "$subscription" --query 'length(@)')
  if [ "${existing:-0}" != 0 ]; then
    echo "    $role: already granted"
  elif az role assignment create --assignee-object-id "$assignee" --assignee-principal-type "$principal_type" \
    --role "$role" --scope "$group_id" --subscription "$subscription" --output none; then
    echo "    $role: granted"
  else
    echo "WARNING: could not grant $role to $assignee. The account keeps the rights it already has; an Owner of the subscription can grant it."
  fi
done

echo "5/9 checkout probe"
if ! bash "$here/checkout-probe.sh" "${scope[@]}" --timeout "$probe_timeout"; then
  echo "NOT PROVISIONED: the checkout probe failed. 'az containerapp logs show --name $app ${scope[*]}' shows the app's log."
  exit 4
fi

echo "6/9 Application Insights: requests and exceptions of each revision"
workspace=$(az_value monitor log-analytics workspace list "${scope[@]}" --query '[0].id')
if [ -z "$workspace" ]; then
  echo "NOT PROVISIONED: $resource_group has no Log Analytics workspace. The Container Apps environment creates one."
  exit 3
fi
if ! az monitor app-insights component show --app "$insights" "${scope[@]}" --output none > /dev/null 2>&1 &&
  ! az monitor app-insights component create --app "$insights" --location "$location" "${scope[@]}" \
    --workspace "$workspace" --kind web --application-type web --output none; then
  echo "NOT PROVISIONED: could not create Application Insights $insights"
  exit 3
fi
connection=$(az_value monitor app-insights component show --app "$insights" "${scope[@]}" --query connectionString)
insights_id=$(az_value monitor app-insights component show --app "$insights" "${scope[@]}" --query id)
environment=$(az_value containerapp show --name "$app" "${scope[@]}" --query properties.environmentId)
environment=${environment##*/}
if [ -z "$connection" ] || [ -z "$environment" ] ||
  ! az containerapp env telemetry app-insights set --name "$environment" "${scope[@]}" \
    --connection-string "$connection" --enable-open-telemetry-traces true --enable-open-telemetry-logs true --output none; then
  echo "NOT PROVISIONED: could not send the telemetry of environment '$environment' to $insights"
  exit 3
fi

echo "7/9 images of the checkout revisions checkout-2 and checkout-3"
for revision in checkout-2 checkout-3; do
  if ! bash "$here/checkout-revision.sh" build "$revision" "${scope[@]}"; then
    echo "NOT PROVISIONED: could not build the image of $revision"
    exit 3
  fi
done

echo "8/9 known-good revision checkout-2 takes all traffic"
if ! bash "$here/checkout-revision.sh" deploy checkout-2 "${scope[@]}" --timeout "$probe_timeout"; then
  echo "NOT PROVISIONED: could not deploy checkout-2"
  exit 3
fi

echo "9/9 checkout 5xx alert"
email=()
[ -z "$alert_email" ] || email=(--action email participant "$alert_email")
if ! az monitor action-group create --name "$action_group" "${scope[@]}" --short-name checkout "${email[@]}" --output none; then
  echo "NOT PROVISIONED: could not create the action group $action_group"
  exit 3
fi
action_group_id=$(az_value monitor action-group show --name "$action_group" "${scope[@]}" --query id)
if ! az monitor scheduled-query create --name "$alert_rule" "${scope[@]}" --scopes "$insights_id" \
  --condition "count 'Failures' >= 3" \
  --condition-query "Failures=requests | where cloud_RoleName == 'shop' and url has '/api/orders/draft' and toint(resultCode) >= 500" \
  --window-size 5m --evaluation-frequency 1m --severity 2 --action-groups "$action_group_id" \
  --description "Checkout 5xx: 3 or more responses with a status of 500 to 599 within 5 minutes on POST /api/orders/draft" \
  --output none; then
  echo "NOT PROVISIONED: could not create the alert rule $alert_rule"
  exit 3
fi

url=$(az_value containerapp show --name "$app" "${scope[@]}" --query properties.configuration.ingress.fqdn)
echo "PROVISIONED: $app https://$url in $resource_group. checkout-2 takes all traffic; checkout-3 is ready to deploy"
