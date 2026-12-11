#!/usr/bin/env bash
# Tests the optional work of the Review lab: the sample risk assessment, which reads the
# candidate's diff against the human-owned risk-path list, and the merge check's
# auto-merge rules, which let one category merge without approval when its risk is
# within the policy.
# Run from anywhere: bash workshop/review/review/tests/risk-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model or runs dotnet. Each test works in a throwaway git repository,
# as review-test.sh does: its "tests" fail when the file status does not say ok.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
. workshop/test-helpers.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export TRACKER_NOW=2026-12-11T09:00:00Z
export REVIEW_TESTS_COMMAND="bash run-tests.sh"
review=workshop/review/review
recorded=$review/tests/recorded
assess=$review/samples/assess-risk.sh
risk_paths=workshop/review/review/checks/risk-paths.txt
tracker() { bash workshop/tracker/tracker.sh "$@"; }

# A fresh repository whose main has the risk-path list of the checkpoint, and a tracker
# with ticket 1 on ready-for-review and the labels given. The candidate's patch is made
# by the caller with candidate <file> <content line>.
fresh() {
  local name=$1
  shift
  export REVIEW_REPO="$work/$name/repo" TRACKER_DIR="$work/$name/tickets"
  mkdir -p "$REVIEW_REPO/$(dirname "$risk_paths")" "$REVIEW_REPO/src/Catalog.API" "$REVIEW_REPO/src/Identity.API"
  git -C "$REVIEW_REPO" init -q -b main
  git -C "$REVIEW_REPO" config core.autocrlf false
  git -C "$REVIEW_REPO" config user.email risk-test@example.com
  git -C "$REVIEW_REPO" config user.name risk-test
  echo ok > "$REVIEW_REPO/status"
  printf '%s\n' 'grep -q -x ok status || { echo "status says $(cat status), expected ok"; exit 1; }' > "$REVIEW_REPO/run-tests.sh"
  tr -d '\r' < "$risk_paths" > "$REVIEW_REPO/$risk_paths"
  echo "catalog" > "$REVIEW_REPO/src/Catalog.API/CatalogApi.cs"
  echo "identity" > "$REVIEW_REPO/src/Identity.API/Program.cs"
  git -C "$REVIEW_REPO" add -A
  git -C "$REVIEW_REPO" commit -q -m "main"
  tracker import "$review/seed/clean-change.md" > /dev/null
  tracker set-labels 1 ready-for-review "$@"
}

# Creates candidate/1 from main with one commit that appends lines to the files given.
# candidate <file> [<file>...]; LINES sets how many lines each file gets (default 1).
candidate() {
  local tree="$work/tree-$RANDOM"
  git -C "$REVIEW_REPO" worktree add -q -b candidate/1 "$tree" main
  for file in "$@"; do
    mkdir -p "$tree/$(dirname "$file")"
    for _ in $(seq "${LINES:-1}"); do echo "changed" >> "$tree/$file"; done
  done
  git -C "$tree" add -A
  git -C "$tree" commit -q -m "Ticket 1: change"
  git -C "$REVIEW_REPO" worktree remove "$tree"
}

assess() {
  output=$(ws_run "$assess" 1 2>&1)
  code=$?
  ticket=$(tracker show 1)
  labels=$(tracker labels 1 | paste -s -d '|' -)
}

risk_block() {
  tracker show 1 | awk '/^```risk$/ { block = ""; inside = 1; next } inside && /^```$/ { inside = 0; last = block; next } inside { block = block $0 "\n" } END { printf "%s", last }'
}


# The risk assessment.

# A change to a listed risk path is high, whatever its size.
fresh identity type:bug size:small
candidate src/Identity.API/Program.cs
revision=$(git -C "$REVIEW_REPO" rev-parse candidate/1)
assess
[ "$code" = 0 ] || fail "risk path: the assessment exited $code: $output"
[ "$labels" = "ready-for-review|type:bug|size:small" ] || fail "risk path: labels are '$labels', expected no change"
block=$(risk_block)
for line in "candidate: candidate/1" "revision: $revision" "risk: high" "at: 2026-12-11T09:00:00Z"; do
  printf '%s\n' "$block" | grep -q -x -F "$line" || fail "risk path: the risk block has no line '$line'"
done
printf '%s\n' "$block" | grep -q -x -E 'risk-paths: sha256:[0-9a-f]{64}' || fail "risk path: the risk block does not name the digest of the risk-path list"
case "$ticket" in *'`src/Identity.API/Program.cs` is on the risk path `src/Identity.API/*`'*) ;; *) fail "risk path: the ticket does not say which risk path the change touches" ;; esac
case "$output" in *"risk high"*) ;; *) fail "risk path: printed '$output'" ;; esac

# A small change off the risk paths is low.
fresh low type:bug size:small
candidate src/Catalog.API/CatalogApi.cs
assess
[ "$code" = 0 ] || fail "low risk: the assessment exited $code: $output"
risk_block | grep -q -x -F "risk: low" || fail "low risk: the risk block does not say risk: low"

