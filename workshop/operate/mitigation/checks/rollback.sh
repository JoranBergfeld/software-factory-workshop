#!/usr/bin/env bash
# The rollback tool. It restores the known-good revision that the diagnosis check
# recorded on an incident, and only when a person has approved it.
# See workshop/operate/README.md.
#
#   bash workshop/operate/mitigation/checks/rollback.sh <incident number> [--timeout <seconds>]
#
# Needs rollback-approved on the incident. The approval is the relabel from
# rollback-proposed to rollback-approved, done by a person.
#   Exit 0  the revision is live. rollback-approved becomes rolled-back.
#   Exit 1  the revision is not one the checkpoint has, or its deploy failed.
#           rollback-approved becomes escalate to human, with the record.
#   Exit 2  no approval, or a usage error. Nothing changes.
#
# INCIDENTS_DIR and TRACKER_NOW pass through to the incident record.

set -u
here=$(cd "$(dirname "$0")" && pwd)
operate="$here/../.."
incident() { bash "$operate/incident.sh" "$@"; }

number=${1:-}
[ $# -gt 0 ] && shift
[ -n "$number" ] || { echo "usage: rollback.sh <incident number> [--timeout <seconds>]" >&2; exit 2; }
incident path "$number" > /dev/null || exit 2

if ! incident labels "$number" | grep -q -x -F rollback-approved; then
  echo "REFUSED: incident $number has no rollback-approved label. A person approves the proposed rollback by replacing rollback-proposed with rollback-approved."
  exit 2
fi

revision=$(incident field "$number" known-good-revision)
service=$(incident field "$number" service)
service=${service:-ordering-api}

if [ -z "$revision" ] || [ ! -f "$operate/revisions/$revision.cs" ]; then
  incident escalate "$number" rollback rollback-approved \
    "the rollback was approved, but the known-good revision recorded on the incident, '$revision', is not a revision the checkpoint has." \
    "the rollback tool looked for \`workshop/operate/revisions/$revision.cs\` and deployed nothing." \
    "choose the revision to restore. Set the known-good-revision field of the incident and replace \`escalate to human\` with \`rollback-approved\`, or with \`ready-for-investigation\` to investigate again."
  echo "incident $number: rollback-approved -> escalate to human (no revision $revision)"
  exit 1
fi

echo "restoring $revision on $service"
output=$(bash "$operate/revisions/deploy-revision.sh" "$revision" "$@" 2>&1)
code=$?
printf '%s\n' "$output"
result=$(printf '%s\n' "$output" | tail -n 1)

if [ "$code" != 0 ]; then
  incident escalate "$number" rollback rollback-approved \
    "the approved rollback to $revision on $service did not go live. The deploy command exited $code: $result" \
    "the rollback tool ran \`bash workshop/operate/revisions/deploy-revision.sh $revision\` once." \
    "find out why the deploy failed and decide how to recover. To try the rollback again, replace \`escalate to human\` with \`rollback-approved\`."
  echo "incident $number: rollback-approved -> escalate to human (deploy exited $code)"
  exit 1
fi

kept=()
while IFS= read -r label; do
  [ "$label" = rollback-approved ] || kept+=("$label")
done < <(incident labels "$number")
incident set-labels "$number" rolled-back "${kept[@]}"
incident set-field "$number" active-revision "$revision"
{
  echo "Restored $revision on $service."
  echo
  echo '```'
  echo "$result"
  echo '```'
  echo
  echo "Next: the recovery check, \`bash workshop/operate/mitigation/checks/recovery-check.sh $number\`."
} | incident comment "$number" rollback
echo "incident $number: rollback-approved -> rolled-back ($revision on $service)"
