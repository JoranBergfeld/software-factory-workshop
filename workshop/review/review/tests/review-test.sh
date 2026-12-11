#!/usr/bin/env bash
# Tests the Review checkpoint: the candidate, the checks runner and the merge check.
# Run from anywhere: bash workshop/review/review/tests/review-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model or runs dotnet. Each test works in a throwaway git repository
# with a main branch, whose "tests" are a script that fails when the file status does
# not say ok. REVIEW_TESTS_COMMAND points the runner's tests check at that script.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
root=$(pwd)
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
candidate() { ws_run workshop/review/candidate.sh "$@"; }
tracker() { bash workshop/tracker/tracker.sh "$@"; }

# A fresh repository and tracker: main has a passing test script, and the ticket is
# the seeded clean change's ticket on ready-for-review.
fresh() {
  local name=$1
  export REVIEW_REPO="$work/$name/repo" TRACKER_DIR="$work/$name/tickets"
  mkdir -p "$REVIEW_REPO"
  git -C "$REVIEW_REPO" init -q -b main
  git -C "$REVIEW_REPO" config core.autocrlf false
  git -C "$REVIEW_REPO" config user.email review-test@example.com
  git -C "$REVIEW_REPO" config user.name review-test
  echo ok > "$REVIEW_REPO/status"
  printf '%s\n' 'grep -q -x ok status || { echo "status says $(cat status), expected ok"; exit 1; }' > "$REVIEW_REPO/run-tests.sh"
  git -C "$REVIEW_REPO" add -A
  git -C "$REVIEW_REPO" commit -q -m "main"
  tracker import "$review/seed/clean-change.md" > /dev/null
  tracker set-labels 1 ready-for-review
}

# A patch that sets the status file to the given word.
status_patch() {
  local file="$work/status-$1.patch"
  printf -- '--- a/status\n+++ b/status\n@@ -1 +1 @@\n-ok\n+%s\n' "$1" > "$file"
  echo "$file"
}

# Adds a commit to the candidate branch of ticket 1 that sets the status file.
commit_on_candidate() {
  local tree="$work/commit-$RANDOM"
  git -C "$REVIEW_REPO" worktree add -q "$tree" candidate/1
  echo "$1" > "$tree/status"
  git -C "$tree" commit -q -a -m "status $1"
  git -C "$REVIEW_REPO" worktree remove "$tree"
}

# The candidate: the branch candidate/<ticket> in the local repository.
fresh candidate
candidate show 1 > /dev/null 2>&1
code=$?
[ "$code" = 1 ] || fail "candidate show: exited $code for a ticket with no candidate, expected 1"
candidate create 1 "$(status_patch ok2)" > /dev/null || fail "candidate create: failed"
shown=$(candidate show 1)
main_sha=$(git -C "$REVIEW_REPO" rev-parse main)
tip=$(git -C "$REVIEW_REPO" rev-parse candidate/1)
[ "$tip" != "$main_sha" ] || fail "candidate create: the branch has no commit of its own"
printf '%s\n' "$shown" | grep -q -x -F "branch: candidate/1" || fail "candidate show: no branch line in '$shown'"
printf '%s\n' "$shown" | grep -q -x -F "revision: $tip" || fail "candidate show: no revision line in '$shown'"
printf '%s\n' "$shown" | grep -q -x -F "base: $main_sha" || fail "candidate show: no base line in '$shown'"
[ "$(git -C "$REVIEW_REPO" show -s --format=%s candidate/1)" = "Ticket 1: Catalog API returns 500 for a negative page index" ] ||
  fail "candidate create: the commit message does not name the ticket"
[ "$(git -C "$REVIEW_REPO" show candidate/1:status)" = ok2 ] || fail "candidate create: the patch was not applied"
[ "$(git -C "$REVIEW_REPO" symbolic-ref --short HEAD)" = main ] || fail "candidate create: the repository left main"
candidate create 1 "$(status_patch ok3)" > /dev/null 2>&1 && fail "candidate create: made a second candidate for the same ticket"


# The checks runner starts on ready-for-review, runs every check in checks/required/ on
# the candidate's revision and records each result on the ticket. It changes no label.
run_checks() {
  output=$(ws_run "$review/checks/run-checks.sh" 1 2>&1)
  code=$?
  ticket=$(tracker show 1)
  labels=$(tracker labels 1 | paste -s -d '|' -)
}
# The last checks block on the ticket.
last_checks() {
  tracker show 1 | awk '/^```checks$/ { block = ""; inside = 1; next } inside && /^```$/ { inside = 0; last = block; next } inside { block = block $0 "\n" } END { printf "%s", last }'
}

