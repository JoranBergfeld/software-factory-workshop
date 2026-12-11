#!/usr/bin/env bash
# Connects the demo environment in Azure to the demo repository on GitHub, for the last
# part of the instructor demonstration (workshop/demo/README.md). Run it once after
# workshop/azure/provision.sh, from the demo repository's checkout, signed in with
# `az login` and `gh auth login`. Safe to run again.
#
#   DEMO_DISPATCH_TOKEN=<token> bash workshop/demo/connect-azure.sh --repo <owner>/<name>
#        [--resource-group <name>] [--subscription <id>]
#
# 1. The identity the Deploy and Operate workflows sign in as: the app registration
#    eshop-factory-demo, its service principal, and a federated credential for the
#    repository's main branch, so GitHub Actions signs in with OpenID Connect and no
#    Azure secret is stored.
# 2. Its roles on the resource group, as provision.sh grants an assignee: Container Apps
#    Contributor, AcrPush, Monitoring Reader and Log Analytics Reader.
# 3. The Catalog API, which the demonstration's change rolls out: multiple revision mode,
#    so two revisions split traffic, and external ingress, so the catalog probe reaches
#    each revision from a GitHub runner.
# 4. The alert relay: the Logic App la-checkout-dispatch, which sends the
#    repository_dispatch event checkout-5xx to the repository, added to the action group
#    ag-checkout of the checkout-5xx alert. It holds DEMO_DISPATCH_TOKEN, a fine-grained
#    token with Contents read and write on the repository only.
# 5. The repository's secrets AZURE_CLIENT_ID, AZURE_TENANT_ID and AZURE_SUBSCRIPTION_ID,
#    and its variable AZURE_RESOURCE_GROUP.
#
# Prints one result line:
#   CONNECTED      every step is in place. Exit code 0.
#   NOT SIGNED IN  the Azure CLI has no signed-in account. Nothing changed. Exit code 2.
#   NOT CONNECTED  a step failed; the line names it. Exit code 3.
# A usage error, or no DEMO_DISPATCH_TOKEN, exits 64.

set -u -o pipefail
resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
subscription=${AZURE_SUBSCRIPTION_ID:-}
repo=""
name=eshop-factory-demo
relay=la-checkout-dispatch
receiver=github-dispatch
action_group=ag-checkout

usage() {
  echo "usage: DEMO_DISPATCH_TOKEN=<token> $0 --repo <owner>/<name> [--resource-group <name>] [--subscription <id>]" >&2
  exit 64
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --repo) [ "$#" -ge 2 ] || usage; repo=$2; shift 2 ;;
    --resource-group) [ "$#" -ge 2 ] || usage; resource_group=$2; shift 2 ;;
    --subscription) [ "$#" -ge 2 ] || usage; subscription=$2; shift 2 ;;
    *) usage ;;
  esac
done
printf '%s\n' "$repo" | grep -q -x -E '[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+' || usage
[ -n "${DEMO_DISPATCH_TOKEN:-}" ] || { echo "connect-azure: set DEMO_DISPATCH_TOKEN to a token with Contents read and write on $repo" >&2; usage; }
command -v jq > /dev/null || { echo "connect-azure: jq is not installed" >&2; exit 64; }

scope=(--resource-group "$resource_group")
sub=()
[ -z "$subscription" ] || { scope+=(--subscription "$subscription"); sub=(--subscription "$subscription"); }
az_value() { az "$@" --output tsv | tr -d '\r'; }
failed() {
  echo "NOT CONNECTED: $1"
  exit 3
}

if ! az account show "${sub[@]}" --output none > /dev/null 2>&1; then
  echo "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
fi
subscription=$(az_value account show "${sub[@]}" --query id)
tenant=$(az_value account show "${sub[@]}" --query tenantId)
group_id=$(az_value group show --name "$resource_group" "${sub[@]}" --query id) ||
  failed "the resource group $resource_group does not exist. Run workshop/azure/provision.sh first."

files=$(mktemp -d)
trap 'rm -rf "$files"' EXIT
chmod 700 "$files"

