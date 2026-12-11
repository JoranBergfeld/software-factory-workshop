#!/usr/bin/env bash
# The merge gate. It reads the results the checks runner wrote to the ticket, the
# review findings record-findings.sh recorded on it, the approvals on the ticket and
# the merge-gate policy, and then decides:
#
#   every check passed, no review finding blocks and the policy is met: merge the
#     candidate into the target branch and replace ready-for-review with
#     ready-for-deploy. Exit 0.
#   a check failed, a review finding blocks, or the candidate does not merge cleanly:
#     replace ready-for-review with ready-for-build and attach the findings. Exit 1.
#     When the ticket has already come back Review's round limit times
#     (workshop/escalation/limits.yml), replace ready-for-review with escalate to
#     human and write the three-part record instead.
#   the checks have not run on the current revision, a required check did not run,
#     the policy requires review findings and none are recorded for the current
#     revision, or approvals are missing: change nothing and say what is missing. Exit 3.
#
# The optional auto-merge rules let one category, <type>/<size>, merge without approval
# when the risk the risk assessment recorded for the current revision is within
# auto-merge-risk. A high-risk candidate never merges without approval.
#
# A failed check or a blocking finding never merges. The policy can add requirements
# and cannot remove one, so this holds whatever the policy file contains.
# See workshop/review/review/README.md.
#
#   bash workshop/review/review/checks/merge-gate.sh <ticket number> [--policy <file>]
#
# The default policy is checks/merge-policy.yml. Exit 2 is a usage error, a ticket that
# is not eligible for review, a ticket with no candidate or a policy the gate cannot
# use, and changes nothing. Every decision leaves a provenance comment.
# REVIEW_REPO and REVIEW_TARGET pass through to workshop/review/candidate.sh. LIMITS_FILE
# passes through to workshop/escalation/limit.sh. TRACKER_DIR and TRACKER_NOW pass
# through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
repo="${REVIEW_REPO:-$(git -C "$here" rev-parse --show-toplevel)}"
export REVIEW_REPO="$repo"
target="${REVIEW_TARGET:-main}"

usage() {
  echo "usage: merge-gate.sh <ticket number> [--policy <file>]" >&2
  exit 2
}

[ $# -ge 1 ] || usage
ticket=$1
shift
policy="$here/merge-policy.yml"
while [ $# -gt 0 ]; do
  case "$1" in
    --policy) [ $# -ge 2 ] || usage; policy=$2; shift 2 ;;
    *) usage ;;
  esac
done
bash "$tracker" path "$ticket" > /dev/null || exit 2
reason=$(bash "$here/../../../escalation/eligible.sh" "$ticket" review) ||
  { echo "merge-gate: $reason" >&2; exit 2; }

# The policy: "required-checks: <name>, <name>" and "approvals: <number>".
[ -f "$policy" ] || { echo "merge-gate: there is no policy file at $policy" >&2; exit 2; }
rules=$(tr -d '\r' < "$policy" | sed -E 's/#.*//; s/[[:space:]]+$//' | grep -v -E '^[[:space:]]*$')
if [ -z "$rules" ]; then
  echo "merge-gate: the policy $policy has no rules. Write the rules for a merge in it: see the lab guide, workshop/review/review/README.md." >&2
  exit 2
fi
required_checks=""
approvals_needed=""
review_required=""
auto_category=""
auto_risk=""
problems=""
while IFS= read -r rule; do
  key=$(printf '%s' "$rule" | sed -E 's/^[[:space:]]*([^:]*):?.*/\1/')
  value=$(printf '%s' "$rule" | sed -E 's/^[^:]*:?[[:space:]]*//')
  case "$key" in
    required-checks) required_checks=$(printf '%s' "$value" | tr ',' '\n' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -v '^$') ;;
    approvals)
      case "$value" in
        '' | *[!0-9]*) problems="${problems}approvals is '$value': it must be a whole number of 1 or more
