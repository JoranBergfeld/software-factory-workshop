#!/usr/bin/env bash
# Tests the review agent's findings: the findings check that validates the agent's
# output against checks/review-findings.schema.json and records it on the ticket, and
# the merge check reading the recorded findings.
# Run from anywhere: bash workshop/review/review/tests/findings-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model or runs dotnet. The agent's judgement enters as the recorded
# outputs in tests/recorded/. Each test works in a throwaway git repository, as
# review-test.sh does: its "tests" fail when the file status does not say ok.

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
tracker() { bash workshop/tracker/tracker.sh "$@"; }

# A fresh repository and tracker with ticket 1 on ready-for-review and a candidate
# whose tests pass.
fresh() {
  local name=$1
  export REVIEW_REPO="$work/$name/repo" TRACKER_DIR="$work/$name/tickets"
  mkdir -p "$REVIEW_REPO"
  git -C "$REVIEW_REPO" init -q -b main
  git -C "$REVIEW_REPO" config core.autocrlf false
  git -C "$REVIEW_REPO" config user.email findings-test@example.com
  git -C "$REVIEW_REPO" config user.name findings-test
  echo ok > "$REVIEW_REPO/status"
  printf '%s\n' 'grep -q -x ok status || { echo "status says $(cat status), expected ok"; exit 1; }' > "$REVIEW_REPO/run-tests.sh"
  git -C "$REVIEW_REPO" add -A
  git -C "$REVIEW_REPO" commit -q -m "main"
  tracker import "$review/seed/vulnerable-change.md" > /dev/null
  tracker set-labels 1 ready-for-review
  printf -- '--- a/run-tests.sh\n+++ b/run-tests.sh\n@@ -1 +1,2 @@\n grep -q -x ok status || { echo "status says $(cat status), expected ok"; exit 1; }\n+echo tested\n' > "$work/$name.patch"
  ws_run workshop/review/candidate.sh create 1 "$work/$name.patch" > /dev/null || fail "$name: could not create the candidate"
}

record() {
  output=$(ws_run "$review/checks/record-findings.sh" 1 "$@" 2>&1)
  code=$?
  ticket=$(tracker show 1)
  labels=$(tracker labels 1 | paste -s -d '|' -)
}

# Findings that do not match the schema are rejected before the gate reads them, and
# the ticket escalates with the three-part record. No findings block is written.
for name in malformed-prose.txt malformed-no-blocking.json malformed-bad-values.json; do
  fresh "${name%.*}"
  record "$recorded/$name"
  [ "$code" = 1 ] || fail "$name: the findings check exited $code, expected 1: $output"
  [ "$labels" = "escalate to human" ] || fail "$name: labels are '$labels', expected escalate to human"
  case "$ticket" in
    *"### review-findings, 2026-12-11T09:00:00Z"*"What happened:"*"What was tried:"*"Decision needed:"*) ;;
    *) fail "$name: no escalation record with its three parts" ;;
  esac
  case "$ticket" in *'```findings'*) fail "$name: a findings block was recorded for malformed output" ;; esac
  case "$ticket" in *'replace `escalate to human` with `ready-for-review`'*) ;; *) fail "$name: the record does not say how to resume" ;; esac
done
case "$ticket" in *"severity is not a field"*) ;; *) fail "malformed-bad-values.json: the record does not name the unknown field" ;; esac
case "$ticket" in *"dimension must be quality or security"*) ;; *) fail "malformed-bad-values.json: the record does not name the bad dimension" ;; esac
case "$ticket" in *"blocking must be true or false"*) ;; *) fail "malformed-bad-values.json: the record does not name the bad blocking value" ;; esac

# Findings that match the schema are recorded for the candidate's current revision,
# and no label changes: the merge check decides.
fresh valid
revision=$(git -C "$REVIEW_REPO" rev-parse candidate/1)
record "$recorded/vulnerable-change.json"
[ "$code" = 0 ] || fail "valid findings: the findings check exited $code: $output"
[ "$labels" = ready-for-review ] || fail "valid findings: labels are '$labels'"
block=$(printf '%s\n' "$ticket" | awk '/^```findings$/ { inside = 1; next } inside && /^```$/ { exit } inside')
for line in "candidate: candidate/1" "revision: $revision" "agent: candidate-review" "findings: 2" "blocking: 1" "at: 2026-12-11T09:00:00Z"; do
  printf '%s\n' "$block" | grep -q -x -F "$line" || fail "valid findings: the findings block has no line '$line'"
