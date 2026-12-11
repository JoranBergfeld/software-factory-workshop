#!/usr/bin/env bash
# Tears down the Azure environment that provision.sh created (workshop/azure/README.md).
# Run it after the workshop. Running it again is safe.
#
# Usage:
#   bash workshop/azure/teardown.sh [--subscription <id>] [--resource-group <name>]
#
#   --subscription <id>      default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --resource-group <name>  default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#
# Steps:
#   1. Check that the resource group carries the tag workshop=software-factory-workshop.
#   2. Delete the resource group and everything in it, and wait until it is gone.
#   3. Purge the key vaults that were in it, which Azure otherwise keeps soft-deleted.
#   4. Remove role assignments on the group's scope that are left behind.
#   5. Sign Docker out of the container registries that were in it. checkout-revision.sh
#      signs in with az acr login to push the images of the checkout revisions.
#   6. Confirm that the resource group no longer exists.
#
# Prints one result line:
#   TORN DOWN      the resource group does not exist. Exit code 0.
#   NOT SIGNED IN  the Azure CLI has no signed-in account. Exit code 2.
#   NOT TORN DOWN  the deletion failed or the group still exists. Exit code 3.
#   REFUSED        the group exists without the workshop's tag, so provision.sh did not create it. Exit code 5.
# A usage error exits 64.

set -u
tag_value=software-factory-workshop
subscription=${AZURE_SUBSCRIPTION_ID:-}
resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}

usage() {
  echo "usage: $0 [--subscription <id>] [--resource-group <name>]" >&2
  exit 64
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --subscription) [ "$#" -ge 2 ] || usage; subscription=$2; shift 2 ;;
    --resource-group) [ "$#" -ge 2 ] || usage; resource_group=$2; shift 2 ;;
    *) usage ;;
  esac
done

# The Azure CLI on Windows ends its lines with a carriage return.
az_value() { az "$@" --output tsv | tr -d '\r'; }

if ! az account show --output none > /dev/null 2>&1; then
  echo "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
fi
[ -n "$subscription" ] || subscription=$(az_value account show --query id)
group_id="/subscriptions/$subscription/resourceGroups/$resource_group"

if [ "$(az_value group exists --name "$resource_group" --subscription "$subscription")" = true ]; then
  tag=$(az_value group show --name "$resource_group" --subscription "$subscription" --query tags.workshop)
  if [ "$tag" != "$tag_value" ]; then
    echo "REFUSED: $resource_group has no tag workshop=$tag_value, so provision.sh did not create it. Nothing was deleted."
    exit 5
  fi

  vaults=$(az_value keyvault list --resource-group "$resource_group" --subscription "$subscription" --query '[].name')
  registries=$(az_value acr list --resource-group "$resource_group" --subscription "$subscription" --query '[].loginServer')

  echo "deleting $resource_group and everything in it (this takes several minutes)"
  if ! az group delete --name "$resource_group" --subscription "$subscription" --yes; then
    echo "NOT TORN DOWN: 'az group delete' failed for $resource_group. Its output above says why."
    exit 3
  fi

  for vault in $vaults; do
    echo "purging soft-deleted key vault $vault"
    az keyvault purge --name "$vault" --subscription "$subscription" ||
      echo "WARNING: could not purge key vault $vault. 'az keyvault list-deleted' lists it."
  done
fi

if command -v docker > /dev/null; then
  for registry in ${registries:-}; do
    echo "signing Docker out of $registry"
    docker logout "$registry" > /dev/null 2>&1 || true
  done
fi

leftover=$(az_value role assignment list --all --subscription "$subscription" \
  --query "[?scope=='$group_id' || starts_with(scope, '$group_id/')].id")
for assignment in $leftover; do
  echo "removing role assignment $assignment"
  az role assignment delete --ids "$assignment" --subscription "$subscription"
done

if [ "$(az_value group exists --name "$resource_group" --subscription "$subscription")" = true ]; then
  echo "NOT TORN DOWN: $resource_group still exists"
  exit 3
fi
if [ -z "${vaults+set}" ]; then
  echo "TORN DOWN: $resource_group does not exist"
else
  echo "TORN DOWN: $resource_group deleted"
fi