" ;;
        *) [ "$value" -ge 1 ] && approvals_needed=$value ||
          problems="${problems}approvals is 0: every merge needs at least one person to approve it
" ;;
      esac
      ;;
    review-findings)
      case "$value" in
        required) review_required=1 ;;
        optional) review_required="" ;;
        *) problems="${problems}review-findings is '$value': it must be required or optional
" ;;
      esac
      ;;
    auto-merge)
      if printf '%s' "$value" | grep -q -x -E '[a-z0-9-]+/[a-z0-9-]+'; then
        auto_category=$value
      else
        problems="${problems}auto-merge is '$value': it names one category, <type>/<size>, such as bug/small
"
      fi
      ;;
    auto-merge-risk)
      case "$value" in
        low | medium) auto_risk=$value ;;
        high) problems="${problems}auto-merge-risk is high: a high-risk candidate never merges without approval
" ;;
        *) problems="${problems}auto-merge-risk is '$value': it must be low or medium
" ;;
      esac
      ;;
    *) problems="${problems}'$key' is not a rule of the merge-gate policy: the rules are required-checks, review-findings, approvals, auto-merge and auto-merge-risk
" ;;
  esac
done <<< "$rules"
[ -n "$approvals_needed" ] || [ -n "$problems" ] || problems="the policy has no approvals rule
"
if [ -n "$auto_risk" ] && [ -z "$auto_category" ] && [ -z "$problems" ]; then
  problems="auto-merge-risk needs an auto-merge rule that names the category
"
fi
[ -n "$auto_category" ] && [ -z "$auto_risk" ] && auto_risk=low
if [ -n "$problems" ]; then
  echo "merge-gate: the policy $policy cannot be used, and nothing changed:" >&2
  printf '%s' "$problems" | sed 's/^/  /' >&2
  exit 2
fi
policy_digest="sha256:$(sha256sum "$policy" | cut -d ' ' -f 1)"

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

