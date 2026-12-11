#!/usr/bin/env bash
# The recovery check. After a rollback it runs the same checkout probe that showed
# the failure and attaches the result to the incident. See workshop/operate/README.md.
#
#   bash workshop/operate/mitigation/checks/recovery-check.sh <incident number>
#
# Needs rolled-back on the incident.
#   Exit 0  the probe passed. rolled-back becomes recovered, and the recovery field is passed.
#   Exit 1  the probe failed. rolled-back becomes escalate to human, with the record,
#           and the recovery field is failed.
#   Exit 2  the incident has not been rolled back, or a usage error. Nothing changes.
#
# INCIDENTS_DIR, TRACKER_NOW and ORDERING_API_URL pass through.

set -u
here=$(cd "$(dirname "$0")" && pwd)
operate="$here/../.."
incident() { bash "$operate/incident.sh" "$@"; }

number=${1:-}
[ $# -eq 1 ] || { echo "usage: recovery-check.sh <incident number>" >&2; exit 2; }
incident path "$number" > /dev/null || exit 2

if ! incident labels "$number" | grep -q -x -F rolled-back; then
  echo "REFUSED: incident $number has no rolled-back label. The recovery check runs after the rollback."
  exit 2
fi

result=$(bash "$here/checkout-probe.sh" 2>&1 | tail -n 1)
revision=$(incident field "$number" active-revision)

if [ "${result%%:*}" = PASS ]; then
  kept=()
  while IFS= read -r label; do
    [ "$label" = rolled-back ] || kept+=("$label")
  done < <(incident labels "$number")
  incident set-labels "$number" recovered "${kept[@]}"
  incident set-field "$number" recovery passed
  {
    echo "Recovery check passed on $revision. The checkout probe, \`workshop/operate/mitigation/checks/checkout-probe.sh\`, printed:"
    echo
    echo '```'
    echo "$result"
    echo '```'
  } | incident comment "$number" recovery-check
  echo "incident $number: rolled-back -> recovered"
  echo "$result"
  exit 0
fi

incident set-field "$number" recovery failed
incident escalate "$number" recovery-check rolled-back \
  "after the rollback to $revision the checkout probe still fails. It printed:

\`\`\`
$result
\`\`\`" \
  "the recovery check ran \`workshop/operate/mitigation/checks/checkout-probe.sh\` once, after the rollback." \
  "the incident is not recovered, and no prevention ticket is filed. Decide on another recovery action. To run the recovery check again, replace \`escalate to human\` with \`rolled-back\`; to investigate again, with \`ready-for-investigation\`."
echo "incident $number: rolled-back -> escalate to human (recovery check failed)"
echo "$result"
exit 1
