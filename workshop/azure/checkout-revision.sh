#!/usr/bin/env bash
# The checkout revisions on Azure, for the Azure walkthrough of the Operate lane
# (workshop/operate/README.md, section Optional). provision.sh builds checkout-2 and
# checkout-3 and deploys checkout-2. The walkthrough deploys checkout-3.
#
# Usage:
#   bash workshop/azure/checkout-revision.sh build <revision> [options]
#   bash workshop/azure/checkout-revision.sh deploy <revision> [options]
#
#   <revision>               a revision in workshop/operate/revisions/, such as checkout-2
#   --resource-group <name>  default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --subscription <id>      default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --timeout <seconds>      how long deploy waits for the revision to answer (default 300)
#
# build   copies the revision over the Ordering API's checkout handler, publishes an
#         image of the Ordering API tagged <revision> to the registry that ordering-api's
#         image comes from, and puts the handler back. It creates no revision.
# deploy  makes the Container Apps revision ordering-api--<revision> take all traffic.
#         It creates the revision from the image on first use and activates it after that.
#         Each revision it creates names itself in its telemetry (service.version) and sends
#         it to the environment's OpenTelemetry agent. Every other revision gets 0 traffic.
#         Then it waits until the revision answers the one-product checkout probe.
#
# Prints one result line:
#   BUILT: <image>                                        exit 0
#   DEPLOYED: ordering-api--<revision> takes 100% of traffic  exit 0
#   NOT BUILT or NOT DEPLOYED, with the reason            exit 1
# A usage error exits 64.
#
# Needs jq. ORDERING_HANDLER_PATH overrides the handler file; the tests use it.

set -u
cd "$(dirname "$0")/../.." || exit 1
here=workshop/azure
app=ordering-api
project=src/Ordering.API/Ordering.API.csproj
handler=${ORDERING_HANDLER_PATH:-src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs}

resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
subscription=${AZURE_SUBSCRIPTION_ID:-}
timeout=300

usage() {
  echo "usage: $0 build|deploy <revision> [--resource-group <name>] [--subscription <id>] [--timeout <seconds>]" >&2
  exit 64
}

[ "$#" -ge 2 ] || usage
action=$1
revision=$2
shift 2
case "$action" in build | deploy) ;; *) usage ;; esac
case "$revision" in '' | *[!a-z0-9-]*) usage ;; esac
[ -f "workshop/operate/revisions/$revision.cs" ] || {
  echo "$0: workshop/operate/revisions/ has no revision $revision" >&2
  usage
}
while [ "$#" -gt 0 ]; do
  case "$1" in
    --resource-group) [ "$#" -ge 2 ] || usage; resource_group=$2; shift 2 ;;
    --subscription) [ "$#" -ge 2 ] || usage; subscription=$2; shift 2 ;;
    --timeout) [ "$#" -ge 2 ] || usage; timeout=$2; shift 2 ;;
    *) usage ;;
  esac
done
case "$timeout" in '' | *[!0-9]*) usage ;; esac

scope=(--resource-group "$resource_group")
subscription_only=()
[ -z "$subscription" ] || subscription_only=(--subscription "$subscription")
scope+=("${subscription_only[@]}")

# The Azure CLI on Windows ends its lines with a carriage return.
az_value() { az "$@" --output tsv | tr -d '\r'; }

# The registry and repository of ordering-api's current image, from aspire deploy
# or an earlier deploy of this command: <server>/<repository>:<tag>.
image=$(az_value containerapp show --name "$app" "${scope[@]}" --query 'properties.template.containers[0].image')
image=${image%%@*}
server=${image%%/*}
repository=${image#*/}
repository=${repository%:*}
if [ -z "$image" ] || [ "$server" = "$image" ]; then
  if [ "$action" = build ]; then result="NOT BUILT"; else result="NOT DEPLOYED"; fi
  echo "$result: could not read the image of $app in $resource_group. Has provision.sh run?"
  exit 1
fi
target="$server/$repository:$revision"

if [ "$action" = build ]; then
  backup=$(mktemp)
  cp "$handler" "$backup"
  trap 'cp "$backup" "$handler"; rm -f "$backup"' EXIT
  cp "workshop/operate/revisions/$revision.cs" "$handler"
  echo "building $target"
  if ! az acr login --name "${server%%.*}" "${subscription_only[@]}" ||
    ! dotnet publish "$project" -c Release -t:PublishContainer \
      -p:ContainerRegistry="$server" -p:ContainerRepository="$repository" -p:ContainerImageTag="$revision"; then
    echo "NOT BUILT: $target. The output above says why."
    exit 1
  fi
  echo "BUILT: $target"
  exit 0
fi

name="$app--$revision"
if az containerapp revision show --name "$app" --revision "$name" "${scope[@]}" --query name --output none > /dev/null 2>&1; then
  echo "activating $name"
  az containerapp revision activate --name "$app" --revision "$name" "${scope[@]}" --output none
else
  echo "creating $name from $target"
  if ! az containerapp update --name "$app" "${scope[@]}" --image "$target" --revision-suffix "$revision" \
    --set-env-vars "OTEL_RESOURCE_ATTRIBUTES=service.version=$revision" \
    --remove-env-vars OTEL_EXPORTER_OTLP_ENDPOINT OTEL_EXPORTER_OTLP_PROTOCOL --output none; then
    echo "NOT DEPLOYED: could not create $name from $target. Was it built? bash $here/checkout-revision.sh build $revision"
    exit 1
  fi
fi

# All traffic to this revision, and 0 to every revision or rule that had some.
weights=("$name=100")
while IFS= read -r other; do
  [ -n "$other" ] && [ "$other" != "$name" ] && weights+=("$other=0")
done < <(az containerapp ingress traffic show --name "$app" "${scope[@]}" --output json |
  jq -r '.[] | select(.weight > 0) | if .latestRevision == true and .revisionName == null then "latest" else .revisionName end' | tr -d '\r')
if ! az containerapp ingress traffic set --name "$app" "${scope[@]}" --revision-weight "${weights[@]}" --output none; then
  echo "NOT DEPLOYED: could not move the traffic of $app to $name"
  exit 1
fi

if ! bash "$here/checkout-probe.sh" --revision "$name" "${scope[@]}" --timeout "$timeout"; then
  echo "NOT DEPLOYED: $name takes the traffic but does not answer the checkout probe"
  exit 1
fi
echo "DEPLOYED: $name takes 100% of traffic"
