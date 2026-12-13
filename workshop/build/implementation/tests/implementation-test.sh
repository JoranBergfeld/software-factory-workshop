#!/usr/bin/env bash
# Tests the Build checkpoint: the handoff command, the escalation command with a
# recorded run, the invocation of the starter agent and the seeded ticket.
# Run from anywhere: bash workshop/build/implementation/tests/implementation-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model or runs Chromium. Each test works in a throwaway git repository
# and a throwaway tickets folder.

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
build=workshop/build/implementation
seed=$build/seed/catalog-name-search-ignores-case.md
tracker() { bash workshop/tracker/tracker.sh "$@"; }

# A fresh repository and tracker: main has one source file and one test file, and
# ticket 1 is the seeded ticket on ready-for-build, as Classification leaves it.
fresh() {
  local name=$1
  export REVIEW_REPO="$work/$name/repo" TRACKER_DIR="$work/$name/tickets"
  mkdir -p "$REVIEW_REPO/app/js" "$REVIEW_REPO/e2e"
  git -C "$REVIEW_REPO" init -q -b main
  git -C "$REVIEW_REPO" config core.autocrlf false
  git -C "$REVIEW_REPO" config user.email build-test@example.com
  git -C "$REVIEW_REPO" config user.name build-test
  echo old > "$REVIEW_REPO/app/js/catalog.js"
  echo old > "$REVIEW_REPO/app/js/catalog.test.js"
  git -C "$REVIEW_REPO" add -A
  git -C "$REVIEW_REPO" commit -q -m "main"
  tracker import "$seed" > /dev/null
  tracker set-labels 1 ready-for-build size:small type:bug
}

# Creates candidate/1 with a commit that changes the given files.
candidate_changing() {
  local tree="$work/tree-$RANDOM" file
  git -C "$REVIEW_REPO" worktree add -q -b candidate/1 "$tree" main
  for file in "$@"; do echo new > "$tree/$file"; done
  git -C "$tree" commit -q -a -m "Ticket 1: Catalog name search ignores case"
  git -C "$REVIEW_REPO" worktree remove "$tree"
}

labels() { tracker labels 1 | paste -s -d '|' -; }

# The seeded ticket imports with its title and has acceptance criteria.
fresh seed
tracker list | grep -q -F 'Catalog name search ignores case' || fail "seed: the ticket does not import with its title"
tracker show 1 | grep -q -x -F '## Acceptance criteria' || fail "seed: the ticket has no acceptance criteria"


# The handoff command sets ready-for-review only when the ticket has a candidate.
handoff() {
  output=$(ws_run "$build/checks/handoff.sh" 1 "$@" 2>&1)
  code=$?
}

fresh no-candidate
before=$(tracker show 1)
handoff
[ "$code" = 1 ] || fail "handoff, no candidate: exited $code, expected 1: $output"
[ "$(labels)" = "ready-for-build|size:small|type:bug" ] || fail "handoff, no candidate: labels are '$(labels)'"
[ "$(tracker show 1)" = "$before" ] || fail "handoff, no candidate: the ticket changed"
case "$output" in *"no candidate"*) ;; *) fail "handoff, no candidate: printed '$output'" ;; esac

fresh no-tests
candidate_changing app/js/catalog.js
before=$(tracker show 1)
handoff
[ "$code" = 1 ] || fail "handoff, candidate without tests: exited $code, expected 1: $output"
[ "$(tracker show 1)" = "$before" ] || fail "handoff, candidate without tests: the ticket changed"
case "$output" in *"needs a shop test"*) ;; *) fail "handoff, candidate without tests: printed '$output'" ;; esac

fresh empty-candidate
git -C "$REVIEW_REPO" branch candidate/1 main
handoff
[ "$code" = 1 ] || fail "handoff, candidate with no commit of its own: exited $code, expected 1: $output"
[ "$(labels)" = "ready-for-build|size:small|type:bug" ] || fail "handoff, candidate with no commit: labels are '$(labels)'"

