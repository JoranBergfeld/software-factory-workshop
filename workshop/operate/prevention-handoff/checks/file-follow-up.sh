#!/usr/bin/env bash
# The tracker write action of the prevention handoff. It files one follow-up ticket
# for a recovered incident, on needs-triage, so that it enters Intake.
# See workshop/operate/prevention-handoff/README.md.
#
#   bash workshop/operate/prevention-handoff/checks/file-follow-up.sh <incident number> <follow-up file>
#
# The follow-up file is the agent's draft: one JSON object with title, summary and
# preventionCriterion. The ticket body is built from the draft and the incident record:
# the incident evidence, the mitigation, the recovery result and the prevention criterion.
#   Exit 0  one ticket filed: recovered becomes follow-up-filed on the incident. Also
#           exit 0, with nothing filed, when the incident already has its follow-up.
#   Exit 1  nothing filed. The recovery check has not passed (REFUSED), or the draft
#           is malformed, in which case recovered becomes escalate to human, with the record.
#   Exit 2  a usage error. Nothing changes.
#
# Files into the Markdown tracker. Needs jq. TRACKER_DIR, INCIDENTS_DIR and TRACKER_NOW pass through.

set -u
here=$(cd "$(dirname "$0")" && pwd)
operate=$(cd "$here/../.." && pwd)
tracker="$operate/../tracker/tracker.sh"
probe=workshop/operate/mitigation/checks/checkout-probe.sh
incident() { bash "$operate/incident.sh" "$@"; }

[ $# -eq 2 ] || { echo "usage: file-follow-up.sh <incident number> <follow-up file>" >&2; exit 2; }
number=$1
draft=$2
command -v jq > /dev/null || { echo "file-follow-up: jq is not installed" >&2; exit 2; }
incident_path=$(incident path "$number") || exit 2

# One follow-up per incident, whatever the labels say.
filed=$(incident field "$number" follow-up)
if [ -n "$filed" ]; then
  echo "incident $number already has follow-up ticket $filed. Nothing filed."
  exit 0
fi

# Verified recovery is the condition for the follow-up: the label and the recorded result.
if ! incident labels "$number" | grep -q -x -F recovered || [ "$(incident field "$number" recovery)" != passed ]; then
  echo "REFUSED: incident $number has no passing recovery check. Nothing filed. Run the recovery check first."
  exit 1
fi

# Prints one line per rule the draft breaks.
validate() {
  if [ ! -f "$draft" ] || ! jq -s -e 'length == 1 and (.[0] | type == "object")' "$draft" > /dev/null 2>&1; then
    echo "the follow-up draft $draft is not one JSON object"
    return
  fi
  jq -r --arg probe "$probe" '
    def text: type == "string" and length > 0;
    (keys[] | select(IN("title", "summary", "preventionCriterion") | not) | "\(.) is not a field of the follow-up"),
    (["title", "summary", "preventionCriterion"][] as $field | select(.[$field] | text | not) | "\($field) must be a non-empty string"),
    (select((.preventionCriterion | text) and (.preventionCriterion | contains($probe) | not))
      | "preventionCriterion must name the check that tests it, \($probe)")
  ' "$draft" | tr -d '\r'
}

problems=$(validate)
if [ -n "$problems" ]; then
  incident escalate "$number" prevention-handoff recovered \
    "the follow-up draft \`$draft\` failed the check of the tracker write action:

$(printf '%s\n' "$problems" | sed 's/^/- /')" \
    "the tracker write action read the draft and filed nothing." \
    "write the follow-up by hand, or correct the draft. To file it, replace \`escalate to human\` with \`recovered\` and run the action again."
  echo "incident $number: recovered -> escalate to human (follow-up draft failed the check)"
  printf '%s\n' "$problems" | sed 's/^/  /'
  exit 1
fi

value() { jq -r "$2 // empty" "$1" | tr -d '\r'; }
telemetry=$(incident field "$number" telemetry)
diagnosis=$(incident field "$number" diagnosis)
record=$(incident show "$number")
tickets="${TRACKER_DIR:-$operate/../tracker/tickets}"
mkdir -p "$tickets"
link=$(realpath -m --relative-to="$tickets" "$incident_path")
restored=$(printf '%s\n' "$record" | grep -E '^Restored .* on .*\.$' | tail -n 1)
recovery=$(printf '%s\n' "$record" | grep -E '^PASS: ' | tail -n 1)

body=$(mktemp)
trap 'rm -f "$body"' EXIT
{
  echo "---"
  echo "title: $(value "$draft" .title)"
  echo "---"
  echo
  echo "## What happened"
  echo
  value "$draft" .summary
  echo
  echo "## Incident evidence"
  echo
  echo "- Incident record: [incident $number]($link)"
  echo "- Alert: $(printf '%s\n' "$record" | sed -n 's/^- Alert: //p' | head -n 1)"
  echo "- Endpoint: \`$(incident field "$number" endpoint)\` on \`$(incident field "$number" service)\`"
  echo "- Faulty revision: $(printf '%s\n' "$record" | sed -n 's/^Diagnosis: .* fails on revision \(.*\)\.$/\1/p' | tail -n 1)"
  [ -f "$diagnosis" ] && echo "- Failing requests: $(jq -r '.failingRequests | join(", ")' "$diagnosis" | tr -d '\r')"
  [ -f "$diagnosis" ] && echo "- Exceptions: $(jq -r '.exceptions | join(", ")' "$diagnosis" | tr -d '\r')"
  echo "- Telemetry: \`$telemetry\`"
  echo "- Diagnosis: \`$diagnosis\`"
  echo
  echo "## Mitigation"
  echo
  echo "$restored The rollback was approved by relabelling the incident to \`rollback-approved\`."
  echo
  echo "## Recovery result"
  echo
  echo '```'
  echo "$recovery"
  echo '```'
  echo
  echo "## Prevention criterion"
  echo
  value "$draft" .preventionCriterion
} > "$body"

ticket=$(bash "$tracker" import "$body") || exit 2
kept=()
while IFS= read -r label; do
  [ "$label" = recovered ] || kept+=("$label")
done < <(incident labels "$number")
incident set-labels "$number" follow-up-filed "${kept[@]}"
incident set-field "$number" follow-up "$ticket"
echo "Filed follow-up ticket $ticket on \`needs-triage\`." | incident comment "$number" prevention-handoff
echo "incident $number: recovered -> follow-up-filed (ticket $ticket on needs-triage)"
