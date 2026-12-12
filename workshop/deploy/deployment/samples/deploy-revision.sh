#!/usr/bin/env bash
# Starter deployment script for the Azure walkthrough (workshop/deploy/README.md).
#
# Deploys a revision of ordering-api, the checkout service, to the environment
# that workshop/azure/provision.sh created, and moves traffic between that
# revision and the one that served before it. Every change goes through the
# Azure CLI, so running the same command again gives the same result.
#
# Usage:
#   bash workshop/deploy/deployment/samples/deploy-revision.sh deploy --suffix <suffix> [--change <patch>] [--timeout <seconds>]
#        [--source <git revision>] [--project <project file>]
#   bash workshop/deploy/deployment/samples/deploy-revision.sh traffic --revision <name> --weight <0-100>
#   bash workshop/deploy/deployment/samples/deploy-revision.sh rollback --revision <name>
#
#   deploy    builds the Ordering API from the committed code, with <patch> applied
#             when --change is given, pushes the image to the environment's
#             container registry and creates the revision ordering-api--<suffix>.
#             The new revision gets no traffic: first the revision that serves is
#             given 100%, so traffic no longer follows the latest revision.
#   traffic   gives <name> <weight>% of the traffic and the revision that served
#             before it the rest.
#   rollback  gives the revision that served before <name> all the traffic and
#             deactivates <name>.
#
# deploy builds the committed code at HEAD of this repository. --source <git revision>
# builds another commit, read from $DEPLOY_REPOSITORY when it is set. --project names
# the project to build (default src/Ordering.API/Ordering.API.csproj).
# DEPLOY_APP names the container app (default ordering-api). The instructor
# demonstration uses these three to roll out the Catalog API (workshop/demo/README.md).
#
# Every command also takes --resource-group <name> (default $AZURE_RESOURCE_GROUP,
# else rg-software-factory-workshop) and --subscription <id> (default
# $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one).
#
# Prints one result line:
#   DEPLOYED / TRAFFIC / ROLLED BACK   the command did what it says. Exit code 0.
#   NOT SIGNED IN                      the Azure CLI has no signed-in account. Exit code 2.
#   NOT DEPLOYED / TRAFFIC NOT CHANGED / NOT ROLLED BACK
#                                      a step failed; the line says which. Exit code 3.
# A usage error exits 64.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
repository=${DEPLOY_REPOSITORY:-$(pwd)}
app=${DEPLOY_APP:-ordering-api}
project=app/js/checkout.js
source_revision=HEAD
resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
subscription=${AZURE_SUBSCRIPTION_ID:-}
suffix=""
change=""
revision=""
weight=""
timeout=300

usage() {
  sed -n '9,13p' "$0" | sed 's/^# *//' >&2
  exit 64
}

command=${1:-}
[ "$#" -gt 0 ] && shift
case "$command" in deploy | traffic | rollback) ;; *) usage ;; esac
while [ "$#" -gt 0 ]; do
  case "$1" in
    --suffix) [ "$#" -ge 2 ] || usage; suffix=$2; shift 2 ;;
    --change) [ "$#" -ge 2 ] || usage; change=$2; shift 2 ;;
    --revision) [ "$#" -ge 2 ] || usage; revision=$2; shift 2 ;;
    --weight) [ "$#" -ge 2 ] || usage; weight=$2; shift 2 ;;
    --timeout) [ "$#" -ge 2 ] || usage; timeout=$2; shift 2 ;;
    --source) [ "$#" -ge 2 ] || usage; source_revision=$2; shift 2 ;;
    --project) [ "$#" -ge 2 ] || usage; project=$2; shift 2 ;;
    --resource-group) [ "$#" -ge 2 ] || usage; resource_group=$2; shift 2 ;;
    --subscription) [ "$#" -ge 2 ] || usage; subscription=$2; shift 2 ;;
    *) usage ;;
  esac
done
case "$timeout" in '' | *[!0-9]*) usage ;; esac
case "$command" in
  deploy)
    case "$suffix" in '' | *[!a-z0-9-]*) usage ;; esac
    if [ -n "$change" ]; then
      [ -f "$change" ] || { echo "NOT DEPLOYED: the change $change does not exist"; exit 3; }
      change=$(cd "$(dirname "$change")" && pwd)/$(basename "$change")
    fi
    ;;
  traffic)
    [ -n "$revision" ] || usage
    case "$weight" in '' | *[!0-9]*) usage ;; esac
    [ "$weight" -le 100 ] || usage
    ;;
  rollback) [ -n "$revision" ] || usage ;;
esac

scope=(--resource-group "$resource_group")
[ -z "$subscription" ] || scope+=(--subscription "$subscription")
# The Azure CLI on Windows ends its lines with a carriage return.
az_value() { az "$@" --output tsv | tr -d '\r'; }

if ! az account show --output none > /dev/null 2>&1; then
  echo "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
fi

# Prints the active revision other than $1 with the most traffic: the one that served before.
previous_revision() {
  az_value containerapp revision list --name "$app" "${scope[@]}" \
    --query '[?properties.active].[name, properties.trafficWeight]' |
    awk -F '\t' -v skip="$1" '$1 != skip && $1 != "" { w = $2 + 0; if (best == "" || w > most) { best = $1; most = w } } END { print best }'
}

