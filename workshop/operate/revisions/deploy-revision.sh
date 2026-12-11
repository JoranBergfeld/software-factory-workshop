#!/usr/bin/env bash
# Deploys one of the checkpoint's revisions of the Ordering API's checkout handler.
# See workshop/operate/README.md.
#
#   bash workshop/operate/revisions/deploy-revision.sh <revision> [--timeout <seconds>]
#
# A revision is a file in this folder, such as checkout-2.cs. The command copies it
# over src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs and
# runs the Deployment lab's deploy command, which expects the response of
# POST /api/orders/draft to name the revision: "revision":"<revision>".
# It prints what the deploy command prints and exits with its exit code: 0 when the
# revision is live. A revision this folder does not have exits 64 and changes nothing.
#
# ORDERING_HANDLER_PATH overrides the file the revision is copied to. The tests use it.

set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../.." && pwd)
handler=${ORDERING_HANDLER_PATH:-$root/src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs}

revision=${1:-}
[ $# -gt 0 ] && shift
case "$revision" in '' | *[!a-z0-9-]*) revision="" ;; esac
if [ -z "$revision" ] || [ ! -f "$here/$revision.cs" ]; then
  echo "usage: deploy-revision.sh <revision> [--timeout <seconds>]" >&2
  echo "the revisions are: $(cd "$here" && ls *.cs | sed 's/\.cs$//' | paste -s -d ' ' -)" >&2
  exit 64
fi

cp "$here/$revision.cs" "$handler"
echo "deploying $revision"
exec bash "$root/workshop/deploy/deployment/samples/deploy-checkout.sh" --expect "\"revision\":\"$revision\"" "$@"