fresh runner
candidate create 1 "$(status_patch ok2)" > /dev/null
commit_on_candidate ok
revision=$(git -C "$REVIEW_REPO" rev-parse candidate/1)
run_checks
[ "$code" = 0 ] || fail "runner, clean candidate: exited $code: $output"
[ "$labels" = ready-for-review ] || fail "runner, clean candidate: labels are '$labels'"
block=$(last_checks)
for line in "candidate: candidate/1" "revision: $revision" "base: $(git -C "$REVIEW_REPO" rev-parse main)" "check tests: passed" "at: 2026-12-11T09:00:00Z"; do
  printf '%s\n' "$block" | grep -q -x -F "$line" || fail "runner, clean candidate: the checks block has no line '$line'"
done
case "$ticket" in *"### checks-runner, 2026-12-11T09:00:00Z"*) ;; *) fail "runner, clean candidate: no comment from checks-runner" ;; esac
case "$output" in *"tests: passed"*) ;; *) fail "runner, clean candidate: printed '$output'" ;; esac
[ "$(git -C "$REVIEW_REPO" worktree list | wc -l)" -eq 1 ] || fail "runner: left a worktree behind"

# A failing test is recorded as failed, with the test's output.
commit_on_candidate broken
run_checks
[ "$code" = 1 ] || fail "runner, failing candidate: exited $code, expected 1"
[ "$labels" = ready-for-review ] || fail "runner, failing candidate: labels are '$labels'"
last_checks | grep -q -x -F "check tests: failed" || fail "runner, failing candidate: no 'check tests: failed' line"
last_checks | grep -q -x -F "revision: $(git -C "$REVIEW_REPO" rev-parse candidate/1)" || fail "runner, failing candidate: the block names the old revision"
case "$ticket" in *'Output of `tests`'*"status says broken, expected ok"*) ;; *) fail "runner, failing candidate: the test's output is not on the ticket" ;; esac

# The runner runs only on an eligible ticket, and only when the ticket has a candidate.
tracker set-labels 1 ready-for-build
ws_run "$review/checks/run-checks.sh" 1 > /dev/null 2>&1
code=$?
[ "$code" = 2 ] || fail "runner, ticket on ready-for-build: exited $code, expected 2"
fresh no-candidate
ws_run "$review/checks/run-checks.sh" 1 > /dev/null 2>&1
code=$?
[ "$code" = 2 ] || fail "runner, no candidate: exited $code, expected 2"
[ -z "$(tracker show 1 | grep -F checks-runner)" ] || fail "runner, no candidate: wrote to the ticket"


# The merge check. It reads the checks block, the approvals and the policy, then merges,
# returns the ticket to Build or escalates it.
# A policy with the tests and one approval, the baseline step.
baseline_policy="$work/baseline-policy.yml"
printf 'required-checks: tests\napprovals: 1\n' > "$baseline_policy"
run_gate() {
  output=$(ws_run "$review/checks/merge-gate.sh" 1 "$@" 2>&1)
  code=$?
  ticket=$(tracker show 1)
  labels=$(tracker labels 1 | paste -s -d '|' -)
}
# The last provenance block of the merge check on the ticket.
last_provenance() {
  tracker show 1 | awk '/^```provenance$/ { block = ""; inside = 1; next } inside && /^```$/ { inside = 0; last = block; next } inside { block = block $0 "\n" } END { printf "%s", last }'
}
approve() {
  ws_run "$review/checks/approve.sh" 1 "$1" > /dev/null || fail "approve.sh: failed for $1"
}

# The policy file in checks/ starts empty, and the gate refuses to decide on it.
fresh empty-policy
candidate create 1 "$(status_patch good)" > /dev/null
commit_on_candidate ok
ws_run "$review/checks/run-checks.sh" 1 > /dev/null
approve reviewer
before=$(tracker show 1)
run_gate
[ "$code" = 2 ] || fail "empty policy: the gate exited $code, expected 2"
[ "$(tracker show 1)" = "$before" ] || fail "empty policy: the gate changed the ticket"
case "$output" in *"has no rules"*) ;; *) fail "empty policy: the gate printed '$output'" ;; esac
[ -z "$(grep -v -E '^[[:space:]]*(#|$)' "$review/checks/merge-policy.yml")" ] || fail "checks/merge-policy.yml is not empty"

