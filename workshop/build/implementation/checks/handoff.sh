#!/usr/bin/env bash
# The handoff command. It ends Build on a contract: it sets ready-for-review only when
# the ticket has a candidate that holds a change and its tests.
# See workshop/build/implementation/README.md.
#
#   bash workshop/build/implementation/checks/handoff.sh <ticket number> [--agent <name>]
#
# Candidate found: ready-for-build becomes ready-for-review, the other labels stay, and
#   a comment records the candidate, its revision and its base. Exit 0.
# Refused, and nothing changed: the ticket has no candidate (no branch candidate/<n>),
#   the candidate has no commit of its own, it changes no file under tests/, or it
#   changes workshop/review/coverage.yml, the diff-coverage threshold. Exit 1.
# Exit 2 is a usage error, or a ticket that is not eligible for implementation (see
#   workshop/escalation/eligible.sh), and changes nothing.
#
# REVIEW_REPO, REVIEW_TARGET, TRACKER_DIR and TRACKER_NOW pass through.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
candidate="$here/../../../review/candidate.sh"
repo="${REVIEW_REPO:-$(git -C "$here" rev-parse --show-toplevel)}"

usage() {
  echo "usage: handoff.sh <ticket number> [--agent <name>]" >&2
  exit 2
}

[ $# -ge 1 ] || usage
ticket=$1
shift
agent=implementation
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) [ $# -ge 2 ] && [ -n "$2" ] || usage; agent=$2; shift 2 ;;
    *) usage ;;
  esac
done
bash "$tracker" path "$ticket" > /dev/null || exit 2
reason=$(bash "$here/../../../escalation/eligible.sh" "$ticket" implementation) ||
  { echo "handoff: $reason" >&2; exit 2; }

refuse() {
  echo "ticket $ticket: handoff refused, ready-for-review not set: $1"
  exit 1
}

shown=$(bash "$candidate" show "$ticket" 2> /dev/null) ||
  refuse "there is no candidate. Commit the change and its tests to the branch candidate/$ticket first."
branch=$(printf '%s\n' "$shown" | sed -n 's/^branch: //p')
revision=$(printf '%s\n' "$shown" | sed -n 's/^revision: //p')
base=$(printf '%s\n' "$shown" | sed -n 's/^base: //p')

[ "$revision" != "$base" ] || refuse "$branch has no commit of its own."
git -C "$repo" diff --name-only "$base" "$revision" | grep -q '^tests/' ||
  refuse "$branch changes no file under tests/. Build hands over a change with its tests."
# The diff-coverage threshold belongs to a person. Review's coverage check fails a
# candidate that changes it too.
git -C "$repo" diff --name-only "$base" "$revision" | grep -q -x -F workshop/review/coverage.yml &&
  refuse "$branch changes workshop/review/coverage.yml, the diff-coverage threshold. A person owns that file: write the missing tests instead."

join() {
  local IFS=,
  local joined="$*"
  echo "${joined//,/, }"
}

before=()
while IFS= read -r label; do before+=("$label"); done < <(bash "$tracker" labels "$ticket")
after=(ready-for-review)
for label in "${before[@]}"; do
  [ "$label" = ready-for-build ] || after+=("$label")
done
bash "$tracker" set-labels "$ticket" "${after[@]}" || exit 2

{
  echo "Handed over to Review."
  echo
  echo '```handoff'
  echo "candidate: $branch"
  echo "revision: $revision"
  echo "base: $base"
  echo "labels-before: $(join "${before[@]}")"
  echo "labels-after: $(join "${after[@]}")"
  echo "at: ${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  echo '```'
} | bash "$tracker" comment "$ticket" "$agent"

echo "ticket $ticket: ready-for-build -> ready-for-review ($branch at ${revision:0:7})"
