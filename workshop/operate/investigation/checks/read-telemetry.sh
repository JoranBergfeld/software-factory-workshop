#!/usr/bin/env bash
# The telemetry reader. It reads captured telemetry: one folder with alert.json,
# requests.json, exceptions.json and revisions.json. It changes nothing.
# See workshop/operate/investigation/README.md.
#
#   bash workshop/operate/investigation/checks/read-telemetry.sh <folder> alert
#   bash workshop/operate/investigation/checks/read-telemetry.sh <folder> requests [--failed] [--endpoint <endpoint>] [--revision <revision>]
#   bash workshop/operate/investigation/checks/read-telemetry.sh <folder> exceptions [--operation <operation id>] [--revision <revision>]
#   bash workshop/operate/investigation/checks/read-telemetry.sh <folder> revisions
#
# Prints one line per record, oldest first, with the fields separated by two spaces:
#   requests    timestamp  id  operationId  revision  endpoint  resultCode  durationMs  basketItems
#   exceptions  timestamp  id  operationId  revision  type  method  message
#   revisions   revision  deployedAt  rolloutClosedAt  retiredAt  active|retired
# --failed keeps requests with a status of 500 or more. Exit 2 is a usage error.
#
# Needs jq.

set -u

usage() {
  sed -n '6,9p' "$0" | sed 's/^# \{0,1\}/usage: /' >&2
  exit 2
}

[ $# -ge 2 ] || usage
folder=${1%/}
kind=$2
shift 2
[ -f "$folder/alert.json" ] || { echo "read-telemetry: $folder has no alert.json" >&2; exit 2; }
command -v jq > /dev/null || { echo "read-telemetry: jq is not installed" >&2; exit 2; }

failed=false endpoint="" revision="" operation=""
while [ $# -gt 0 ]; do
  case "$1" in
    --failed) failed=true; shift ;;
    --endpoint) [ $# -ge 2 ] || usage; endpoint=$2; shift 2 ;;
    --revision) [ $# -ge 2 ] || usage; revision=$2; shift 2 ;;
    --operation) [ $# -ge 2 ] || usage; operation=$2; shift 2 ;;
    *) usage ;;
  esac
done

case "$kind" in
  alert)
    jq -r 'to_entries[] | "\(.key): \(.value | if type == "object" then tojson else tostring end)"' "$folder/alert.json"
    ;;
  requests)
    jq -r --argjson failed "$failed" --arg endpoint "$endpoint" --arg revision "$revision" '
      sort_by(.timestamp)[]
      | select(($failed | not) or .resultCode >= 500)
      | select($endpoint == "" or .endpoint == $endpoint)
      | select($revision == "" or .revision == $revision)
      | [.timestamp, .id, .operationId, .revision, .endpoint, .resultCode, .durationMs, (.basketItems // "-")]
      | map(tostring) | join("  ")' "$folder/requests.json"
    ;;
  exceptions)
    jq -r --arg operation "$operation" --arg revision "$revision" '
      sort_by(.timestamp)[]
      | select($operation == "" or .operationId == $operation)
      | select($revision == "" or .revision == $revision)
      | [.timestamp, .id, .operationId, .revision, .type, .method, .message] | join("  ")' "$folder/exceptions.json"
    ;;
  revisions)
    jq -r 'sort_by(.deployedAt)[]
      | [.revision, .deployedAt, (.rolloutClosedAt // "-"), (.retiredAt // "-"), (if .active then "active" else "retired" end)]
      | join("  ")' "$folder/revisions.json"
    ;;
  *) usage ;;
esac | tr -d '\r'