# A candidate that changes the diff-coverage threshold, a file a person owns, is refused.
fresh threshold
mkdir -p "$REVIEW_REPO/workshop/review"
echo "diff-coverage: 100" > "$REVIEW_REPO/workshop/review/coverage.yml"
git -C "$REVIEW_REPO" add -A
git -C "$REVIEW_REPO" commit -q -m "the threshold"
candidate_changing app/js/catalog.js app/js/catalog.test.js workshop/review/coverage.yml
handoff
[ "$code" = 1 ] || fail "handoff, candidate that changes the threshold: exited $code, expected 1: $output"
[ "$(labels)" = "ready-for-build|size:small|type:bug" ] || fail "handoff, candidate that changes the threshold: labels are '$(labels)'"
case "$output" in *"workshop/review/coverage.yml"*) ;; *) fail "handoff, candidate that changes the threshold: printed '$output'" ;; esac

fresh candidate
candidate_changing app/js/catalog.js app/js/catalog.test.js
revision=$(git -C "$REVIEW_REPO" rev-parse candidate/1)
handoff
[ "$code" = 0 ] || fail "handoff, candidate: exited $code, expected 0: $output"
[ "$(labels)" = "ready-for-review|size:small|type:bug" ] || fail "handoff, candidate: labels are '$(labels)'"
ticket=$(tracker show 1)
case "$ticket" in *"### implementation, 2026-12-11T09:00:00Z"*) ;; *) fail "handoff, candidate: no comment from implementation" ;; esac
for line in '```handoff' "candidate: candidate/1" "revision: $revision" "base: $(git -C "$REVIEW_REPO" rev-parse main)" "labels-before: ready-for-build, size:small, type:bug" "labels-after: ready-for-review, size:small, type:bug"; do
  printf '%s\n' "$ticket" | grep -q -x -F "$line" || fail "handoff, candidate: the ticket has no line '$line'"
done
case "$output" in *"ready-for-build -> ready-for-review"*) ;; *) fail "handoff, candidate: printed '$output'" ;; esac

# A second handoff finds the ticket on ready-for-review and changes nothing.
before=$(tracker show 1)
handoff
[ "$code" = 2 ] || fail "handoff, ticket already on ready-for-review: exited $code, expected 2"
[ "$(tracker show 1)" = "$before" ] || fail "handoff, ticket already on ready-for-review: the ticket changed"

# --agent names the author of the handoff comment.
fresh agent-name
candidate_changing app/js/catalog.js app/js/catalog.test.js
handoff --agent my-builder
tracker show 1 | grep -q '^### my-builder, ' || fail "handoff: --agent does not name the author of the comment"

# An escalated ticket is not handed over.
fresh escalated
candidate_changing app/js/catalog.js app/js/catalog.test.js
tracker set-labels 1 "escalate to human" size:small type:bug
handoff
[ "$code" = 2 ] || fail "handoff, escalated ticket: exited $code, expected 2"
[ "$(labels)" = "escalate to human|size:small|type:bug" ] || fail "handoff, escalated ticket: labels are '$(labels)'"


# A recorded run that ends in escalation: the agent used up its retries and wrote the
# three-part record. The escalation command replaces ready-for-build with escalate to
# human and puts the record on the ticket.
escalate() {
  output=$(ws_run "$build/checks/escalate.sh" 1 "$@" 2>&1)
  code=$?
}
recorded=$build/tests/recorded

fresh escalation
escalate "$recorded/retries-used-up.md"
[ "$code" = 0 ] || fail "escalate, recorded run: exited $code, expected 0: $output"
[ "$(labels)" = "escalate to human|size:small|type:bug" ] || fail "escalate, recorded run: labels are '$(labels)'"
ticket=$(tracker show 1)
case "$ticket" in *"### implementation, 2026-12-11T09:00:00Z"*) ;; *) fail "escalate, recorded run: no comment from implementation" ;; esac
# The three parts, each on its own line, in order.
parts=$(printf '%s\n' "$ticket" | grep -E '^(What happened|What was tried|Decision needed): .' | cut -d : -f 1 | paste -s -d '|' -)
[ "$parts" = "What happened|What was tried|Decision needed" ] || fail "escalate, recorded run: the record's parts are '$parts'"
case "$ticket" in *"replace \`escalate to human\` with \`ready-for-build\`"*) ;; *) fail "escalate, recorded run: the record does not say how to resume" ;; esac
case "$output" in *"ready-for-build -> escalate to human"*) ;; *) fail "escalate, recorded run: printed '$output'" ;; esac
ws_run workshop/escalation/eligible.sh 1 implementation > /dev/null && fail "escalate: the escalated ticket is still eligible for implementation"
ws_run "$build/checks/handoff.sh" 1 > /dev/null 2>&1
[ "$?" = 2 ] || fail "escalate: the handoff command did not refuse the escalated ticket"