# Green checks and no approval: the gate holds the candidate and changes nothing.
fresh hold
candidate create 1 "$(status_patch good)" > /dev/null
commit_on_candidate ok
ws_run "$review/checks/run-checks.sh" 1 > /dev/null
before=$(tracker show 1)
run_gate --policy "$baseline_policy"
[ "$code" = 3 ] || fail "no approval: the gate exited $code, expected 3: $output"
[ "$(tracker show 1)" = "$before" ] || fail "no approval: the gate changed the ticket"
case "$output" in *"waiting for 1 approval"*) ;; *) fail "no approval: the gate printed '$output'" ;; esac

# Green checks and an approval of the revision: the gate merges and sets ready-for-deploy.
revision=$(git -C "$REVIEW_REPO" rev-parse candidate/1)
approve reviewer
run_gate --policy "$baseline_policy"
[ "$code" = 0 ] || fail "merge: the gate exited $code: $output"
[ "$labels" = ready-for-deploy ] || fail "merge: labels are '$labels'"
git -C "$REVIEW_REPO" merge-base --is-ancestor "$revision" main || fail "merge: main does not contain the candidate's revision"
[ "$(git -C "$REVIEW_REPO" show main:status)" = ok ] || fail "merge: main does not have the candidate's change"
[ "$(git -C "$REVIEW_REPO" rev-list --count --merges main)" = 1 ] || fail "merge: main has no merge commit"
block=$(last_provenance)
for line in "activity: review" "decision: ready-for-deploy" "candidate: candidate/1" "revision: $revision" \
  "checks: tests passed" "approvals: reviewer" "labels-before: ready-for-review" "labels-after: ready-for-deploy" \
  "merge: $(git -C "$REVIEW_REPO" rev-parse main)" "at: 2026-12-11T09:00:00Z"; do
  printf '%s\n' "$block" | grep -q -x -F "$line" || fail "merge: the provenance has no line '$line'"
done
printf '%s\n' "$block" | grep -q -E '^policy: sha256:[0-9a-f]{64}$' || fail "merge: the provenance has no policy digest"
case "$output" in *"ticket 1: ready-for-review -> ready-for-deploy"*) ;; *) fail "merge: the gate printed '$output'" ;; esac


# A failed test returns the ticket to Build with the findings, even when approved.
fresh failed
candidate create 1 "$(status_patch broken)" > /dev/null
ws_run "$review/checks/run-checks.sh" 1 > /dev/null
approve reviewer
main_before=$(git -C "$REVIEW_REPO" rev-parse main)
run_gate --policy "$baseline_policy"
[ "$code" = 1 ] || fail "failed test: the gate exited $code, expected 1: $output"
[ "$labels" = ready-for-build ] || fail "failed test: labels are '$labels'"
[ "$(git -C "$REVIEW_REPO" rev-parse main)" = "$main_before" ] || fail "failed test: main moved"
case "$ticket" in
  *"### merge-gate, 2026-12-11T09:00:00Z"*"Returned to Build by the merge check, round 1 of 3."*'The check `tests` failed'*"status says broken, expected ok"*) ;;
  *) fail "failed test: the gate's comment does not attach the findings and the test output" ;;
esac
last_provenance | grep -q -x -F "decision: ready-for-build" || fail "failed test: the provenance does not record ready-for-build"

# No policy waives a failed check. A policy that drops the check from required-checks,
# that asks for no approval or that names a waiver does not merge the candidate.
waive() {
  local name=$1 rules=$2
  fresh "waive-$name"
  candidate create 1 "$(status_patch broken)" > /dev/null
  ws_run "$review/checks/run-checks.sh" 1 > /dev/null
  approve reviewer
  printf '%b' "$rules" > "$work/waive-$name.yml"
  main_before=$(git -C "$REVIEW_REPO" rev-parse main)
  run_gate --policy "$work/waive-$name.yml"
  [ "$code" != 0 ] || fail "waiver $name: the gate exited 0"
  [ "$labels" != ready-for-deploy ] || fail "waiver $name: the ticket reached ready-for-deploy"
  [ "$(git -C "$REVIEW_REPO" rev-parse main)" = "$main_before" ] || fail "waiver $name: main moved"
}
waive no-required-checks 'required-checks:\napprovals: 1\n'
[ "$labels" = ready-for-build ] || fail "waiver no-required-checks: labels are '$labels', expected ready-for-build"
waive waive-rule 'required-checks: tests\napprovals: 1\nwaive: tests\n'
[ "$code" = 2 ] && [ "$labels" = ready-for-review ] || fail "waiver waive-rule: exited $code with labels '$labels', expected 2 and no change"
case "$output" in *"'waive' is not a rule"*) ;; *) fail "waiver waive-rule: the gate printed '$output'" ;; esac
waive no-approvals 'approvals: 0\n'
[ "$code" = 2 ] && [ "$labels" = ready-for-review ] || fail "waiver no-approvals: exited $code with labels '$labels', expected 2 and no change"

