#!/usr/bin/env bash
# The findings check. It checks the review agent's output against
# review-findings.schema.json and only then records the findings on the ticket, where
# the merge gate reads them. See workshop/review/review/README.md.
#
#   bash workshop/review/review/checks/record-findings.sh <ticket number> <output file> [--agent <name>]
#
# Valid: adds a comment from review-findings with a fenced findings block for the
#   candidate's current revision, and the findings under it. No label changes: the
#   merge gate decides. Exit 0.
# Malformed: no findings are recorded. ready-for-review is replaced by escalate to
#   human, and a record says what happened, what was tried and the decision needed.
#   Exit 1.
# Exit 2 is a usage error, a ticket that is not eligible for review (see
# workshop/escalation/eligible.sh) or a ticket with no candidate, and changes nothing.
#
# Needs jq. REVIEW_REPO and REVIEW_TARGET pass through to workshop/review/candidate.sh.
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
schema_name=workshop/review/review/checks/review-findings.schema.json

usage() {
  echo "usage: record-findings.sh <ticket number> <output file> [--agent <name>]" >&2
  exit 2
}

[ $# -ge 2 ] || usage
ticket=$1
output_file=$2
shift 2
agent=candidate-review
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) [ $# -ge 2 ] && [ -n "$2" ] || usage; agent=$2; shift 2 ;;
    *) usage ;;
  esac
done
bash "$tracker" path "$ticket" > /dev/null || exit 2
reason=$(bash "$here/../../../escalation/eligible.sh" "$ticket" review) ||
  { echo "record-findings: $reason" >&2; exit 2; }
command -v jq > /dev/null || { echo "record-findings: jq is not installed" >&2; exit 2; }
shown=$(bash "$here/../../candidate.sh" show "$ticket") || exit 2
branch=$(printf '%s\n' "$shown" | sed -n 's/^branch: //p')
revision=$(printf '%s\n' "$shown" | sed -n 's/^revision: //p')
short=${revision:0:7}

before=()
while IFS= read -r label; do before+=("$label"); done < <(bash "$tracker" labels "$ticket")
kept=()
for label in "${before[@]}"; do
  [ "$label" = ready-for-review ] || kept+=("$label")
done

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
    echo "the output is not valid JSON: the findings check expects exactly one JSON object"
    return
  fi
  jq -r '
    def text: type == "string" and length > 0;
    if type != "object" then "the output is not a JSON object"
    else
      (["summary", "findings"][] as $field | select(has($field) | not) | "\($field) is missing"),
      (keys[] | select(IN("summary", "findings") | not) | "\(.) is not a field of the review findings"),
      (select(has("summary") and (.summary | text | not)) | "summary must be a non-empty string"),
      (select(has("findings") and (.findings | type != "array")) | "findings must be a list"),
      (select(has("findings") and (.findings | type == "array")) | .findings | to_entries[] | .key as $i | "finding \($i + 1)" as $at | .value |
        if type != "object" then "\($at) is not a JSON object"
        else
          (["dimension", "blocking", "file", "message"][] as $field | select(has($field) | not) | "\($at): \($field) is missing"),
          (keys[] | select(IN("dimension", "blocking", "file", "line", "message") | not) | "\($at): \(.) is not a field of a finding"),
          (select(has("dimension") and (.dimension | IN("quality", "security") | not)) | "\($at): dimension must be quality or security"),
          (select(has("blocking") and (.blocking | type != "boolean")) | "\($at): blocking must be true or false"),
          (select(has("file") and (.file | text | not)) | "\($at): file must be a non-empty string"),
          (select(has("line") and ((.line | type != "number") or (.line | floor != .) or .line < 1)) | "\($at): line must be a whole number of 1 or more"),
          (select(has("message") and (.message | text | not)) | "\($at): message must be a non-empty string")
        end)
    end
  ' "$output_file" | tr -d '\r'
}

digest="none"
[ -f "$output_file" ] && digest="sha256:$(sha256sum "$output_file" | cut -d ' ' -f 1)"
now=${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}
problems=$(validate)

if [ -n "$problems" ]; then
  bash "$tracker" set-labels "$ticket" "escalate to human" "${kept[@]}"
  {
    echo "Escalated to a human by the findings check."
    echo
    echo "What happened: the output of the review agent \`$agent\` in \`$output_file\`, for \`$branch\` at \`$short\`, does not match the findings schema. The merge gate did not read it."
    echo
    printf '%s\n' "$problems" | sed 's/^/- /'
    echo
    echo "What was tried: the findings check checked the output against \`$schema_name\` and recorded no findings. No state label advanced: \`ready-for-review\` was replaced by \`escalate to human\`."
    echo
    echo "Decision needed: review \`$branch\` yourself, or fix the agent and run it again. To run Review again, replace \`escalate to human\` with \`ready-for-review\`."
    echo
    echo '```provenance'
    echo "activity: review"
    echo "decision: escalated"
    echo "agent: $agent"
    echo "findings-schema: failed"
    echo "candidate: $branch"
    echo "revision: $revision"
    echo "output: $digest"
    echo "labels-before: $(join "${before[@]}")"
    echo "labels-after: $(join "escalate to human" "${kept[@]}")"
    echo "at: $now"
    echo '```'
  } | bash "$tracker" comment "$ticket" review-findings
  echo "ticket $ticket: ready-for-review -> escalate to human (the review findings do not match the schema)"
  printf '%s\n' "$problems" | sed 's/^/  /'
  exit 1
fi

total=$(jq '.findings | length' "$output_file" | tr -d '\r')
blocking=$(jq '[.findings[] | select(.blocking)] | length' "$output_file" | tr -d '\r')
{
  echo "Review findings for \`$branch\` at \`$short\`, from the agent \`$agent\`."
  echo
  echo '```findings'
  echo "candidate: $branch"
  echo "revision: $revision"
  echo "agent: $agent"
  echo "output: $digest"
  echo "findings: $total"
  echo "blocking: $blocking"
  echo "at: $now"
  echo '```'
  echo
  jq -r '.summary' "$output_file" | tr -d '\r'
  if [ "$total" -gt 0 ]; then
    echo
    jq -r '.findings[] |
      "- \(if .blocking then "Blocking" else "Not blocking" end), \(.dimension): `\(.file)`\(if has("line") then " line \(.line)" else "" end): \(.message | gsub("\n"; " "))"' "$output_file" | tr -d '\r'
  fi
} | bash "$tracker" comment "$ticket" review-findings
echo "ticket $ticket, $branch at $short: $total findings recorded, $blocking blocking"
