#!/usr/bin/env bash
# The diagnosis check. It checks the incident-response agent's diagnosis against the
# incident's captured telemetry, and only then proposes a rollback.
# See workshop/operate/investigation/README.md.
#
#   bash workshop/operate/investigation/checks/diagnosis-check.sh <incident number> <diagnosis file>
#
# Conclusive, and every citation holds: ready-for-investigation becomes
#   rollback-proposed, and the incident records the endpoint, the active revision
#   and the known-good revision to restore. Exit 0.
# Inconclusive, malformed, or a citation that does not hold: ready-for-investigation
#   becomes escalate to human, with a record of what happened, what was tried and the
#   decision needed. No rollback is proposed. Exit 1.
# Exit 2 is a usage error and changes nothing.
#
# Needs jq. INCIDENTS_DIR and TRACKER_NOW pass through to the incident record.

set -u
here=$(cd "$(dirname "$0")" && pwd)
operate="$here/../.."
incident() { bash "$operate/incident.sh" "$@"; }

[ $# -eq 2 ] || { echo "usage: diagnosis-check.sh <incident number> <diagnosis file>" >&2; exit 2; }
number=$1
diagnosis=$2
command -v jq > /dev/null || { echo "diagnosis-check: jq is not installed" >&2; exit 2; }
incident path "$number" > /dev/null || exit 2
telemetry=$(incident field "$number" telemetry)
[ -f "$telemetry/requests.json" ] || { echo "diagnosis-check: incident $number has no telemetry folder" >&2; exit 2; }

# Prints one line per rule the diagnosis breaks. Prints nothing when every rule holds.
validate() {
  if [ ! -f "$diagnosis" ]; then
    echo "the diagnosis file $diagnosis does not exist"
    return
  fi
  if ! jq -s -e 'length == 1 and (.[0] | type == "object")' "$diagnosis" > /dev/null 2>&1; then
    echo "the diagnosis is not valid JSON: the check expects exactly one JSON object"
    return
  fi
  jq -r \
    --slurpfile requests "$telemetry/requests.json" \
    --slurpfile exceptions "$telemetry/exceptions.json" \
    --slurpfile revisions "$telemetry/revisions.json" '
    def text: type == "string" and length > 0;
    def fields: ["conclusive", "service", "endpoint", "activeRevision", "knownGoodRevision",
                 "failingRequests", "exceptions", "rationale", "question"];
    $requests[0] as $requests | $exceptions[0] as $exceptions | $revisions[0] as $revisions |
    ($revisions | map(select(.active)) | first | .revision) as $active |
    (keys[] | select(. as $key | fields | index($key) | not) | "\(.) is not a field of the diagnosis"),
    (select(.conclusive | type != "boolean") | "conclusive must be true or false"),
    (select(.rationale | text | not) | "rationale must be a non-empty string"),
    if .conclusive != true then empty else
      (["service", "endpoint", "activeRevision", "knownGoodRevision"][] as $field
        | select(.[$field] | text | not) | "\($field) must be a non-empty string"),
      (select((.failingRequests | type) != "array" or (.failingRequests | length) == 0)
        | "failingRequests must cite at least one request"),
      (select((.exceptions | type) != "array" or (.exceptions | length) == 0)
        | "exceptions must cite at least one exception that links to a failing request"),
      . as $d |
      (($d.failingRequests // [] | if type == "array" then .[] else empty end) as $id
        | ($requests | map(select(.id == $id)) | first) as $request
        | if $request == null then "\($id) is not a request in the telemetry"
          else
            (select($request.resultCode < 500) | "\($id) answered \($request.resultCode), which is not a failure"),
            (select($request.endpoint != $d.endpoint) | "\($id) is on \($request.endpoint), not \($d.endpoint)"),
            (select($request.service != $d.service) | "\($id) is on \($request.service), not \($d.service)"),
            (select($request.revision != $d.activeRevision) | "\($id) was served by \($request.revision), not \($d.activeRevision)")
          end),
      ((($d.failingRequests // []) as $cited
        | [$requests[] | select(.id as $id | $cited | index($id)) | .operationId]) as $operations
      | ($d.exceptions // [] | if type == "array" then .[] else empty end) as $id
        | ($exceptions | map(select(.id == $id)) | first) as $exception
        | if $exception == null then "\($id) is not an exception in the telemetry"
          elif ($operations | index($exception.operationId)) == null
          then "\($id) does not belong to any cited failing request"
          else empty end),
      (select($d.activeRevision | text) | select($d.activeRevision != $active)
        | "activeRevision \($d.activeRevision) is not the active revision, \($active)"),
      (select($d.knownGoodRevision | text) | $d.knownGoodRevision as $good
        | [$requests[] | select(.revision == $good and .endpoint == $d.endpoint)] as $served
        | if $good == $active then "\($good) is not known-good: it is the active revision"
          elif ($revisions | map(.revision) | index($good)) == null then "\($good) is not known-good: it is not in the revision history"
          elif ($served | map(select(.resultCode >= 500)) | length) > 0
          then "\($good) is not known-good: it answered \($d.endpoint) with a status of 500 or more"
          elif ($served | map(select(.resultCode >= 200 and .resultCode < 300)) | length) == 0
          then "\($good) is not known-good: the telemetry has no successful request to \($d.endpoint) on it"
          else empty end)
    end
  ' "$diagnosis" | tr -d '\r'
}

value() {
  jq -r "$1 // empty" "$diagnosis" | tr -d '\r'
}

problems=$(validate)

escalate() {
  incident escalate "$number" investigation ready-for-investigation "$1" \
    "the incident-response agent read the captured telemetry in \`$telemetry\` and wrote \`$diagnosis\`. The diagnosis check compared it with the telemetry and proposed no rollback." \
    "$2 To investigate again, replace \`escalate to human\` with \`ready-for-investigation\`."
}

if [ -n "$problems" ]; then
  escalate "the diagnosis failed the diagnosis check:

$(printf '%s\n' "$problems" | sed 's/^/- /')" \
    "trace the alert by hand, or correct the diagnosis and run the check again."
  echo "incident $number: ready-for-investigation -> escalate to human (diagnosis check failed)"
  printf '%s\n' "$problems" | sed 's/^/  /'
  exit 1
fi

if [ "$(value .conclusive)" != true ]; then
  question=$(value .question)
  escalate "the agent found the evidence inconclusive: $(value .rationale)" \
    "${question:-decide what caused the alert and which recovery action to take.}"
  echo "incident $number: ready-for-investigation -> escalate to human (inconclusive)"
  exit 1
fi

service=$(value .service)
endpoint=$(value .endpoint)
active=$(value .activeRevision)
good=$(value .knownGoodRevision)

kept=()
while IFS= read -r label; do
  [ "$label" = ready-for-investigation ] || kept+=("$label")
done < <(incident labels "$number")
incident set-labels "$number" rollback-proposed "${kept[@]}"
incident set-field "$number" service "$service"
incident set-field "$number" endpoint "$endpoint"
incident set-field "$number" active-revision "$active"
incident set-field "$number" known-good-revision "$good"
incident set-field "$number" diagnosis "$diagnosis"
{
  echo "Diagnosis: \`$endpoint\` on \`$service\` fails on revision $active."
  echo
  value .rationale
  echo
  echo "Failing requests: $(jq -r '.failingRequests | join(", ")' "$diagnosis" | tr -d '\r')"
  echo
  echo "Exceptions: $(jq -r '.exceptions | join(", ")' "$diagnosis" | tr -d '\r')"
  echo
  echo "Telemetry: \`$telemetry\`. Diagnosis: \`$diagnosis\`."
  echo
  echo "Proposed mitigation: restore $good on $service."
  echo
  echo "To approve, a person replaces \`rollback-proposed\` with \`rollback-approved\`."
} | incident comment "$number" investigation
echo "incident $number: ready-for-investigation -> rollback-proposed (restore $good on $service)"