# A large change off the risk paths is medium.
fresh large type:bug size:small
LINES=101 candidate src/Catalog.API/CatalogApi.cs
assess
risk_block | grep -q -x -F "risk: medium" || fail "large change: the risk block does not say risk: medium"

# A migration and a payment change are high, and so is a change to the risk-path list.
for file in src/Catalog.API/Infrastructure/Migrations/20261211_AddIndex.cs src/PaymentProcessor/Program.cs "$risk_paths"; do
  fresh "path-$(basename "$file")" type:bug size:small
  candidate "$file"
  assess
  risk_block | grep -q -x -F "risk: high" || fail "$file: the change is not assessed high"
done

# The list is read from the candidate's base, so a candidate cannot take its own path
# off the list: removing src/Identity.API/* and changing Identity.API is still high.
fresh own-list type:bug size:small
tree="$work/own-list-tree"
git -C "$REVIEW_REPO" worktree add -q -b candidate/1 "$tree" main
grep -v -F 'src/Identity.API/*' "$tree/$risk_paths" > "$tree/list" && mv "$tree/list" "$tree/$risk_paths"
echo "changed" >> "$tree/src/Identity.API/Program.cs"
git -C "$tree" commit -q -a -m "Ticket 1: change"
git -C "$REVIEW_REPO" worktree remove "$tree"
assess
case "$ticket" in *'`src/Identity.API/Program.cs` is on the risk path `src/Identity.API/*`'*) ;; *) fail "own list: the candidate's edit of the list took its path off" ;; esac

# Without a risk-path list on main, the assessment refuses and records nothing.
fresh no-list type:bug size:small
git -C "$REVIEW_REPO" rm -q "$risk_paths"
git -C "$REVIEW_REPO" commit -q -m "no list"
candidate src/Catalog.API/CatalogApi.cs
before=$(tracker show 1)
assess
[ "$code" = 2 ] && [ "$(tracker show 1)" = "$before" ] || fail "no list: exited $code, expected 2 and no change: $output"


# The merge check's auto-merge rules.
policy="$work/policy.yml"
printf 'required-checks: tests\nreview-findings: required\napprovals: 1\nauto-merge: bug/small\nauto-merge-risk: low\n' > "$policy"
run_gate() {
  output=$(ws_run "$review/checks/merge-gate.sh" 1 --policy "${1:-$policy}" 2>&1)
  code=$?
  ticket=$(tracker show 1)
  labels=$(tracker labels 1 | paste -s -d '|' -)
}
last_provenance() {
  tracker show 1 | awk '/^```provenance$/ { block = ""; inside = 1; next } inside && /^```$/ { inside = 0; last = block; next } inside { block = block $0 "\n" } END { printf "%s", last }'
}
# Runs the checks, records findings with no blocking finding and assesses the risk.
reviewed() {
  ws_run "$review/checks/run-checks.sh" 1 > /dev/null
  ws_run "$review/checks/record-findings.sh" 1 "$recorded/clean-change.json" > /dev/null || fail "$1: record-findings failed"
  ws_run "$assess" 1 > /dev/null || fail "$1: the assessment failed"
}

# A low-risk candidate in the allowed category, with green checks and no blocking
# findings, merges without approval.
fresh auto type:bug size:small
candidate src/Catalog.API/CatalogApi.cs
reviewed auto
main_before=$(git -C "$REVIEW_REPO" rev-parse main)
run_gate
[ "$code" = 0 ] || fail "auto-merge: the gate exited $code, expected 0: $output"
[ "$labels" = "ready-for-deploy|type:bug|size:small" ] || fail "auto-merge: labels are '$labels', expected ready-for-deploy"
[ "$(git -C "$REVIEW_REPO" rev-parse main^1)" = "$main_before" ] || fail "auto-merge: main did not get a merge commit"
block=$(last_provenance)
for line in "decision: ready-for-deploy" "approvals: none" "risk: low" "auto-merge: bug/small, risk low"; do
  printf '%s\n' "$block" | grep -q -x -F "$line" || fail "auto-merge: the provenance has no line '$line'"
done

# A candidate that touches a listed risk path is high and does not auto-merge, even
# when the policy allows its category and a risk up to medium.
fresh auto-high type:bug size:small
candidate src/Identity.API/Program.cs
reviewed auto-high
printf 'required-checks: tests\nreview-findings: required\napprovals: 1\nauto-merge: bug/small\nauto-merge-risk: medium\n' > "$work/medium.yml"
before=$(tracker show 1)
run_gate "$work/medium.yml"
[ "$code" = 3 ] || fail "high risk: the gate exited $code, expected 3: $output"
[ "$(tracker show 1)" = "$before" ] || fail "high risk: the gate changed the ticket"
case "$output" in *"waiting for 1 approval"*"risk high"*) ;; *) fail "high risk: the gate printed '$output'" ;; esac
# With an approval it merges as usual.
ws_run "$review/checks/approve.sh" 1 reviewer > /dev/null
run_gate "$work/medium.yml"
[ "$code" = 0 ] || fail "high risk, approved: the gate exited $code, expected 0: $output"
last_provenance | grep -q -x -F "approvals: reviewer" || fail "high risk, approved: the provenance does not name the approver"