echo "1/5 the identity $name, signed in from $repo's main branch"
app_id=$(az_value ad app list --display-name "$name" --query '[0].appId')
[ -n "$app_id" ] || app_id=$(az_value ad app create --display-name "$name" --query appId) || failed "could not create the app registration $name"
sp_id=$(az_value ad sp list --filter "appId eq '$app_id'" --query '[0].id')
[ -n "$sp_id" ] || sp_id=$(az_value ad sp create --id "$app_id" --query id) || failed "could not create the service principal of $name"
if [ -z "$(az_value ad app federated-credential list --id "$app_id" --query "[?name=='demo-main'].name")" ]; then
  jq -n --arg subject "repo:$repo:ref:refs/heads/main" '{
    name: "demo-main",
    issuer: "https://token.actions.githubusercontent.com",
    subject: $subject,
    audiences: ["api://AzureADTokenExchange"]
  }' > "$files/federated.json"
  az ad app federated-credential create --id "$app_id" --parameters "@$files/federated.json" --output none ||
    failed "could not add the federated credential for $repo"
fi

echo "2/5 the roles of $name on $resource_group"
for role in "Container Apps Contributor" AcrPush "Monitoring Reader" "Log Analytics Reader"; do
  if [ -z "$(az_value role assignment list --assignee "$sp_id" --role "$role" --scope "$group_id" --query '[0].id')" ]; then
    az role assignment create --assignee-object-id "$sp_id" --assignee-principal-type ServicePrincipal \
      --role "$role" --scope "$group_id" --output none || failed "could not grant $role to $name"
  fi
done

echo "3/5 catalog-api: multiple revision mode and external ingress"
az containerapp revision set-mode --name catalog-api "${scope[@]}" --mode multiple --output none ||
  failed "could not set catalog-api to multiple revision mode"
az containerapp ingress update --name catalog-api "${scope[@]}" --type external --output none ||
  failed "could not give catalog-api external ingress"

echo "4/5 the alert relay $relay, called by $action_group"
location=$(az_value group show --name "$resource_group" "${sub[@]}" --query location)
jq -n --arg repository "$repo" --arg token "$DEMO_DISPATCH_TOKEN" '{
  definition: {
    "$schema": "https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#",
    contentVersion: "1.0.0.0",
    parameters: { repository: { type: "String" }, token: { type: "SecureString" } },
    triggers: { manual: { type: "Request", kind: "Http", inputs: { schema: {} } } },
    actions: {
      dispatch: {
        type: "Http",
        runAfter: {},
        inputs: {
          method: "POST",
          uri: "@{concat('"'"'https://api.github.com/repos/'"'"', parameters('"'"'repository'"'"'), '"'"'/dispatches'"'"')}",
          headers: {
            Accept: "application/vnd.github+json",
            Authorization: "@{concat('"'"'Bearer '"'"', parameters('"'"'token'"'"'))}",
            "User-Agent": "eshop-factory-demo"
          },
          body: { event_type: "checkout-5xx" }
        }
      }
    },
    outputs: {}
  },
  parameters: { repository: { value: $repository }, token: { value: $token } }
}' > "$files/relay.json"
relay_id=$(az_value resource create "${scope[@]}" --resource-type Microsoft.Logic/workflows --name "$relay" \
  --location "$location" --properties "@$files/relay.json" --query id) || failed "could not create the Logic App $relay"
rm -f "$files/relay.json"
if [ "$(az_value monitor action-group show --name "$action_group" "${scope[@]}" --query "length(logicAppReceivers[?name=='$receiver'])")" != 1 ]; then
  callback=$(az_value rest --method post --url "https://management.azure.com$relay_id/triggers/manual/listCallbackUrl?api-version=2016-06-01" --query value) ||
    failed "could not read the address of $relay"
  az monitor action-group update --name "$action_group" "${scope[@]}" \
    --add-action logicapp "$receiver" "$relay_id" "$callback" usecommonalertschema --output none ||
    failed "could not add $relay to $action_group"
fi

echo "5/5 the secrets and the variable of $repo"
gh secret set AZURE_CLIENT_ID --repo "$repo" --body "$app_id" || failed "could not set the secret AZURE_CLIENT_ID"
gh secret set AZURE_TENANT_ID --repo "$repo" --body "$tenant" || failed "could not set the secret AZURE_TENANT_ID"
gh secret set AZURE_SUBSCRIPTION_ID --repo "$repo" --body "$subscription" || failed "could not set the secret AZURE_SUBSCRIPTION_ID"
gh variable set AZURE_RESOURCE_GROUP --repo "$repo" --body "$resource_group" || failed "could not set the variable AZURE_RESOURCE_GROUP"

echo "CONNECTED: $repo signs in to $resource_group as $name, and the checkout-5xx alert starts its Operate workflow"
