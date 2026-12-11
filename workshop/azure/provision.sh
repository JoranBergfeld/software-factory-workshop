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
#   2. Create the static web app shop on the Free plan, in westeurope.
#   3. List its preview environments. Free includes three, and no traffic split.
#   4. Grant the assignee Container Apps Contributor, AcrPush, Monitoring Reader and
#      Log Analytics Reader on the resource group.
#   5. Run the two-product checkout smoke against the app's hostname.
#   6. The GitHub workflow deploys app/ with skip_app_build. This step only prints that.
#   7. A pull request preview is the gate. Production is the merge to main.
#   8. Free includes three preview environments and does not split traffic.
#   9. Print the command that reads the deployment token. It does not print the token.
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
app=shop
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

# Free Static Web Apps are not offered in every region. The resource group stays
# where the caller asked. The app itself is created in westeurope.
echo "2/9 static web app $app on the Free plan (no build)"
if ! az staticwebapp create --name "$app" --sku Free --location westeurope "${scope[@]}" --output none; then
  echo "NOT PROVISIONED: the static web app was not created. Its output above says why."
  exit 3
fi

echo "3/9 preview environments: pull requests, three on the Free plan, no traffic split"
if ! az staticwebapp environment list --name "$app" "${scope[@]}" --output none; then
  echo "NOT PROVISIONED: could not list the preview environments of $app"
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

hostname=$(az_value staticwebapp show --name "$app" "${scope[@]}" --query defaultHostname)
echo "5/9 checkout smoke"
deadline=$((SECONDS + probe_timeout))
while :; do
  if SHOP_URL="https://$hostname" bash workshop/operate/mitigation/checks/checkout-probe.sh; then
    break
  fi
  if [ "$SECONDS" -ge "$deadline" ]; then
    echo "NOT PROVISIONED: the checkout probe failed."
    exit 4
  fi
  sleep 2
done

echo "6/9 the GitHub workflow deploys app/ with skip_app_build"
echo "7/9 a pull request preview is the gate; production is the merge to main"
echo "8/9 Free includes three preview environments and does not split traffic"
echo "9/9 set the deployment token: az staticwebapp secrets list --name $app ${scope[*]} --query properties.apiKey --output tsv"

echo "PROVISIONED: $app https://$hostname in $resource_group. Production updates when main does. A pull request gets a preview, and the smoke check must pass before that merge."
