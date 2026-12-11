#!/usr/bin/env bash
# The triage schema gate. It checks a triage agent's output against
# triage-output.schema.json and only then changes the ticket's labels.
# See workshop/intake/triage/README.md.
#
#   bash workshop/intake/triage/checks/triage-gate.sh <ticket number> <output file> [--agent <name>]
#
# Valid and clear: needs-triage becomes ready-for-classification, and type:<type>
#   (and cross-cutting, when it is) are added. Exit 0.
# Valid and unclear: needs-triage becomes needs-info, and the agent's question is
#   posted for the reporter. Exit 0.
# Malformed: no state label advances. needs-triage is replaced by escalate to human,
#   and a record says what happened, what was tried and the decision needed. Exit 1.
# Every run leaves a provenance comment. Exit 2 is a usage error, or a ticket that is
# not eligible for triage (see workshop/escalation/eligible.sh), and changes nothing.
#
# Needs jq. TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
schema_name=workshop/intake/triage/checks/triage-output.schema.json

usage() {
  echo "usage: triage-gate.sh <ticket number> <output file> [--agent <name>]" >&2
  exit 2
}

[ $# -ge 2 ] || usage
ticket=$1
output_file=$2
shift 2
agent=triage
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) [ $# -ge 2 ] || usage; agent=$2; shift 2 ;;
    *) usage ;;
  esac
done
bash "$tracker" path "$ticket" > /dev/null || exit 2
# Triage runs only on a ticket that carries needs-triage and not escalate to human.
reason=$(bash "$here/../../../escalation/eligible.sh" "$ticket" triage) ||
  { echo "triage-gate: $reason" >&2; exit 2; }
command -v jq > /dev/null || { echo "triage-gate: jq is not installed" >&2; exit 2; }

before=()
while IFS= read -r label; do before+=("$label"); done < <(bash "$tracker" labels "$ticket")

join() {
  local IFS=,
  local joined="$*"
  echo "${joined//,/, }"
}

# Prints one line per rule the output breaks. Prints nothing for a valid output.
validate() {
  if [ ! -f "$output_file" ]; then
    echo "the output file $output_file does not exist"
    return
  fi
  if ! jq -s -e 'length == 1' "$output_file" > /dev/null 2>&1; then
    echo "the output is not valid JSON: the gate expects exactly one JSON object"
    return
  fi
  jq -r '
    def fields: ["type", "clarity", "crossCutting", "question", "rationale"];
    def text: type == "string" and length > 0;
    if type != "object" then "the output is not a JSON object"
    else
      (["type", "clarity", "crossCutting", "rationale"][] as $field | select(has($field) | not) | "\($field) is missing"),
      (keys[] | select(. as $key | fields | index($key) | not) | "\(.) is not a field of the triage output"),
      (select(has("type") and (.type | IN("bug", "feature", "chore") | not)) | "type must be one of bug, feature, chore"),
      (select(has("clarity") and (.clarity | IN("clear", "needs-info") | not)) | "clarity must be clear or needs-info"),
      (select(has("crossCutting") and (.crossCutting | type != "boolean")) | "crossCutting must be true or false"),
      (select(has("rationale") and (.rationale | text | not)) | "rationale must be a non-empty string"),
      (select(has("question") and (.question | text | not)) | "question must be a non-empty string"),
      (select(.clarity == "needs-info" and (has("question") | not)) | "question is required when clarity is needs-info")
    end
  ' "$output_file" | tr -d '\r'
}

value() {
  jq -r "$1" "$output_file" | tr -d '\r'
}

provenance() {
  local gate=$1 decision=$2 rationale=$3 digest
  digest="none"
  [ -f "$output_file" ] && digest="sha256:$(sha256sum "$output_file" | cut -d ' ' -f 1)"
  local after=()
  while IFS= read -r label; do after+=("$label"); done < <(bash "$tracker" labels "$ticket")
  {
    echo "Triage provenance."
    echo
    echo '```provenance'
    echo "activity: triage"
    echo "agent: $agent"
    echo "schema-gate: $gate"
    echo "decision: $decision"
    echo "labels-before: $(join "${before[@]}")"
    echo "labels-after: $(join "${after[@]}")"
    echo "output: $digest"
    echo "rationale: $(printf '%s' "$rationale" | tr '\n' ' ')"
    echo "at: ${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
    echo '```'
  } | bash "$tracker" comment "$ticket" triage-gate
}

problems=$(validate)

kept=()
for label in "${before[@]}"; do
  [ "$label" = needs-triage ] || kept+=("$label")
done

if [ -n "$problems" ]; then
  bash "$tracker" set-labels "$ticket" "escalate to human" "${kept[@]}"
  {
    echo "Escalated to a human by the triage schema gate."
    echo
    echo "What happened: the output of the agent \`$agent\` in \`$output_file\` failed the schema gate."
    echo
    printf '%s\n' "$problems" | sed 's/^/- /'
    echo
    echo "What was tried: the gate checked the output against \`$schema_name\`. No state label advanced: \`needs-triage\` was replaced by \`escalate to human\`."
    echo
    echo "Decision needed: set the type, whether the ticket is clear and whether it is cross-cutting by hand, or run the triage agent again. To run triage again, replace \`escalate to human\` with \`needs-triage\`."
  } | bash "$tracker" comment "$ticket" triage-gate
  provenance failed escalated "$(printf '%s\n' "$problems" | paste -s -d ';' - | sed 's/;/; /g')"
  echo "ticket $ticket: needs-triage -> escalate to human (schema gate failed)"
  printf '%s\n' "$problems" | sed 's/^/  /'
  exit 1
fi

type=$(value .type)
clarity=$(value .clarity)
cross_cutting=$(value .crossCutting)
rationale=$(value .rationale)

if [ "$clarity" = needs-info ]; then
  bash "$tracker" set-labels "$ticket" needs-info "${kept[@]}"
  {
    echo "Question for the reporter:"
    echo
    value .question
  } | bash "$tracker" comment "$ticket" "$agent"
  provenance passed needs-info "$rationale"
  echo "ticket $ticket: needs-triage -> needs-info"
  exit 0
fi

added=("type:$type")
[ "$cross_cutting" = true ] && added+=(cross-cutting)
bash "$tracker" set-labels "$ticket" ready-for-classification "${kept[@]}" "${added[@]}"
provenance passed ready-for-classification "$rationale"
echo "ticket $ticket: needs-triage -> ready-for-classification ($(join "${added[@]}"))"
