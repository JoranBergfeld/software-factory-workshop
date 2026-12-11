#!/usr/bin/env bash
# The Foundry classifier tool. It sends one triaged ticket and the team's planning-poker
# examples to a decision model deployed in Microsoft Foundry, asks for the decision in
# the output schema of foundry-classify.tool.json, adds the route by the routing rule,
# and writes the classification output the schema check checks.
# See workshop/intake/classification/README.md, "Optional".
#
#   bash workshop/intake/classification/samples/foundry-classify.sh <ticket> [--out <file>]
#   bash workshop/intake/classification/samples/foundry-classify.sh <ticket> --request
#   bash workshop/intake/classification/samples/foundry-classify.sh <ticket> --recorded <response file> [--out <file>]
#
# The output goes to workshop/tracker/runs/<ticket>-classification.json unless --out
# names another file. --request prints the request body and sends nothing. --recorded
# reads a saved chat completions response in place of calling Foundry.
#
# Calling Foundry needs three environment variables:
#   FOUNDRY_ENDPOINT     the resource endpoint, such as https://<resource>.services.ai.azure.com
#   FOUNDRY_API_KEY      a key of the resource
#   FOUNDRY_DEPLOYMENT   the name of the model deployment
#
# Exit 0 when it wrote a decision. Exit 1 when the call failed, or when the model's
# answer is not a decision: the answer is then written as it is, and the schema check
# escalates it. Exit 2 is a usage error, a missing variable, or a ticket that is not
# eligible for classification, and writes nothing.
#
# Needs jq and curl. TRACKER_DIR passes through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../../../.." && pwd)
tracker="$root/workshop/tracker/tracker.sh"
definition="$here/foundry-classify.tool.json"
examples="$here/../seed/planning-poker.md"

usage() {
  echo "usage: foundry-classify.sh <ticket> [--out <file> | --request | --recorded <response file>]" >&2
  exit 2
}

[ $# -ge 1 ] || usage
ticket=$1
shift
out="$root/workshop/tracker/runs/$ticket-classification.json"
mode=call
recorded=""
while [ $# -gt 0 ]; do
  case "$1" in
    --out) [ $# -ge 2 ] || usage; out=$2; shift 2 ;;
    --request) mode=request; shift ;;
    --recorded) [ $# -ge 2 ] || usage; mode=recorded; recorded=$2; shift 2 ;;
    *) usage ;;
  esac
done

command -v jq > /dev/null || { echo "foundry-classify: jq is not installed" >&2; exit 2; }
path=$(bash "$tracker" path "$ticket") || exit 2
reason=$(bash "$root/workshop/escalation/eligible.sh" "$ticket" classification) ||
  { echo "foundry-classify: $reason" >&2; exit 2; }

if [ "$mode" = call ]; then
  missing=()
  for name in FOUNDRY_ENDPOINT FOUNDRY_API_KEY FOUNDRY_DEPLOYMENT; do
    [ -n "${!name:-}" ] || missing+=("$name")
  done
  if [ ${#missing[@]} -gt 0 ]; then
    echo "foundry-classify: set ${missing[*]} to call Foundry. Nothing was written." >&2
    exit 2
  fi
  command -v curl > /dev/null || { echo "foundry-classify: curl is not installed" >&2; exit 2; }
fi

labels=$(bash "$tracker" labels "$ticket" | paste -s -d ',' - | sed 's/,/, /g')
cross_cutting=false
bash "$tracker" labels "$ticket" | grep -q -x -F cross-cutting && cross_cutting=true

instructions="You size one software ticket for a team that works on eShop, a .NET sample shop of several services. Compare the ticket with the team's planning-poker examples: the same type, the same services, the same kind of change. Predict its size as small, medium or large, in the sizes the team used. A change to a contract between services, or to code every service shares, is rarely small. List the ids of the examples you compared with, and give one or two sentences on why, naming what changes. Do not decide priority or route."

request() {
  jq -n \
    --arg model "${FOUNDRY_DEPLOYMENT:-}" \
    --arg instructions "$instructions" \
    --arg examples "$(tr -d '\r' < "$examples")" \
    --arg ticket "$(tr -d '\r' < "$path")" \
    --arg labels "$labels" \
    --slurpfile definition "$definition" '
    {
      model: $model,
      temperature: 0,
      messages: [
        { role: "system", content: ($instructions + "\n\n" + $examples) },
        { role: "user", content: ("Labels: " + $labels + "\n\n" + $ticket) }
      ],
      response_format: {
        type: "json_schema",
        json_schema: { name: "classification_decision", strict: true, schema: $definition[0].outputSchema }
      }
    }'
}

if [ "$mode" = request ]; then
  request
  exit 0
fi

if [ "$mode" = recorded ]; then
  [ -f "$recorded" ] || { echo "foundry-classify: no recorded response at $recorded" >&2; exit 2; }
  response=$(tr -d '\r' < "$recorded")
else
  if ! response=$(request | curl -sS --fail-with-body -X POST \
    "${FOUNDRY_ENDPOINT%/}/openai/v1/chat/completions" \
    -H "Content-Type: application/json" \
    -H "api-key: $FOUNDRY_API_KEY" \
    --data-binary @-); then
    echo "foundry-classify: the call to Foundry failed. Nothing was written." >&2
    printf '%s\n' "$response" >&2
    exit 1
  fi
fi

content=$(printf '%s' "$response" | jq -r '.choices[0].message.content // empty' 2> /dev/null)
if [ -z "$content" ]; then
  echo "foundry-classify: the response has no message content. Nothing was written." >&2
  exit 1
fi

mkdir -p "$(dirname "$out")"
# The route is the routing rule's, not the model's: build for small work that is not
# cross-cutting, spec for every other ticket.
if decision=$(printf '%s' "$content" | jq -e --argjson cross "$cross_cutting" '
    select(type == "object" and (.size | type == "string"))
    | {size, route: (if .size == "small" and ($cross | not) then "build" else "spec" end)}
      + (if has("examples") then {examples} else {} end) + {rationale}' 2> /dev/null); then
  printf '%s\n' "$decision" > "$out"
  echo "ticket $ticket: Foundry predicted size:$(printf '%s' "$decision" | jq -r .size), route $(printf '%s' "$decision" | jq -r .route). Wrote $out"
  exit 0
fi

printf '%s\n' "$content" > "$out"
echo "foundry-classify: the model's answer is not a decision. Wrote it as it is to $out for the schema check." >&2
exit 1
