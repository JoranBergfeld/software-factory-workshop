#!/usr/bin/env bash
# The sample risk assessment. It reads the candidate's diff and records a risk level on
# the ticket, where the merge check reads it: low, medium or high.
#
#   high    the candidate changes a file on a path in the risk-path list, whatever else
#           is true of it
#   medium  it changes more than LOW_RISK_MAX_LINES lines, or a binary file
#   low     everything else
#
# The risk-path list is workshop/review/review/checks/risk-paths.txt. A person owns it.
# The assessment reads it from the candidate's base, the main side, so a candidate
# cannot take its own path off the list. Risk decides only whether a candidate may merge
# without a person's approval. It does not change how the candidate is reviewed.
# See the Optional section of workshop/review/review/README.md.
#
#   bash workshop/review/review/checks/assess-risk.sh <ticket number>
#
# It becomes active when you copy it to checks/. It adds a comment from risk-assessment
# with a fenced risk block for the candidate's current revision and changes no label.
# Exit 0 when the risk is recorded. Exit 2 is a usage error, a ticket that is not
# eligible for review, a ticket with no candidate, or a base with no risk-path list,
# and changes nothing.
# REVIEW_REPO and REVIEW_TARGET pass through to workshop/review/candidate.sh.
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
repo="${REVIEW_REPO:-$(git -C "$here" rev-parse --show-toplevel)}"
export REVIEW_REPO="$repo"
list=workshop/review/review/checks/risk-paths.txt
LOW_RISK_MAX_LINES=100

[ $# -eq 1 ] || { echo "usage: assess-risk.sh <ticket number>" >&2; exit 2; }
ticket=$1
bash "$tracker" path "$ticket" > /dev/null || exit 2
reason=$(bash "$here/../../../escalation/eligible.sh" "$ticket" review) ||
  { echo "assess-risk: $reason" >&2; exit 2; }
shown=$(bash "$here/../../candidate.sh" show "$ticket") || exit 2
branch=$(printf '%s\n' "$shown" | sed -n 's/^branch: //p')
revision=$(printf '%s\n' "$shown" | sed -n 's/^revision: //p')
base=$(printf '%s\n' "$shown" | sed -n 's/^base: //p')
short=${revision:0:7}

patterns_text=$(git -C "$repo" show "$base:$list" 2> /dev/null) ||
  { echo "assess-risk: the base of $branch, ${base:0:7}, has no risk-path list at $list. A person writes it on main." >&2; exit 2; }
patterns=$(printf '%s\n' "$patterns_text" | tr -d '\r' | sed -E 's/#.*//; s/^[[:space:]]+//; s/[[:space:]]+$//' | grep -v '^$')
list_digest="sha256:$(git -C "$repo" show "$base:$list" | sha256sum | cut -d ' ' -f 1)"

reasons=""
lines=0
binary=""
while IFS=$'\t' read -r added deleted file; do
  [ -n "$file" ] || continue
  if [ "$added" = - ]; then
    binary="$file"
  else
    lines=$((lines + added + deleted))
  fi
  while IFS= read -r pattern; do
    # shellcheck disable=SC2254 # the pattern is a glob on purpose
    case "$file" in
      $pattern)
        reasons="${reasons}- \`$file\` is on the risk path \`$pattern\`.
"
        break
        ;;
    esac
  done <<< "$patterns"
done < <(git -C "$repo" diff --numstat --no-renames "$base" "$revision")

if [ -n "$reasons" ]; then
  risk=high
elif [ -n "$binary" ]; then
  risk=medium
  reasons="- \`$binary\` is a binary file, which the assessment cannot measure.
"
elif [ "$lines" -gt "$LOW_RISK_MAX_LINES" ]; then
  risk=medium
  reasons="- The change has $lines changed lines, more than $LOW_RISK_MAX_LINES.
"
else
  risk=low
  reasons="- The change has $lines changed lines and touches no risk path.
"
fi

{
  echo "Risk assessment for \`$branch\` at \`$short\`."
  echo
  echo '```risk'
  echo "candidate: $branch"
  echo "revision: $revision"
  echo "risk: $risk"
  echo "risk-paths: $list_digest"
  echo "lines-changed: $lines"
  echo "at: ${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  echo '```'
  echo
  printf '%s' "$reasons"
} | bash "$tracker" comment "$ticket" risk-assessment || exit 2
echo "ticket $ticket, $branch at $short: risk $risk"
printf '%s' "$reasons" | sed 's/^- /  /; s/`//g'