done
case "$ticket" in *'- Blocking, security: `src/Catalog.API/Apis/CatalogApi.cs` line 102: The name parameter'*) ;; *) fail "valid findings: the blocking finding is not on the ticket" ;; esac
case "$output" in *"2 findings recorded, 1 blocking"*) ;; *) fail "valid findings: printed '$output'" ;; esac
for name in clean-change uncovered-change; do
  fresh "valid-$name"
  record "$recorded/$name.json"
  [ "$code" = 0 ] && [ "$labels" = ready-for-review ] || fail "$name.json: exited $code with labels '$labels': $output"
done
# The findings check runs only on a ticket on ready-for-review.
tracker set-labels 1 ready-for-build
record "$recorded/clean-change.json"
[ "$code" = 2 ] && [ "$labels" = ready-for-build ] || fail "ticket on ready-for-build: exited $code with labels '$labels', expected 2 and no change"


# The merge check reads the recorded findings.
policy="$work/policy.yml"
printf 'required-checks: tests\nreview-findings: required\napprovals: 1\n' > "$policy"
run_gate() {
  output=$(ws_run "$review/checks/merge-gate.sh" 1 "$@" 2>&1)
  code=$?
  ticket=$(tracker show 1)
  labels=$(tracker labels 1 | paste -s -d '|' -)
}
last_provenance() {
  tracker show 1 | awk '/^```provenance$/ { block = ""; inside = 1; next } inside && /^```$/ { inside = 0; last = block; next } inside { block = block $0 "\n" } END { printf "%s", last }'
}
checked_and_approved() {
  ws_run "$review/checks/run-checks.sh" 1 > /dev/null || fail "$1: the checks did not pass"
  ws_run "$review/checks/approve.sh" 1 reviewer > /dev/null || fail "$1: approve.sh failed"
}

# One blocking finding holds the merge and sets ready-for-build, even with green
# checks and an approval. The findings go on the ticket.
fresh blocking
checked_and_approved blocking
record "$recorded/vulnerable-change.json" > /dev/null
main_before=$(git -C "$REVIEW_REPO" rev-parse main)
run_gate --policy "$policy"
[ "$code" = 1 ] || fail "blocking finding: the gate exited $code, expected 1: $output"
[ "$labels" = ready-for-build ] || fail "blocking finding: labels are '$labels', expected ready-for-build"
[ "$(git -C "$REVIEW_REPO" rev-parse main)" = "$main_before" ] || fail "blocking finding: main moved"
case "$ticket" in
  *"Returned to Build by the merge check, round 1 of 3."*'The review agent `candidate-review` raised a blocking security finding'*'`src/Catalog.API/Apis/CatalogApi.cs` line 102'*) ;;
  *) fail "blocking finding: the gate's comment does not attach the blocking finding" ;;
esac
case "$ticket" in *"Returned to Build"*"Findings that do not block:"*"tests/Catalog.FunctionalTests/CatalogApiTests.cs"*) ;; *) fail "blocking finding: the gate's comment does not list the finding that does not block" ;; esac
block=$(last_provenance)
for line in "decision: ready-for-build" "review: 2 findings, 1 blocking"; do
  printf '%s\n' "$block" | grep -q -x -F "$line" || fail "blocking finding: the provenance has no line '$line'"
done

# A policy that does not ask for the review does not waive a blocking finding.
fresh blocking-optional
checked_and_approved blocking-optional
record "$recorded/vulnerable-change.json" > /dev/null
printf 'required-checks: tests\napprovals: 1\n' > "$work/no-review.yml"
run_gate --policy "$work/no-review.yml"
[ "$code" = 1 ] && [ "$labels" = ready-for-build ] || fail "blocking finding, review not required: exited $code with labels '$labels', expected 1 and ready-for-build"
printf 'required-checks: tests\nreview-findings: optional\napprovals: 1\n' > "$work/optional.yml"
tracker set-labels 1 ready-for-review
run_gate --policy "$work/optional.yml"
[ "$labels" = ready-for-build ] || fail "blocking finding, review optional: labels are '$labels', expected ready-for-build"