case "$command" in
  deploy)
    new_revision="$app--$suffix"
    serving=$(previous_revision "$new_revision")
    if [ -z "$serving" ]; then
      echo "NOT DEPLOYED: $app in $resource_group has no active revision. Run workshop/azure/provision.sh first."
      exit 3
    fi

    echo "1/4 $serving keeps 100% of the traffic while $new_revision starts"
    if ! az containerapp ingress traffic set --name "$app" "${scope[@]}" \
      --revision-weight latest=0 "$serving=100" --output none; then
      echo "NOT DEPLOYED: could not pin the traffic to $serving"
      exit 3
    fi

    if [ "$app" = ordering-api ] && [ "$source_revision" = HEAD ] && [ "$project" = app/js/checkout.js ]; then
      echo "2/4 packing the shop${change:+ with $(basename "$change")}"
    else
      echo "2/4 packing $project at $source_revision${change:+ with $(basename "$change")}"
    fi
    source_dir=$(mktemp -d)
    trap 'rm -rf "$source_dir"' EXIT
    if ! git -C "$repository" archive "$source_revision" | tar -x -C "$source_dir"; then
      echo "NOT DEPLOYED: $source_revision is not a commit of $repository"
      exit 3
    fi
    if [ -n "$change" ] && ! (cd "$source_dir" && git init -q && git apply "$change"); then
      echo "NOT DEPLOYED: $(basename "$change") does not apply to the committed code"
      exit 3
    fi
    registry=$(az_value acr list "${scope[@]}" --query '[0].name')
    server=$(az_value acr list "${scope[@]}" --query '[0].loginServer')
    image="$server/$app:$suffix"
    if [ -z "$registry" ] || ! az acr login --name "$registry" ${subscription:+--subscription "$subscription"} > /dev/null; then
      echo "NOT DEPLOYED: could not sign in to the container registry in $resource_group"
      exit 3
    fi
    if command -v shop-image > /dev/null 2>&1; then
      if ! shop-image "$source_dir" "$project"; then
        echo "NOT DEPLOYED: the image $image was not built. Its output above says why."
        exit 3
      fi
    elif ! az acr build --registry "$registry" --image "$app:$suffix" --file app/container.Dockerfile "$source_dir"; then
      echo "NOT DEPLOYED: the image $image was not built. Its output above says why."
      exit 3
    fi

    echo "3/4 creating $new_revision from $image"
    if ! az containerapp update --name "$app" "${scope[@]}" --image "$image" \
      --revision-suffix "$suffix" --output none; then
      echo "NOT DEPLOYED: could not create $new_revision"
      exit 3
    fi

    echo "4/4 waiting for $new_revision to run (at most $timeout s)"
    deadline=$((SECONDS + timeout))
    while :; do
      running=$(az_value containerapp revision show --name "$app" --revision "$new_revision" "${scope[@]}" \
        --query properties.runningState)
      case "$running" in
        Running | RunningAtMaxScale) break ;;
        Failed | Degraded)
          echo "NOT DEPLOYED: $new_revision is $running. 'az containerapp logs show --name $app --revision $new_revision ${scope[*]}' shows why. $serving keeps 100%."
          exit 3
          ;;
      esac
      if [ "$SECONDS" -ge "$deadline" ]; then
        echo "NOT DEPLOYED: $new_revision is not running after $timeout s (state: ${running:-unknown}). $serving keeps 100%."
        exit 3
      fi
      sleep 5
    done
    echo "DEPLOYED: $new_revision, image $image, 0% of traffic; $serving keeps 100%"
    ;;

  traffic)
    serving=$(previous_revision "$revision")
    if [ -z "$serving" ]; then
      echo "TRAFFIC NOT CHANGED: no other active revision of $app to share the traffic with"
      exit 3
    fi
    if ! az containerapp ingress traffic set --name "$app" "${scope[@]}" \
      --revision-weight "$revision=$weight" "$serving=$((100 - weight))" --output none; then
      echo "TRAFFIC NOT CHANGED: could not give $revision $weight%"
      exit 3
    fi
    echo "TRAFFIC: $revision $weight%, $serving $((100 - weight))%"
    ;;

  rollback)
    serving=$(previous_revision "$revision")
    if [ -z "$serving" ]; then
      echo "NOT ROLLED BACK: no other active revision of $app to go back to. $revision keeps its traffic."
      exit 3
    fi
    if ! az containerapp ingress traffic set --name "$app" "${scope[@]}" \
      --revision-weight "$serving=100" "$revision=0" --output none; then
      echo "NOT ROLLED BACK: could not give $serving all the traffic"
      exit 3
    fi
    if ! az containerapp revision deactivate --name "$app" --revision "$revision" "${scope[@]}" --output none; then
      echo "ROLLED BACK: $serving 100%, $revision 0% but still active; deactivate it by hand"
      exit 0
    fi
    echo "ROLLED BACK: $serving 100%, $revision 0% and deactivated"
    ;;
esac
