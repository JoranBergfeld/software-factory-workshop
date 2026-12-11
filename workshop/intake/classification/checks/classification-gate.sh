#!/usr/bin/env bash
# The classification schema gate. It checks a classification agent's output against
# classification-output.schema.json and only then changes the ticket's labels.
# See workshop/intake/classification/README.md.
#
#   bash workshop/intake/classification/checks/classification-gate.sh <ticket number> <output file> [--agent <name>]
#
# It runs only on a ticket eligible for classification (see workshop/escalation/eligible.sh):
# one with ready-for-classification and without escalate to human. On any other ticket,
# such as one on needs-info, it changes nothing and exits 2.
# Valid: ready-for-classification becomes size:<size> and one route label,
#   ready-for-build for a small ticket that is not cross-cutting and ready-for-spec for
#   everything else. The agent's prediction is posted as its comment. Exit 0.
# Malformed, or a route that breaks the routing rule: no state label advances.
#   ready-for-classification is replaced by escalate to human, and a record says what
#   happened, what was tried and the decision needed. Exit 1.
# Every run on a ticket with ready-for-classification leaves a provenance comment.
# Exit 2 is a usage error or a ticket that is not eligible, and changes nothing.
#
# Needs jq. TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
schema_name=workshop/intake/classification/checks/classification-output.schema.json

usage() {
  echo "usage: classification-gate.sh <ticket number> <output file> [--agent <name>]" >&2
  exit 2
}

[ $# -ge 2 ] || usage
ticket=$1
output_file=$2
shift 2
agent=classification
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) [ $# -ge 2 ] || usage; agent=$2; shift 2 ;;
    *) usage ;;
  esac
done
bash "$tracker" path "$ticket" > /dev/null || exit 2
# Classification runs only on a ticket that carries ready-for-classification and not
# escalate to human. A ticket on needs-info is not classified.
reason=$(bash "$here/../../../escalation/eligible.sh" "$ticket" classification) ||
  { echo "classification-gate: $reason Nothing changed." >&2; exit 2; }
command -v jq > /dev/null || { echo "classification-gate: jq is not installed" >&2; exit 2; }

before=()
while IFS= read -r label; do before+=("$label"); done < <(bash "$tracker" labels "$ticket")

join() {
  local IFS=,
  local joined="$*"
  echo "${joined//,/, }"
}

value() {
  jq -r "$1" "$output_file" | tr -d '\r'
}

provenance() {
  local gate=$1 decision=$2 predicted=$3 rationale=$4 digest
  digest="none"
  [ -f "$output_file" ] && digest="sha256:$(sha256sum "$output_file" | cut -d ' ' -f 1)"
  local after=()
  while IFS= read -r label; do after+=("$label"); done < <(bash "$tracker" labels "$ticket")
  {
    echo "Classification provenance."
    echo
    echo '```provenance'
    echo "activity: classification"
    echo "agent: $agent"
    echo "schema-gate: $gate"
    echo "decision: $decision"
    echo "size: $predicted"
    echo "labels-before: $(join "${before[@]}")"
    echo "labels-after: $(join "${after[@]}")"
    echo "output: $digest"
    echo "rationale: $(printf '%s' "$rationale" | tr '\n' ' ')"
    echo "at: ${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
    echo '```'
  } | bash "$tracker" comment "$ticket" classification-gate
}

cross_cutting=false
for label in "${before[@]}"; do
  [ "$label" = cross-cutting ] && cross_cutting=true
done

# Prints one line per rule the output breaks. Prints nothing for a valid output.
# The routing rule is checked here too: small work that is not cross-cutting goes to
# build, and everything else goes to spec.
validate() {
  if [ ! -f "$output_file" ]; then
    echo "the output file $output_file does not exist"
    return
  fi
  if ! jq -s -e 'length == 1' "$output_file" > /dev/null 2>&1; then
    echo "the output is not valid JSON: the gate expects exactly one JSON object"
    return
  fi
  jq -r --argjson crossCutting "$cross_cutting" '
    def fields: ["size", "route", "examples", "rationale"];
    def text: type == "string" and length > 0;
    if type != "object" then "the output is not a JSON object"
    else
      (["size", "route", "rationale"][] as $field | select(has($field) | not) | "\($field) is missing"),
      (keys[] | select(. as $key | fields | index($key) | not) | "\(.) is not a field of the classification output"),
      (select(has("size") and (.size | IN("small", "medium", "large") | not)) | "size must be one of small, medium, large"),
      (select(has("route") and (.route | IN("build", "spec") | not)) | "route must be build or spec"),
      (select(has("examples") and ((.examples | type) != "array" or any(.examples[]; text | not))) | "examples must be a list of example ids"),
      (select(has("rationale") and (.rationale | text | not)) | "rationale must be a non-empty string"),
      (select(.route == "build" and $crossCutting) | "route must be spec for a cross-cutting ticket"),
      (select(.route == "build" and (.size | IN("medium", "large"))) | "route must be spec when the size is \(.size)"),
      (select(.route == "spec" and .size == "small" and ($crossCutting | not)) | "route must be build for a small ticket that is not cross-cutting")
    end
  ' "$output_file" | tr -d '\r'
}

problems=$(validate)

kept=()
for label in "${before[@]}"; do
  [ "$label" = ready-for-classification ] || kept+=("$label")
done

if [ -n "$problems" ]; then
  bash "$tracker" set-labels "$ticket" "escalate to human" "${kept[@]}"
  {
    echo "Escalated to a human by the classification schema gate."
    echo
    echo "What happened: the output of the agent \`$agent\` in \`$output_file\` failed the schema gate."
    echo
    printf '%s\n' "$problems" | sed 's/^/- /'
    echo
    echo "What was tried: the gate checked the output against \`$schema_name\` and the routing rule. No state label advanced and no size label was set: \`ready-for-classification\` was replaced by \`escalate to human\`."
    echo
    echo "Decision needed: set the size and the route by hand, or run the classification agent again. To run classification again, replace \`escalate to human\` with \`ready-for-classification\`."
  } | bash "$tracker" comment "$ticket" classification-gate
  provenance failed escalated none "$(printf '%s\n' "$problems" | paste -s -d ';' - | sed 's/;/; /g')"
  echo "ticket $ticket: ready-for-classification -> escalate to human (schema gate failed)"
  printf '%s\n' "$problems" | sed 's/^/  /'
  exit 1
fi

size=$(value .size)
route=$(value .route)
rationale=$(value .rationale)
examples=$(value '(.examples // []) | join(", ")')
route_label=ready-for-$route

bash "$tracker" set-labels "$ticket" "$route_label" "${kept[@]}" "size:$size"
{
  echo "Size prediction: $size"
  echo
  echo "Route: $route"
  echo
  echo "Examples: ${examples:-none}"
  echo
  echo "Rationale: $rationale"
} | bash "$tracker" comment "$ticket" "$agent"
provenance passed "$route_label" "$size" "$rationale"
echo "ticket $ticket: ready-for-classification -> $route_label (size:$size)"
