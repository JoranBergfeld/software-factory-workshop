#!/usr/bin/env bash
# Provisions the Azure environment for the Deploy and Operate walkthroughs
# (workshop/azure/README.md). Run it before the workshop day from a signed-in
# Azure CLI (az login). Running it again is safe: every name is fixed, and each
# step creates what is missing and leaves what is there.
#
# Usage:
#   bash workshop/azure/provision.sh [--subscription <id>] [--location <region>]
#        [--resource-group <name>] [--assignee <object id>] [--probe-timeout <seconds>]
#
#   --subscription <id>        default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --location <region>        default $AZURE_LOCATION, else swedencentral
#   --resource-group <name>    default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --assignee <object id>     who gets the rights to deploy and change traffic
#                              (default: the signed-in user or service principal)
#   --probe-timeout <seconds>  how long the checkout probe waits for the app (default 300)
#
# Steps:
#   1. Create the resource group, tagged workshop=software-factory-workshop.
#   2. Deploy eShop to Azure Container Apps with 'aspire deploy'.
#   3. Put ordering-api, the checkout service, in multiple revision mode and give it external ingress.
#   4. Grant the assignee Container Apps Contributor, AcrPush, Monitoring Reader and
#      Log Analytics Reader on the resource group.
#   5. Run the checkout probe against ordering-api.
#
# Prints one result line:
#   PROVISIONED      every step finished and the probe passed. Exit code 0.
#   NOT SIGNED IN    the Azure CLI has no signed-in account. Nothing was created. Exit code 2.
#   NOT PROVISIONED  a step failed. The line names it. Exit code 3, or 4 when only the probe failed.
# A usage error exits 64.

set -u
cd "$(dirname "$0")/../.." || exit 1
here=workshop/azure
tag=workshop=software-factory-workshop
app=ordering-api
roles=('Container Apps Contributor' AcrPush 'Monitoring Reader' 'Log Analytics Reader')

subscription=${AZURE_SUBSCRIPTION_ID:-}
location=${AZURE_LOCATION:-swedencentral}
resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
assignee=""
probe_timeout=300

usage() {
  echo "usage: $0 [--subscription <id>] [--location <region>] [--resource-group <name>] [--assignee <object id>] [--probe-timeout <seconds>]" >&2
  exit 64
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --subscription) [ "$#" -ge 2 ] || usage; subscription=$2; shift 2 ;;
    --location) [ "$#" -ge 2 ] || usage; location=$2; shift 2 ;;
    --resource-group) [ "$#" -ge 2 ] || usage; resource_group=$2; shift 2 ;;
    --assignee) [ "$#" -ge 2 ] || usage; assignee=$2; shift 2 ;;
    --probe-timeout) [ "$#" -ge 2 ] || usage; probe_timeout=$2; shift 2 ;;
    *) usage ;;
  esac
done
case "$probe_timeout" in '' | *[!0-9]*) usage ;; esac

# The Azure CLI on Windows ends its lines with a carriage return.
az_value() { az "$@" --output tsv | tr -d '\r'; }

if ! az account show --output none > /dev/null 2>&1; then
  echo "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
fi
[ -n "$subscription" ] || subscription=$(az_value account show --query id)
scope=(--resource-group "$resource_group" --subscription "$subscription")
group_id="/subscriptions/$subscription/resourceGroups/$resource_group"

echo "1/5 resource group $resource_group in $location"
if ! az group create --name "$resource_group" --location "$location" --tags "$tag" \
  --subscription "$subscription" --output none; then
  echo "NOT PROVISIONED: could not create resource group $resource_group"
  exit 3
fi

echo "2/5 aspire deploy (eShop to Azure Container Apps; this takes several minutes)"
if ! Azure__SubscriptionId=$subscription Azure__Location=$location \
  Azure__ResourceGroup=$resource_group Azure__CredentialSource=AzureCli \
  aspire deploy --non-interactive; then
  echo "NOT PROVISIONED: aspire deploy failed. Its output above says why."
  exit 3
fi

# The Aspire deployment puts every app in single revision mode with internal
# ingress for ordering-api. These two changes come after it, so a second run of
# this command puts them back. Changing the revision mode creates no revision.
echo "3/5 $app: multiple revision mode and external ingress"
if ! az containerapp revision set-mode --name "$app" "${scope[@]}" --mode multiple --output none ||
  ! az containerapp ingress update --name "$app" "${scope[@]}" --type external --output none; then
  echo "NOT PROVISIONED: could not set the revision mode or ingress of $app"
  exit 3
fi

echo "4/5 rights to deploy, change traffic and read health data"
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

echo "5/5 checkout probe"
if ! bash "$here/checkout-probe.sh" "${scope[@]}" --timeout "$probe_timeout"; then
  echo "NOT PROVISIONED: the checkout probe failed. 'az containerapp logs show --name $app ${scope[*]}' shows the app's log."
  exit 4
fi

url=$(az_value containerapp show --name "$app" "${scope[@]}" --query properties.configuration.ingress.fqdn)
echo "PROVISIONED: $app https://$url in $resource_group"
