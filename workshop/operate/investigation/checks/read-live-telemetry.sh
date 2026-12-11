#!/usr/bin/env bash
# The live telemetry reader: the Azure variant of read-telemetry.sh, for the Azure
# walkthrough in workshop/operate/README.md (section Optional). It reads the 5xx alert
# from Azure Monitor, the requests and exceptions of ordering-api from Application
# Insights and its revisions from Azure Container Apps. It changes nothing in Azure.
#
#   bash workshop/operate/investigation/checks/read-live-telemetry.sh <folder> alert
#   bash workshop/operate/investigation/checks/read-live-telemetry.sh <folder> requests [--failed] [--endpoint <endpoint>] [--revision <revision>]
#   bash workshop/operate/investigation/checks/read-live-telemetry.sh <folder> exceptions [--operation <operation id>] [--revision <revision>]
#   bash workshop/operate/investigation/checks/read-live-telemetry.sh <folder> revisions
#
# alert writes <folder>/alert.json from the latest firing of the checkout-5xx alert
#   rule and prints it. NO ALERT (exit 1) means the rule has not fired in the last day.
# The other kinds need <folder>/alert.json. They read the requests, exceptions and
#   revisions from two hours before the alert window up to now, write them to
#   requests.json, exceptions.json and revisions.json in <folder>, and print them as
#   read-telemetry.sh does, with the same filters. The folder then holds what the agent
#   read, and the diagnosis check compares its citations with it.
# A revision is named as in workshop/operate/revisions/: checkout-3 for the Container Apps
#   revision ordering-api--checkout-3. Each request and exception carries the revision
#   that served it, from the service.version that checkout-revision.sh sets.
# Exit 2 is a usage error, or a folder with no alert.json.
#
# AZURE_RESOURCE_GROUP (default rg-software-factory-workshop) and AZURE_SUBSCRIPTION_ID
# choose the environment. Needs az and jq.

set -u
here=$(cd "$(dirname "$0")" && pwd)
app=ordering-api
insights=appi-eshop
rule=checkout-5xx
resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
subscription=${AZURE_SUBSCRIPTION_ID:-}
export AZURE_EXTENSION_USE_DYNAMIC_INSTALL=yes_without_prompt

usage() {
  sed -n '7,10p' "$0" | sed 's/^# \{0,1\}/usage: /' >&2
  exit 2
}

[ $# -ge 2 ] || usage
folder=${1%/}
kind=$2
case "$kind" in alert | requests | exceptions | revisions) ;; *) usage ;; esac
command -v jq > /dev/null || { echo "read-live-telemetry: jq is not installed" >&2; exit 2; }

scope=(--resource-group "$resource_group")
[ -z "$subscription" ] || scope+=(--subscription "$subscription")

if [ "$kind" = alert ]; then
  [ $# -eq 2 ] || usage
  [ -n "$subscription" ] || subscription=$(az account show --query id --output tsv | tr -d '\r')
  alerts=$(az rest --method get --url "https://management.azure.com/subscriptions/$subscription/providers/Microsoft.AlertsManagement/alerts?api-version=2019-05-05-preview&targetResourceGroup=$resource_group&timeRange=1d") || exit 2
  alert=$(printf '%s' "$alerts" | jq --arg rule "$rule" '
    [.value[] | select(.properties.essentials.alertRule | ascii_downcase | endswith("/" + $rule))]
    | sort_by(.properties.essentials.startDateTime) | last
    | if . == null then empty else
        .properties.essentials as $e
        | ($e.startDateTime | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z")) as $fired
        | {
            id: (.id | split("/") | last),
            name: "Checkout 5xx",
            severity: $e.severity,
            service: "ordering-api",
            endpoint: "POST /api/orders/draft",
            condition: "3 or more responses with a status of 500 to 599 within 5 minutes",
            firedAt: $fired,
            window: { from: ($fired | fromdateiso8601 - 300 | todate), to: $fired },
            monitorCondition: $e.monitorCondition,
            source: "azure"
          }
      end')
  if [ -z "$alert" ]; then
    echo "NO ALERT: the $rule alert rule in $resource_group has not fired in the last day. Alerts take a few minutes after the failures; run this again."
    exit 1
  fi
  mkdir -p "$folder"
  printf '%s\n' "$alert" > "$folder/alert.json"
  exec bash "$here/read-telemetry.sh" "$folder" alert
fi

[ -f "$folder/alert.json" ] || { echo "read-live-telemetry: $folder has no alert.json. Read the alert first: $0 $folder alert" >&2; exit 2; }
start=$(jq -r '.window.from | fromdateiso8601 - 7200 | todate' "$folder/alert.json" | tr -d '\r')
end=$(date -u +%Y-%m-%dT%H:%M:%SZ)

# Prints the rows of an Application Insights query as a JSON array of objects.
query() {
  az monitor app-insights query --app "$insights" "${scope[@]}" --analytics-query "$1" \
    --start-time "$start" --end-time "$end" --output json |
    jq '.tables[0] as $t | [$t.rows[] as $row | [range(0; $t.columns | length)] | map({($t.columns[.].name): $row[.]}) | add]'
}

revision_of='iif(isempty(application_Version), cloud_RoleInstance, application_Version)'
requests=$(query "requests
| where cloud_RoleName == '$app'
| extend verb = tostring(split(name, ' ')[0]), path = tostring(parse_url(url).Path)
| project timestamp, id, operationId = operation_Id, service = cloud_RoleName, revision = $revision_of,
  endpoint = strcat(verb, ' ', path), resultCode = toint(resultCode), durationMs = toint(duration), basketItems = int(null)
| order by timestamp asc") || exit 2
exceptions=$(query "exceptions
| where cloud_RoleName == '$app'
| project timestamp, id = itemId, operationId = operation_Id, service = cloud_RoleName, revision = $revision_of,
  type, message = iif(isempty(outerMessage), innermostMessage, outerMessage), method = iif(isempty(method), '-', method)
| order by timestamp asc") || exit 2
revisions=$(az containerapp revision list --name "$app" "${scope[@]}" --all --output json |
  jq --arg app "$app" '[.[] | {
      revision: (.name | ltrimstr($app + "--")),
      service: $app,
      deployedAt: (.properties.createdTime | sub("\\.[0-9]+"; "") | sub("\\+00:00$"; "Z")),
      rolloutClosedAt: null,
      retiredAt: null,
      active: ((.properties.trafficWeight // 0) > 0)
    }]') || exit 2

printf '%s\n' "$requests" > "$folder/requests.json"
printf '%s\n' "$exceptions" > "$folder/exceptions.json"
printf '%s\n' "$revisions" > "$folder/revisions.json"
exec bash "$here/read-telemetry.sh" "$folder" "$kind" "${@:3}"