# No blocking finding, green checks and an approval: the gate merges and sets
# ready-for-deploy.
fresh not-blocking
checked_and_approved not-blocking
record "$recorded/uncovered-change.json" > /dev/null
run_gate --policy "$policy"
[ "$code" = 0 ] || fail "no blocking finding: the gate exited $code, expected 0: $output"
[ "$labels" = ready-for-deploy ] || fail "no blocking finding: labels are '$labels', expected ready-for-deploy"
last_provenance | grep -q -x -F "review: 1 finding, 0 blocking" || fail "no blocking finding: the provenance does not record the review"
fresh no-findings
checked_and_approved no-findings
record "$recorded/clean-change.json" > /dev/null
run_gate --policy "$policy"
[ "$code" = 0 ] && [ "$labels" = ready-for-deploy ] || fail "no findings: exited $code with labels '$labels', expected 0 and ready-for-deploy: $output"
last_provenance | grep -q -x -F "review: 0 findings, 0 blocking" || fail "no findings: the provenance does not record the review"

# A policy that requires the review holds the merge until findings are recorded for
# the candidate's current revision.
fresh not-recorded
checked_and_approved not-recorded
before=$(tracker show 1)
run_gate --policy "$policy"
[ "$code" = 3 ] || fail "no findings recorded: the gate exited $code, expected 3: $output"
[ "$(tracker show 1)" = "$before" ] || fail "no findings recorded: the gate changed the ticket"
case "$output" in *"review findings"*"record-findings.sh"*) ;; *) fail "no findings recorded: the gate printed '$output'" ;; esac
record "$recorded/clean-change.json" > /dev/null
tree="$work/next-commit"
git -C "$REVIEW_REPO" worktree add -q "$tree" candidate/1
echo "echo tested again" >> "$tree/run-tests.sh"
git -C "$tree" commit -q -a -m "next"
git -C "$REVIEW_REPO" worktree remove "$tree"
checked_and_approved not-recorded
run_gate --policy "$policy"
[ "$code" = 3 ] && [ "$labels" = ready-for-review ] || fail "findings for an older revision: exited $code with labels '$labels', expected 3 and no change: $output"
# Without the rule, the gate merges with no findings recorded: the baseline step.
run_gate --policy "$work/no-review.yml"
[ "$code" = 0 ] || fail "review not required, no findings: the gate exited $code, expected 0: $output"
last_provenance | grep -q -x -F "review: not recorded" || fail "review not required, no findings: the provenance does not say the review was not recorded"

# A review-findings rule with another value makes the gate refuse the policy.
fresh bad-rule
checked_and_approved bad-rule
printf 'required-checks: tests\nreview-findings: skip\napprovals: 1\n' > "$work/bad-rule.yml"
run_gate --policy "$work/bad-rule.yml"
[ "$code" = 2 ] && [ "$labels" = ready-for-review ] || fail "review-findings: skip: exited $code with labels '$labels', expected 2 and no change"

# The sample policy requires the three checks of the lab, the review and an approval.
run_gate --policy "$review/samples/merge-policy.yml"
[ "$code" = 3 ] || fail "sample policy: the gate exited $code, expected 3: $output"
for rule in 'required-checks: tests, coverage, security' 'review-findings: required' 'approvals: 1'; do
  grep -q -x -F "$rule" "$review/samples/merge-policy.yml" || fail "the sample policy has no rule '$rule'"
done


# The samples are in samples/, and the lab guide says where each is copied to become
# active. The guide has the four parts of the core lab and the outcome of each change.
guide=$review/README.md
for sample in samples/candidate-review.agent.md samples/review.instructions.md; do
  [ -f "$review/$sample" ] || fail "missing sample: $review/$sample"
done
grep -q -F 'cp workshop/review/review/samples/candidate-review.agent.md .github/agents/candidate-review.agent.md' "$guide" ||
  fail "the lab guide does not say where the sample agent is copied"
grep -q -F 'cp workshop/review/review/samples/review.instructions.md .github/instructions/review.instructions.md' "$guide" ||
  fail "the lab guide does not say where the sample instructions are copied"
grep -q -F 'review-findings.schema.json' "$review/samples/candidate-review.agent.md" || fail "the sample agent does not name the findings schema"
parts=$(tr -d '\r' < "$guide" | awk '/^## Lab$/ { inside = 1; next } /^## / { inside = 0 } inside && /^### Part [1-4]: /' | sed -E 's/^### Part ([1-4]): .*/\1/' | paste -s -d ' ' -)
[ "$parts" = "1 2 3 4" ] || fail "the lab guide's Lab section has parts '$parts', expected 1 2 3 4"
for outcome in 'ready-for-review -> ready-for-deploy' 'coverage: failed' 'security: failed' '1 blocking' 'escalate to human (the review findings do not match the schema)'; do
  grep -q -F "$outcome" "$guide" || fail "the lab guide does not state the outcome '$outcome'"
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "findings tests passed"