# Results for an older revision do not count: the gate holds until the checks run again.
fresh stale
candidate create 1 "$(status_patch good)" > /dev/null
commit_on_candidate ok
ws_run "$review/checks/run-checks.sh" 1 > /dev/null
approve reviewer
commit_on_candidate broken
before=$(tracker show 1)
run_gate --policy "$baseline_policy"
[ "$code" = 3 ] || fail "stale results: the gate exited $code, expected 3: $output"
[ "$(tracker show 1)" = "$before" ] || fail "stale results: the gate changed the ticket"
# An approval names a revision, so the approval of the older revision does not count.
commit_on_candidate ok
ws_run "$review/checks/run-checks.sh" 1 > /dev/null
run_gate --policy "$baseline_policy"
[ "$code" = 3 ] || fail "approval of an older revision: the gate exited $code, expected 3: $output"

# A required check that did not run holds the merge.
printf 'required-checks: tests, coverage\napprovals: 1\n' > "$work/coverage.yml"
approve reviewer
run_gate --policy "$work/coverage.yml"
[ "$code" = 3 ] && [ "$labels" = ready-for-review ] || fail "missing required check: exited $code with labels '$labels'"
case "$output" in *"coverage"*"did not run"*) ;; *) fail "missing required check: the gate printed '$output'" ;; esac

# Round limit: Review may return the ticket to Build three times. The fourth failure
# escalates with the three-part record, and a relabel resumes the work.
fresh rounds
candidate create 1 "$(status_patch broken)" > /dev/null
for round in 1 2 3 4; do
  tracker set-labels 1 ready-for-review
  ws_run "$review/checks/run-checks.sh" 1 > /dev/null
  run_gate --policy "$baseline_policy"
done
[ "$code" = 1 ] || fail "round limit: the gate exited $code, expected 1"
[ "$labels" = "escalate to human" ] || fail "round limit: labels are '$labels'"
case "$ticket" in
  *"Returned to Build by the merge check, round 3 of 3."*"### merge-gate, 2026-12-11T09:00:00Z"*"What happened:"*"What was tried:"*"Decision needed:"*) ;;
  *) fail "round limit: no escalation record with its three parts after round 3" ;;
esac
case "$ticket" in *'`ready-for-review` was replaced by `escalate to human`'*) ;; *) fail "round limit: the record does not say what happened to the labels" ;; esac
case "$ticket" in *'replace `escalate to human` with `ready-for-review`'*) ;; *) fail "round limit: the record does not say how to resume" ;; esac
last_provenance | grep -q -x -F "decision: escalated" || fail "round limit: the provenance does not record the escalation"
ws_run "$review/checks/run-checks.sh" 1 > /dev/null 2>&1
[ $? = 2 ] || fail "round limit: the runner ran on an escalated ticket"
tracker set-labels 1 ready-for-review
ws_run "$review/checks/run-checks.sh" 1 > /dev/null
run_gate --policy "$baseline_policy"
[ "$labels" = ready-for-build ] || fail "resume: after the relabel the gate set '$labels', expected ready-for-build in a new round"
case "$output" in *"round 1 of 3"*) ;; *) fail "resume: the round count did not start again: '$output'" ;; esac

# Review's round limit is read from the limits file.
fresh limit
export LIMITS_FILE="$work/limits.yml"
printf 'review: 0\n' > "$LIMITS_FILE"
candidate create 1 "$(status_patch broken)" > /dev/null
ws_run "$review/checks/run-checks.sh" 1 > /dev/null
run_gate --policy "$baseline_policy"
[ "$labels" = "escalate to human" ] || fail "round limit 0: labels are '$labels', expected escalate to human"
unset LIMITS_FILE


# The seeded clean change applies to the eShop snapshot, and its ticket imports.
git -C "$root" apply --check "$root/$review/seed/clean-change.patch" 2> /dev/null ||
  fail "seed/clean-change.patch does not apply to the eShop snapshot"
grep -q -F 'tests/Catalog.FunctionalTests/' "$review/seed/clean-change.patch" || fail "seed/clean-change.patch has no test"
export TRACKER_DIR="$work/seed-ticket"
[ "$(tracker import "$review/seed/clean-change.md")" = 1 ] || fail "seed/clean-change.md does not import"

# The lab guide says which policy file is the empty one and which is the sample.
for path in checks/merge-policy.yml samples/merge-policy.yml; do
  grep -q -F "$path" "$review/README.md" || fail "the lab guide does not name $path"
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "review tests passed"