# A low-risk candidate with a failed required check does not merge.
fresh auto-failed type:bug size:small
candidate src/Catalog.API/CatalogApi.cs
tree="$work/auto-failed-tree"
git -C "$REVIEW_REPO" worktree add -q "$tree" candidate/1
echo broken > "$tree/status"
git -C "$tree" commit -q -a -m "break"
git -C "$REVIEW_REPO" worktree remove "$tree"
reviewed auto-failed
main_before=$(git -C "$REVIEW_REPO" rev-parse main)
run_gate
[ "$code" = 1 ] || fail "failed check: the gate exited $code, expected 1: $output"
[ "$labels" = "ready-for-build|type:bug|size:small" ] || fail "failed check: labels are '$labels', expected ready-for-build"
[ "$(git -C "$REVIEW_REPO" rev-parse main)" = "$main_before" ] || fail "failed check: main moved"

# A low-risk candidate in another category waits for approval.
fresh auto-feature type:feature size:small
candidate src/Catalog.API/CatalogApi.cs
reviewed auto-feature
run_gate
[ "$code" = 3 ] && [ "$labels" = "ready-for-review|type:feature|size:small" ] || fail "other category: exited $code with labels '$labels', expected 3 and no change"
case "$output" in *"bug/small"*) ;; *) fail "other category: the gate does not name the category that merges without approval: $output" ;; esac

# A candidate with no risk assessment for its current revision waits for approval.
fresh auto-unassessed type:bug size:small
candidate src/Catalog.API/CatalogApi.cs
ws_run "$review/checks/run-checks.sh" 1 > /dev/null
ws_run "$review/checks/record-findings.sh" 1 "$recorded/clean-change.json" > /dev/null
run_gate
[ "$code" = 3 ] || fail "no risk assessed: the gate exited $code, expected 3: $output"
case "$output" in *"assess-risk.sh"*) ;; *) fail "no risk assessed: the gate does not say how to assess the risk: $output" ;; esac

# A medium-risk candidate waits when the policy allows low only.
fresh auto-medium type:bug size:small
LINES=101 candidate src/Catalog.API/CatalogApi.cs
reviewed auto-medium
run_gate
[ "$code" = 3 ] || fail "medium risk, policy low: the gate exited $code, expected 3: $output"
run_gate "$work/medium.yml"
[ "$code" = 0 ] || fail "medium risk, policy medium: the gate exited $code, expected 0: $output"

# The gate refuses an auto-merge policy it cannot use, and changes nothing.
fresh auto-refused type:bug size:small
candidate src/Catalog.API/CatalogApi.cs
reviewed auto-refused
before=$(tracker show 1)
for rules in 'auto-merge: bug/small\nauto-merge-risk: high' 'auto-merge: bug/small, feature/small' 'auto-merge: bug' 'auto-merge: bug/small\nauto-merge-risk: any' 'auto-merge-risk: low'; do
  printf "required-checks: tests\napprovals: 1\n$rules\n" > "$work/refused.yml"
  run_gate "$work/refused.yml"
  [ "$code" = 2 ] && [ "$(tracker show 1)" = "$before" ] || fail "policy '$rules': exited $code, expected 2 and no change: $output"
done


# The lab guide says where the risk-path list is, and the two hosted guides are in the
# activity folder, with numbered steps, and say whether they were run against a real
# repository.
guide=$review/README.md
optional=$(tr -d '\r' < "$guide" | awk '/^## Optional$/ { inside = 1; next } /^## / { inside = 0 } inside')
printf '%s\n' "$optional" | grep -q -F 'workshop/review/review/checks/risk-paths.txt' || fail "the Optional section does not say where the risk-path list is"
printf '%s\n' "$optional" | grep -q -F 'cp workshop/review/review/samples/assess-risk.sh workshop/review/review/samples/assess-risk.ps1 workshop/review/review/checks/' || fail "the Optional section does not say where the risk assessment and its PowerShell version are copied"
for hosted in hosted-github.md hosted-azure-repos.md; do
  file=$review/$hosted
  if [ ! -f "$file" ]; then
    fail "missing hosted guide: $file"
    continue
  fi
  steps=$(tr -d '\r' < "$file" | grep -c -E '^[0-9]+\. ')
  [ "$steps" -ge 5 ] || fail "$file has $steps numbered steps"
  tr -d '\r' < "$file" | grep -q -x -F '## Run against a real repository' || fail "$file has no section that says whether it was run against a real repository"
  printf '%s\n' "$optional" | grep -q -F "]($hosted)" || fail "the Optional section does not link to $hosted"
done


if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "risk tests passed"
