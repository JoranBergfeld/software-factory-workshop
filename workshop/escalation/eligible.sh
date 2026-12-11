#!/usr/bin/env bash
# Says whether a ticket is eligible for an activity: it carries the activity's
# trigger label and does not carry `escalate to human`.
# See workshop/escalation/README.md.
#
#   bash workshop/escalation/eligible.sh <ticket number> <activity>
#
# Exit 0 when the ticket is eligible, 1 when it is not, with the reason on stdout.
# Exit 2 for an unknown activity or ticket. TRACKER_DIR passes through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../tracker/tracker.sh"

[ $# -eq 2 ] || { echo "usage: eligible.sh <ticket number> <activity>" >&2; exit 2; }
ticket=$1
activity=$2

# The trigger label each activity starts on.
case "$activity" in
  triage) trigger=needs-triage ;;
  classification) trigger=ready-for-classification ;;
  spec-writing) trigger=ready-for-spec ;;
  implementation) trigger=ready-for-build ;;
  review) trigger=ready-for-review ;;
  deployment) trigger=ready-for-deploy ;;
  *)
    echo "eligible.sh: no activity named $activity; the activities are triage, classification, spec-writing, implementation, review and deployment" >&2
    exit 2
    ;;
esac

labels=$(bash "$tracker" labels "$ticket") || exit 2

if printf '%s\n' "$labels" | grep -q -x -F 'escalate to human'; then
  echo "ticket $ticket is not eligible for $activity: it carries escalate to human. A person resumes it by replacing that label with $trigger."
  exit 1
fi
if ! printf '%s\n' "$labels" | grep -q -x -F "$trigger"; then
  echo "ticket $ticket is not eligible for $activity: it does not carry $trigger."
  exit 1
fi
echo "ticket $ticket is eligible for $activity: it carries $trigger."