# A person resumes by replacing escalate to human with ready-for-build.
tracker set-labels 1 ready-for-build size:small type:bug
ws_run workshop/escalation/eligible.sh 1 implementation > /dev/null || fail "escalate: the relabelled ticket is not eligible for implementation"

# A record without its three parts changes nothing.
for broken in missing-decision.md empty-what-was-tried.md; do
  fresh "broken-$broken"
  before=$(tracker show 1)
  escalate "$recorded/$broken"
  [ "$code" = 2 ] || fail "escalate, $broken: exited $code, expected 2"
  [ "$(tracker show 1)" = "$before" ] || fail "escalate, $broken: the ticket changed"
done
fresh no-record
escalate "$work/no-such-record.md"
[ "$code" = 2 ] || fail "escalate, no record file: exited $code, expected 2"

# A ticket that is not on ready-for-build is not escalated by Build.
fresh not-eligible
tracker set-labels 1 ready-for-review size:small type:bug
escalate "$recorded/retries-used-up.md"
[ "$code" = 2 ] || fail "escalate, ticket on ready-for-review: exited $code, expected 2"
[ "$(labels)" = "ready-for-review|size:small|type:bug" ] || fail "escalate, ticket on ready-for-review: labels are '$(labels)'"

# The invocation runs Copilot CLI with the implementation agent on an eligible ticket,
# with the tool limits as flags. A stand-in for copilot records its arguments.
stub="$work/copilot"
printf '%s\n' '#!/usr/bin/env bash' 'printf "%s\n" "$@" > "$COPILOT_ARGS"' > "$stub"
export IMPLEMENT_COPILOT="bash $stub" COPILOT_ARGS="$work/copilot-args"
implement() {
  rm -f "$COPILOT_ARGS"
  output=$(ws_run "$build/samples/implement.sh" 1 2>&1)
  code=$?
}

fresh invocation
implement
[ "$code" = 0 ] || fail "invocation: exited $code, expected 0: $output"
if [ -f "$COPILOT_ARGS" ]; then
  args=$(cat "$COPILOT_ARGS")
  for arg in --agent=implementation --no-ask-user "--deny-tool=shell(git push:*)" "--deny-tool=shell(git commit --amend:*)" "--deny-tool=shell(git commit --no-verify:*)"; do
    printf '%s\n' "$args" | grep -q -x -F -- "$arg" || fail "invocation: copilot was not given $arg"
  done
  printf '%s\n' "$args" | grep -q -F 'ticket 1' || fail "invocation: the prompt does not name ticket 1"
else
  fail "invocation: copilot was not run"
fi

tracker set-labels 1 "escalate to human" size:small type:bug
implement
[ "$code" = 2 ] || fail "invocation, escalated ticket: exited $code, expected 2"
[ -f "$COPILOT_ARGS" ] && fail "invocation, escalated ticket: copilot was run"


# The samples: the agent and its configuration name each other and the commands above.
agent=$build/samples/implementation.agent.md
config=$build/samples/implementation-config/SKILL.md
grep -q -x 'name: implementation' "$agent" 2> /dev/null || fail "samples: the agent is not named implementation"
grep -q -x 'name: implementation-config' "$config" 2> /dev/null || fail "samples: the configuration is not the skill implementation-config"
for text in implementation-config checks/handoff.sh checks/escalate.sh 'limit.sh build' 'eligible.sh'; do
  grep -q -F "$text" "$agent" 2> /dev/null || fail "samples: the agent does not mention $text"
done
for heading in '## Service context' '## Limits' '## Checks' '## Handoff'; do
  grep -q -x -F "$heading" "$config" 2> /dev/null || fail "samples: the configuration has no section $heading"
done
for name in $(ls .github/skills); do
  [ "$name" != implementation-config ] || fail "samples: eShop or the checkpoint already has a skill named implementation-config"
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "implementation tests passed"