# Prints every comment line of the ticket as "<comment number><TAB><author><TAB><line>".
# A heading inside a fenced block does not start a comment.
comments() {
  bash "$tracker" show "$ticket" | tr -d '\r' | awk '
    /^## Comments$/ && fence == "" { started = 1; next }
    !started { next }
    fence == "" && /^### / {
      number++
      author = substr($0, 5)
      sub(/, [^,]*$/, "", author)
      next
    }
    {
      if (fence == "" && match($0, /^`{3,}/)) fence = substr($0, 1, RLENGTH)
      else if (fence != "" && $0 == fence) fence = ""
      if (number) print number "\t" author "\t" $0
    }'
}
all_comments=$(comments)

# The last comment of the checks runner.
runner_comment=$(printf '%s\n' "$all_comments" | awk -F '\t' '$2 == "checks-runner" { last = $1 } END { print last + 0 }')
runner_lines=$(printf '%s\n' "$all_comments" | awk -F '\t' -v n="$runner_comment" '$1 == n { sub(/^[^\t]*\t[^\t]*\t/, ""); print }')
checks_block=$(printf '%s\n' "$runner_lines" | awk '/^```checks$/ { inside = 1; next } inside && /^```$/ { exit } inside')
# The failed checks' output, which follows the checks block in the same comment.
runner_output=$(printf '%s\n' "$runner_lines" | awk 'done { print } /^```checks$/ { inside = 1; next } inside && /^```$/ { done = 1 }' |
  sed -e '/./,$!d')

held() {
  echo "ticket $ticket: held on ready-for-review: $1"
  exit 3
}

[ -n "$checks_block" ] || held "the checks have not run. Run bash workshop/review/review/checks/run-checks.sh $ticket."
checked=$(printf '%s\n' "$checks_block" | sed -n 's/^revision: //p')
[ "$checked" = "$revision" ] ||
  held "the checks ran on ${checked:0:7}, and $branch is at $short now. Run bash workshop/review/review/checks/run-checks.sh $ticket."

results=$(printf '%s\n' "$checks_block" | sed -n 's/^check \([^:]*\): \(.*\)$/\1 \2/p')
failed=$(printf '%s\n' "$results" | awk '$2 != "passed" && NF { print $1 }')
checks_summary=$(printf '%s\n' "$results" | grep -v '^$' | paste -s -d ',' - | sed 's/,/, /g')

for check in $required_checks; do
  printf '%s\n' "$results" | awk -v name="$check" '$1 == name { found = 1 } END { exit !found }' ||
    held "the policy requires the check $check, and it did not run. Add checks/required/$check.sh and run the checks runner again."
done

# The review findings: the last comment of the findings check, when it recorded
# findings for the current revision. A comment without a findings block, such as an
# escalation for malformed output, means no findings are recorded.
review_comment=$(printf '%s\n' "$all_comments" | awk -F '\t' '$2 == "review-findings" { last = $1 } END { print last + 0 }')
review_lines=$(printf '%s\n' "$all_comments" | awk -F '\t' -v n="$review_comment" '$1 == n { sub(/^[^\t]*\t[^\t]*\t/, ""); print }')
review_block=$(printf '%s\n' "$review_lines" | awk '/^```findings$/ { inside = 1; next } inside && /^```$/ { exit } inside')
review_summary="not recorded"
blocking_findings=""
other_findings=""
if [ -n "$review_block" ] && [ "$(printf '%s\n' "$review_block" | sed -n 's/^revision: //p')" = "$revision" ]; then
  review_agent=$(printf '%s\n' "$review_block" | sed -n 's/^agent: //p')
  review_total=$(printf '%s\n' "$review_block" | sed -n 's/^findings: //p')
  review_blocking=$(printf '%s\n' "$review_block" | sed -n 's/^blocking: //p')
  noun=findings
  [ "$review_total" = 1 ] && noun=finding
  review_summary="$review_total $noun, $review_blocking blocking"
  blocking_findings=$(printf '%s\n' "$review_lines" |
    sed -n -E "s/^- Blocking, ([a-z]+): (.*)$/- The review agent \`$review_agent\` raised a blocking \1 finding on \`$short\`: \2/p")
  other_findings=$(printf '%s\n' "$review_lines" | grep -E '^- Not blocking, ')
elif [ -n "$review_required" ]; then
  held "the policy requires the review findings, and none are recorded for $branch at $short. Run the review agent, then bash workshop/review/review/checks/record-findings.sh $ticket <output file>."
fi

findings=""
for check in $failed; do
  findings="${findings}- The check \`$check\` failed on \`$short\`.
"
done
[ -n "$blocking_findings" ] && findings="${findings}${blocking_findings}
"
if [ -z "$failed" ] && ! git -C "$repo" merge-tree --write-tree "$target" "$revision" > /dev/null 2>&1; then
  findings="${findings}- \`$branch\` at \`$short\` does not merge cleanly into \`$target\`. Rebase it on \`$target\` and resolve the conflicts.
"
fi

# The approvals of this revision, one name per line.
approvers=$(printf '%s\n' "$all_comments" | awk -F '\t' -v line="Approved \`$branch\` at \`$revision\`." '$3 == line { print $2 }' | awk '!seen[$0]++')
approver_list=$(printf '%s\n' "$approvers" | grep -v '^$' | paste -s -d ',' - | sed 's/,/, /g')

# The risk: the last comment of the risk assessment, when it assessed the current
# revision. It decides only whether the policy's auto-merge category may merge without
# approval.
risk_comment=$(printf '%s\n' "$all_comments" | awk -F '\t' '$2 == "risk-assessment" { last = $1 } END { print last + 0 }')
risk_block=$(printf '%s\n' "$all_comments" | awk -F '\t' -v n="$risk_comment" '$1 == n { sub(/^[^\t]*\t[^\t]*\t/, ""); print }' |
  awk '/^```risk$/ { inside = 1; next } inside && /^```$/ { exit } inside')
risk="not assessed"
if [ -n "$risk_block" ] && [ "$(printf '%s\n' "$risk_block" | sed -n 's/^revision: //p')" = "$revision" ]; then
  case "$(printf '%s\n' "$risk_block" | sed -n 's/^risk: //p')" in
    low) risk=low ;;
    medium) risk=medium ;;
    *) risk=high ;;
  esac
fi
category=""
type_label=$(printf '%s\n' "${before[@]}" | sed -n 's/^type://p' | head -1)
size_label=$(printf '%s\n' "${before[@]}" | sed -n 's/^size://p' | head -1)
[ -n "$type_label" ] && [ -n "$size_label" ] && category="$type_label/$size_label"
auto_merge=""

# The times the gate has returned the ticket to Build since it last escalated it.
rounds=$(printf '%s\n' "$all_comments" | awk -F '\t' '
  $3 == "```provenance" { inside = 1; activity = ""; decision = ""; next }
  inside && $3 == "```" {
    inside = 0
    if (activity == "review" && decision == "escalated") count = 0
    if (activity == "review" && decision == "ready-for-build") count++
    next
  }
  inside && index($3, "activity: ") == 1 { activity = substr($3, 11) }
  inside && index($3, "decision: ") == 1 { decision = substr($3, 11) }
  END { print count + 0 }')

provenance() {
  local decision=$1 merge=${2:-}
  local after=()
  while IFS= read -r label; do after+=("$label"); done < <(bash "$tracker" labels "$ticket")
  {
    echo "Review provenance."
    echo
    echo '```provenance'
    echo "activity: review"
    echo "decision: $decision"
    echo "candidate: $branch"
    echo "revision: $revision"
    echo "checks: $checks_summary"
    echo "approvals: ${approver_list:-none}"
    echo "review: $review_summary"
    echo "risk: $risk"
    [ -n "$auto_merge" ] && echo "auto-merge: $auto_merge"
    echo "policy: $policy_digest"
    echo "round: $rounds of $limit"
    echo "labels-before: $(join "${before[@]}")"
    echo "labels-after: $(join "${after[@]}")"
    [ -n "$merge" ] && echo "merge: $merge"
    echo "at: ${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
    echo '```'
  } | bash "$tracker" comment "$ticket" merge-gate
}

limit=$(bash "$here/../../../escalation/limit.sh" review) || exit 2

if [ -n "$findings" ]; then
  if [ "$rounds" -ge "$limit" ]; then
    bash "$tracker" set-labels "$ticket" "escalate to human" "${kept[@]}"
    {
      echo "Escalated to a human by the merge gate."
      echo
      echo "What happened: the merge gate found problems with \`$branch\` at \`$short\` again, after returning the ticket to Build $rounds times. Review's round limit is $limit, in \`workshop/escalation/limits.yml\`."
      echo
      printf '%s' "$findings"
      if [ -n "$runner_output" ]; then
        echo
        printf '%s\n' "$runner_output"
      fi
      echo
      echo "What was tried: the checks runner ran the checks on \`$short\`, and the merge gate returned the ticket to \`ready-for-build\` with findings $rounds times before this run. No state label advanced: \`ready-for-review\` was replaced by \`escalate to human\`."
      echo
      echo "Decision needed: decide how this change goes on. Fix it on \`$branch\` and replace \`escalate to human\` with \`ready-for-review\`, send it back to Build with \`ready-for-build\`, or close the ticket. The round count starts again after the relabel."
    } | bash "$tracker" comment "$ticket" merge-gate
    provenance escalated
    echo "ticket $ticket: ready-for-review -> escalate to human (round limit $limit reached)"
    printf '%s' "$findings" | sed 's/^/  /'
    exit 1
  fi
  rounds=$((rounds + 1))
  bash "$tracker" set-labels "$ticket" ready-for-build "${kept[@]}"
  {
    echo "Returned to Build by the merge gate, round $rounds of $limit."
    echo
    echo "Findings:"
    echo
    printf '%s' "$findings"
    if [ -n "$runner_output" ]; then
      echo
      printf '%s\n' "$runner_output"
    fi
    if [ -n "$other_findings" ]; then
      echo
      echo "Findings that do not block:"
      echo
      printf '%s\n' "$other_findings"
    fi
    echo
    echo "Fix the findings on \`$branch\`, then set \`ready-for-review\` again. No approval or policy merges a candidate with a failed check or a blocking finding."
  } | bash "$tracker" comment "$ticket" merge-gate
  provenance ready-for-build
  echo "ticket $ticket: ready-for-review -> ready-for-build (round $rounds of $limit)"
  printf '%s' "$findings" | sed 's/^/  /'
  exit 1
fi

approvals=$(printf '%s\n' "$approvers" | grep -c -v '^$')
if [ "$approvals" -lt "$approvals_needed" ]; then
  # The one category the policy lets merge without approval, when its risk is within
  # the policy. High risk never merges without approval.
  why_not=""
  if [ -n "$auto_category" ]; then
    if [ "$category" != "$auto_category" ]; then
      why_not=" Only $auto_category merges without approval, and this ticket is ${category:-in no category}."
    elif [ "$risk" = "not assessed" ]; then
      why_not=" $auto_category merges without approval once its risk is assessed for $short: run bash workshop/review/review/checks/assess-risk.sh $ticket."
    elif [ "$risk" = high ] || { [ "$risk" = medium ] && [ "$auto_risk" = low ]; }; then
      why_not=" $auto_category merges without approval up to risk $auto_risk, and $branch at $short is risk $risk."
    else
      auto_merge="$auto_category, risk $risk"
    fi
  fi
  if [ -z "$auto_merge" ]; then
    noun=approval
    [ "$approvals_needed" -gt 1 ] && noun=approvals
    held "every check passed, and the gate is waiting for $approvals_needed $noun of $branch at $short; it has $approvals. Approve with bash workshop/review/review/checks/approve.sh $ticket <your name>.$why_not"
  fi
fi

# Merge where the target branch is checked out, or in a temporary checkout of it.
title=$(bash "$tracker" show "$ticket" | awk 'NR > 1 && /^---$/ { exit } index($0, "title: ") == 1 { print substr($0, 8); exit }')
tree=$(git -C "$repo" worktree list --porcelain | awk -v ref="branch refs/heads/$target" '/^worktree / { path = substr($0, 10) } $0 == ref { print path; exit }')
temporary=""
if [ -z "$tree" ]; then
  temporary=$(mktemp -d)
  rmdir "$temporary"
  git -C "$repo" worktree add -q "$temporary" "$target" || exit 2
  tree=$temporary
fi
if ! merge_output=$(git -C "$tree" merge --no-ff -m "Merge $branch: ticket $ticket, $title" "$revision" 2>&1); then
  git -C "$tree" merge --abort > /dev/null 2>&1
  [ -n "$temporary" ] && git -C "$repo" worktree remove --force "$temporary"
  echo "merge-gate: git could not merge $branch into $target, and nothing changed on the ticket:" >&2
  printf '%s\n' "$merge_output" | sed 's/^/  /' >&2
  exit 2
fi
merge=$(git -C "$tree" rev-parse HEAD)
[ -n "$temporary" ] && git -C "$repo" worktree remove --force "$temporary"

bash "$tracker" set-labels "$ticket" ready-for-deploy "${kept[@]}"
provenance ready-for-deploy "$merge"
if [ -n "$auto_merge" ]; then
  echo "ticket $ticket: ready-for-review -> ready-for-deploy (merged $branch at $short into $target as ${merge:0:7}, without approval: $auto_merge)"
else
  echo "ticket $ticket: ready-for-review -> ready-for-deploy (merged $branch at $short into $target as ${merge:0:7})"
fi
