#!/usr/bin/env bash
# Records a person's approval of the candidate's current revision on the ticket.
# An approval names the revision, so a new commit on the candidate needs a new approval.
# See workshop/review/review/README.md.
#
#   bash workshop/review/review/checks/approve.sh <ticket number> <your name>
#
# Exit 0 when the approval is recorded. Exit 2 for a usage error or a ticket with no
# candidate. REVIEW_REPO, REVIEW_TARGET, TRACKER_DIR and TRACKER_NOW pass through.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"

[ $# -eq 2 ] && [ -n "$2" ] || { echo "usage: approve.sh <ticket number> <your name>" >&2; exit 2; }
ticket=$1
name=$2
case "$name" in *,*) echo "approve.sh: a name cannot contain a comma" >&2; exit 2 ;; esac
shown=$(bash "$here/../../candidate.sh" show "$ticket") || exit 2
branch=$(printf '%s\n' "$shown" | sed -n 's/^branch: //p')
revision=$(printf '%s\n' "$shown" | sed -n 's/^revision: //p')

echo "Approved \`$branch\` at \`$revision\`." | bash "$tracker" comment "$ticket" "$name" || exit 2
echo "ticket $ticket: $name approved $branch at ${revision:0:7}"
