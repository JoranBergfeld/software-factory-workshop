#!/usr/bin/env bash
# The checkout revisions for the Azure walkthrough of the Operate lane
# (workshop/operate/README.md, section Optional).
#
# Usage:
#   bash workshop/azure/checkout-revision.sh build <revision> [options]
#   bash workshop/azure/checkout-revision.sh deploy <revision> [options]
#
#   <revision>               a file in workshop/operate/revisions/, such as checkout-2
#   --resource-group <name>  recorded on the result line. Default $AZURE_RESOURCE_GROUP,
#                            else rg-software-factory-workshop
#   --subscription <id>      accepted, and unused. The files do not go to a registry.
#   --timeout <seconds>      accepted, and unused. Deploy does not wait on a probe.
#
# build   checks the revision file. It copies nothing and calls no Azure command.
# deploy  copies the revision over the checkout file. The two-product smoke then
#         sees that file. checkout-3 fails the smoke. checkout-2 passes it.
#         There is no container image and no traffic weight.
#
# Prints one result line:
#   BUILT: workshop/operate/revisions/<revision>.js     exit 0
#   DEPLOYED: <revision> is the checkout file           exit 0
#   NOT DEPLOYED, with the reason                       exit 1
# A usage error exits 64.
#
# SHOP_CHECKOUT_PATH, or ORDERING_HANDLER_PATH, overrides the file deploy writes.
# The tests use it.

set -u
cd "$(dirname "$0")/../.." || exit 1
handler=${SHOP_CHECKOUT_PATH:-${ORDERING_HANDLER_PATH:-app/js/checkout.js}}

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
source=workshop/operate/revisions/$revision.js
[ -f "$source" ] || {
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
# subscription is unused. Naming it keeps the option in the usage line.
: "$subscription"

if [ "$action" = build ]; then
  echo "BUILT: $source"
  exit 0
fi

echo "publishing $revision over $handler in $resource_group"
if ! cp "$source" "$handler"; then
  echo "NOT DEPLOYED: could not write $handler"
  exit 1
fi
echo "DEPLOYED: $revision is the checkout file. The two-product smoke reads it."
