#!/usr/bin/env bash
# The checks runner. It stands in for a hosted CI run: it starts on ready-for-review,
# runs every check in checks/required/ on the candidate's revision and writes each
# check's result to the ticket. It changes no label: the merge check reads the results.
# See workshop/review/review/README.md.
#
#   bash workshop/review/review/checks/run-checks.sh <ticket number>
#
# A check is a Bash script, checks/required/<name>.sh. It runs in a temporary checkout
# of the candidate's revision, with CANDIDATE_BRANCH, CANDIDATE_REVISION and
# CANDIDATE_BASE set, and passes when it exits 0. Every check in the folder is required.
#
# Exit 0 when every check passed and 1 when any failed. Exit 2 is a usage error, a
# ticket that is not eligible for review (see workshop/escalation/eligible.sh) or a
# ticket with no candidate, and changes nothing.
# REVIEW_REPO and REVIEW_TARGET pass through to workshop/review/candidate.sh.
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
repo="${REVIEW_REPO:-$(git -C "$here" rev-parse --show-toplevel)}"
export REVIEW_REPO="$repo"

[ $# -eq 1 ] || { echo "usage: run-checks.sh <ticket number>" >&2; exit 2; }
ticket=$1
bash "$tracker" path "$ticket" > /dev/null || exit 2
reason=$(bash "$here/../../../escalation/eligible.sh" "$ticket" review) ||
  { echo "run-checks: $reason" >&2; exit 2; }
shown=$(bash "$here/../../candidate.sh" show "$ticket") || exit 2
branch=$(printf '%s\n' "$shown" | sed -n 's/^branch: //p')
revision=$(printf '%s\n' "$shown" | sed -n 's/^revision: //p')
base=$(printf '%s\n' "$shown" | sed -n 's/^base: //p')

checks=$(find "$here/required" -maxdepth 1 -name '*.sh' -type f | sort)
[ -n "$checks" ] || { echo "run-checks: there is no check in $here/required" >&2; exit 2; }

tree=$(mktemp -d)
rmdir "$tree"
logs=$(mktemp -d)
git -C "$repo" worktree add -q --detach "$tree" "$revision" || exit 2
trap 'git -C "$repo" worktree remove --force "$tree"; rm -rf "$logs"' EXIT

results=()
failed=0
for check in $checks; do
  name=$(basename "$check" .sh)
  if (cd "$tree" && CANDIDATE_BRANCH=$branch CANDIDATE_REVISION=$revision CANDIDATE_BASE=$base bash "$check") > "$logs/$name" 2>&1; then
    results+=("$name|passed")
  else
    results+=("$name|failed")
    failed=1
  fi
  echo "ticket $ticket, $branch at ${revision:0:7}: $name: ${results[-1]#*|}"
done

{
  echo "Checks for \`$branch\` at \`${revision:0:7}\`."
  echo
  echo '```checks'
  echo "candidate: $branch"
  echo "revision: $revision"
  echo "base: $base"
  for result in "${results[@]}"; do
    echo "check ${result%|*}: ${result#*|}"
  done
  echo "at: ${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  echo '```'
  for result in "${results[@]}"; do
    [ "${result#*|}" = failed ] || continue
    echo
    echo "Output of \`${result%|*}\`, last 40 lines:"
    echo
    echo '````text'
    tail -n 40 "$logs/${result%|*}" | tr -d '\r'
    echo '````'
  done
} | bash "$tracker" comment "$ticket" checks-runner

exit "$failed"
