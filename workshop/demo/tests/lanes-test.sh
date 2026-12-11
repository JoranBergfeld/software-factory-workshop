#!/usr/bin/env bash
# Tests the second part of the instructor demonstration: the runner,
# workshop/demo/run-activity.sh, on Specification, Build and Review, and the
# demonstration's policies and workflows.
# Run from anywhere: bash workshop/demo/tests/lanes-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions of the scripts (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model, GitHub or dotnet. A stand-in `gh` answers `gh issue view`,
# `gh pr view` and `gh pr list` from recorded JSON and logs every other call. A stand-in
# `copilot` runs a script per agent that does what the recorded agent did: it writes a
# spec, a critique, a candidate or a findings file. Build and Review work in a throwaway
# git repository with a bare repository as its origin, as the Review lab's tests do:
# their "tests" fail when the file status does not say ok.

set -u
cd "$(dirname "$0")/../../.." || exit 1
. workshop/test-helpers.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

command -v jq > /dev/null || { echo "FAIL: jq is not installed"; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
demo=workshop/demo
recorded=$demo/tests/recorded
export TRACKER_NOW=2026-12-11T09:00:00Z
export REVIEW_TESTS_COMMAND="bash run-tests.sh"
export ISSUE=7

# The stand-ins.
mkdir -p "$work/bin" "$work/agents"
cat > "$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Stand-in for the GitHub CLI.
log() {
  {
    printf 'gh'
    for arg in "$@"; do printf ' [%s]' "$arg"; done
    printf '\n'
    previous=
    for arg in "$@"; do
      [ "$previous" = --body-file ] && { echo "--- body"; cat "$arg"; echo "--- end"; }
      previous=$arg
    done
  } >> "$FAKE_GH_LOG"
}
case "$1 $2" in
  "issue view") cat "$FAKE_ISSUE"; exit 0 ;;
  "pr view") cat "$FAKE_PR"; exit 0 ;;
  "pr list") log "$@"; cat "${FAKE_PR_LIST:-/dev/null}" 2> /dev/null || echo '[]'; exit 0 ;;
  "pr create") log "$@"; echo "https://github.com/owner/eshop-factory-demo/pull/12"; exit 0 ;;
  "pr merge") log "$@"; exit "${FAKE_MERGE_STATUS:-0}" ;;
esac
log "$@"
EOF
cat > "$work/bin/copilot" <<'EOF'
#!/usr/bin/env bash
# Stand-in for Copilot CLI: logs its arguments and runs the script of the agent it was
# asked for, $FAKE_AGENTS/<agent>.sh. A run without --agent that names to-spec runs to-spec.sh.
agent=
previous=
for arg in "$@"; do
  case "$arg" in --agent=*) agent=${arg#--agent=} ;; esac
  [ "$previous" = --agent ] && agent=$arg
  previous=$arg
done
if [ -z "$agent" ]; then
  case "$*" in *to-spec*) agent=to-spec ;; esac
fi
{
  printf 'copilot'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$FAKE_COPILOT_LOG"
[ -f "$FAKE_AGENTS/$agent.sh" ] || exit 1
bash "$FAKE_AGENTS/$agent.sh"
EOF
chmod +x "$work/bin/gh" "$work/bin/copilot"
ws_shim "$work/bin"
export FAKE_AGENTS="$work/agents"

# Writes a recorded issue as `gh issue view --json number,title,body,labels,comments`
# prints it. Usage: issue_json <body file> <label>...
# COMMENTS, a JSON list, sets the comments (default none).
issue_json() {
  local body_file=$1
  shift
  jq -n --arg title "$(tr -d '\r\n' < "$demo/issue/title.txt")" --rawfile body "$body_file" \
    --argjson comments "${COMMENTS:-[]}" \
    '{number: 7, title: $title, body: $body, labels: ($ARGS.positional | map({name: .})), comments: $comments}' \
    --args "$@" > "$FAKE_ISSUE"
}

# Runs one activity the way its workflow does. Usage: run <case name> <activity> <number>
# Leaves the runner's output in $output, the exit code of the last failing step in $code
# (0 when every step passed), the GitHub calls in $calls and the Copilot calls in $agent_calls.
run() {
  local name=$1 activity=$2 number=$3 step steps="mirror agent apply"
  local dir="$work/$name"
  [ "$activity" = review ] && steps="mirror agent checks apply"
  rm -rf "$dir/tickets" "$dir/runs" "$dir/work"
  mkdir -p "$dir"
  export TRACKER_DIR="$dir/tickets" DEMO_RUNS_DIR="$dir/runs" DEMO_WORK_DIR="$dir/work"
  export FAKE_GH_LOG="$dir/gh.log" FAKE_COPILOT_LOG="$dir/copilot.log"
  : > "$FAKE_GH_LOG"
  : > "$FAKE_COPILOT_LOG"
  output=
  code=0
  for step in $steps; do
    output+=$(PATH="$work/bin:$PATH" ws_run "$demo/run-activity.sh" "$step" "$activity" "$number" 2>&1)$'\n'
    local status=$?
    [ "$status" = 0 ] || code=$status
  done
  calls=$(cat "$FAKE_GH_LOG")
  agent_calls=$(cat "$FAKE_COPILOT_LOG")
}

has() {
  printf '%s\n' "$2" | grep -q -F -- "$3" || fail "$1: expected '$3' in: $2"
}
lacks() {
  printf '%s\n' "$2" | grep -q -F -- "$3" && fail "$1: did not expect '$3' in: $2"
}
# The line number of the first GitHub call that holds the text, or 9999.
line_of() {
  printf '%s\n' "$calls" | grep -n -F -- "$1" | head -1 | cut -d: -f1 | grep . || echo 9999
}

export FAKE_ISSUE="$work/issue.json" FAKE_PR="$work/pr.json"
title=$(tr -d '\r\n' < "$demo/issue/title.txt")

# ---------------------------------------------------------------------------
# Specification: to-spec drafts, spec-critic critiques, graduation sets ready-for-build.

# to-spec writes the recorded spec into the ticket with the lab's command.
cat > "$work/agents/to-spec.sh" <<EOF
bash "$PWD/workshop/specification/spec-writing/checks/write-spec.sh" 7 < "$PWD/$recorded/spec.md"
EOF
# spec-critic posts the recorded critique, or the one in FAKE_CRITIQUE.
cat > "$work/agents/spec-critic.sh" <<EOF
bash "$PWD/workshop/tracker/tracker.sh" comment 7 spec-critic < "\${FAKE_CRITIQUE:-$PWD/$recorded/critique.md}"
EOF

# The demo's category, feature/medium, is pre-authorized: a draft that passes the
# build-ready check, with every criterion verifiable, goes to ready-for-build at once.
issue_json "$demo/issue/body.md" ready-for-spec type:feature size:medium
run spec-graduates spec-writing 7
[ "$code" = 0 ] || fail "spec: a step exited $code: $output"
has "spec" "$calls" "gh [issue] [edit] [7] [--add-label] [ready-for-build] [--remove-label] [ready-for-spec]"
has "spec" "$calls" "gh [issue] [edit] [7] [--body-file]"
body=$(printf '%s\n' "$calls" | awk '/^gh \[issue\] \[edit\] \[7\] \[--body-file\]/ { inside = 1; next } inside && /^--- end$/ { exit } inside && !/^--- body$/')
has "spec body" "$body" "## Spec"
lacks "spec body" "$body" "## Comments"
has "spec body" "$body" "## What to change"
has "spec body" "$body" "returns 400 with a problem details body"
has "spec" "$calls" "### spec-critic, "
has "spec" "$calls" "Verifiable criteria: 5 of 5"
has "spec" "$calls" "Graduated: feature/medium. No person approved this spec."
[ "$(line_of '[--body-file]')" -lt "$(line_of '[--add-label] [ready-for-build]')" ] ||
  fail "spec: the label moved before the spec was written into the issue"
[ "$(line_of '[comment]')" -lt "$(line_of '[--add-label] [ready-for-build]')" ] ||
  fail "spec: the label moved before the comment was posted"
has "spec agents" "$agent_calls" "to-spec"
has "spec agents" "$agent_calls" "[--agent] [spec-critic]"
lacks "spec agents" "$agent_calls" "--allow-all"
lacks "spec agents" "$agent_calls" "$title"

# A critique that finds a criterion unverifiable: no graduation. A person decides, so
# escalate to human replaces ready-for-spec, with the three-part record.
issue_json "$demo/issue/body.md" ready-for-spec type:feature size:medium
export FAKE_CRITIQUE="$PWD/$recorded/critique-unverifiable.md"
run spec-unverifiable spec-writing 7
unset FAKE_CRITIQUE
[ "$code" = 0 ] || fail "spec unverifiable: a step exited $code: $output"
has "spec unverifiable" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-spec]"
lacks "spec unverifiable" "$calls" "[ready-for-build]"
has "spec unverifiable" "$calls" "What happened:"
has "spec unverifiable" "$calls" "What was tried:"
has "spec unverifiable" "$calls" "Decision needed:"
has "spec unverifiable" "$calls" "Verifiable criteria: 4 of 5"
has "spec unverifiable" "$calls" "[--body-file]"

# to-spec writes nothing: escalate, and the issue body is left alone.
mv "$work/agents/to-spec.sh" "$work/agents/to-spec.off"
issue_json "$demo/issue/body.md" ready-for-spec type:feature size:medium
run spec-no-draft spec-writing 7
mv "$work/agents/to-spec.off" "$work/agents/to-spec.sh"
has "no draft" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-spec]"
has "no draft" "$calls" "to-spec wrote no spec"
lacks "no draft" "$calls" "gh [issue] [edit] [7] [--body-file]"
lacks "no draft" "$calls" "[ready-for-build]"

# A critique from an earlier run, mirrored from the issue's comments, does not count:
# spec-critic must critique this draft.
mv "$work/agents/spec-critic.sh" "$work/agents/spec-critic.off"
COMMENTS=$(jq -n --rawfile critique "$recorded/critique.md" \
  '[{author: {login: "factory-bot"}, createdAt: "2026-12-10T09:00:00Z", body: ("### spec-critic, 2026-12-10T09:00:00Z\n\n" + $critique)}]')
export COMMENTS
issue_json "$demo/issue/body.md" ready-for-spec type:feature size:medium
run spec-old-critique spec-writing 7
unset COMMENTS
mv "$work/agents/spec-critic.off" "$work/agents/spec-critic.sh"
has "old critique" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-spec]"
has "old critique" "$calls" "spec-critic did not critique"

# An agent that moves a label on the mirrored ticket has no effect.
cat > "$work/agents/spec-critic-tamper.sh" <<EOF
bash "$PWD/workshop/tracker/tracker.sh" set-labels 7 ready-for-deploy
bash "$PWD/workshop/tracker/tracker.sh" comment 7 spec-critic < "$PWD/$recorded/critique-unverifiable.md"
EOF
mv "$work/agents/spec-critic.sh" "$work/agents/spec-critic.keep"
cp "$work/agents/spec-critic-tamper.sh" "$work/agents/spec-critic.sh"
issue_json "$demo/issue/body.md" ready-for-spec type:feature size:medium
run spec-tamper spec-writing 7
mv "$work/agents/spec-critic.keep" "$work/agents/spec-critic.sh"
lacks "spec tamper" "$calls" "ready-for-deploy"
has "spec tamper" "$calls" "[--add-label] [escalate to human]"

# A category the demonstration did not pre-authorize waits for a person's approval.
issue_json "$demo/issue/body.md" ready-for-spec type:bug size:medium
run spec-other-category spec-writing 7
has "other category" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-spec]"
has "other category" "$calls" "grants no graduation to bug/medium"

# The demonstration's graduation policy grants feature/medium and nothing else, and the
# ledger is within its thresholds for that category.
GRADUATION_POLICY=$demo/policy/graduation-policy.yml ws_run workshop/specification/spec-writing/checks/ledger.sh feature/medium > "$work/ledger.out" 2>&1 ||
  fail "graduation policy: feature/medium is outside the thresholds: $(cat "$work/ledger.out")"
grep -q -x 'grant: yes' "$work/ledger.out" || fail "graduation policy: feature/medium is not granted"
grants=$(tr -d '\r' < "$demo/policy/graduation-policy.yml" | grep -c -E '^[[:space:]]+grant: yes')
[ "$grants" = 1 ] || fail "graduation policy: $grants categories are granted, expected only feature/medium"

# An issue that is not on ready-for-spec is left alone.
issue_json "$demo/issue/body.md" ready-for-build type:feature size:medium
run spec-not-eligible spec-writing 7
[ -z "$calls" ] || fail "spec not eligible: GitHub was called: $calls"
[ -z "$agent_calls" ] || fail "spec not eligible: an agent ran: $agent_calls"

# ---------------------------------------------------------------------------
# Build and Review work in a throwaway repository with a bare origin.

# A fresh repository and origin. main holds the files the checks and the risk
# assessment read: the status the tests check, the risk-path list and the services.
fresh_repo() {
  local dir="$work/$1"
  rm -rf "$dir/repo" "$dir/origin.git"
  mkdir -p "$dir"
  export REVIEW_REPO="$dir/repo"
  git init -q --bare -b main "$dir/origin.git"
  git init -q -b main "$REVIEW_REPO"
  git -C "$REVIEW_REPO" config core.autocrlf false
  git -C "$REVIEW_REPO" config user.email lanes-test@example.com
  git -C "$REVIEW_REPO" config user.name lanes-test
  mkdir -p "$REVIEW_REPO/workshop/review/review/checks" "$REVIEW_REPO/src/Catalog.API" \
    "$REVIEW_REPO/src/Identity.API" "$REVIEW_REPO/tests/Catalog.FunctionalTests"
  echo ok > "$REVIEW_REPO/status"
  printf '%s\n' '[ "$(cat status)" = ok ] || { echo "status says $(cat status), expected ok"; exit 1; }' > "$REVIEW_REPO/run-tests.sh"
  tr -d '\r' < workshop/review/review/checks/risk-paths.txt > "$REVIEW_REPO/workshop/review/review/checks/risk-paths.txt"
  echo catalog > "$REVIEW_REPO/src/Catalog.API/CatalogApi.cs"
  echo identity > "$REVIEW_REPO/src/Identity.API/Program.cs"
  echo test > "$REVIEW_REPO/tests/Catalog.FunctionalTests/CatalogApiTests.cs"
  git -C "$REVIEW_REPO" add -A
  git -C "$REVIEW_REPO" commit -q -m main
  git -C "$REVIEW_REPO" remote add origin "$dir/origin.git"
  git -C "$REVIEW_REPO" push -q origin main
}

# Commits a change to candidate/7 in a repository: one line appended to each file given.
# Usage: commit_candidate <repository> <file>...
commit_candidate() {
  local repo=$1 tree="$work/tree-$RANDOM"
  shift
  if git -C "$repo" show-ref --verify --quiet refs/heads/candidate/7; then
    git -C "$repo" worktree add -q "$tree" candidate/7
  else
    git -C "$repo" worktree add -q -b candidate/7 "$tree" main
  fi
  for file in "$@"; do
    mkdir -p "$tree/$(dirname "$file")"
    echo changed >> "$tree/$file"
  done
  git -C "$tree" add -A
  git -C "$tree" commit -q -m "Ticket 7: change"
  git -C "$repo" worktree remove "$tree"
}

# ---------------------------------------------------------------------------
# Build: the implementation agent makes a candidate, the handoff command accepts it,
# the runner pushes it and opens a pull request that links to the issue.

cat > "$work/agents/implementation.sh" <<EOF
source "$work/lanes-agent.sh"
commit_candidate "\$REVIEW_REPO" src/Catalog.API/CatalogApi.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs
EOF
# The helper the agent scripts share.
cat > "$work/lanes-agent.sh" <<'EOF'
# Sourced by the stand-in agents of lanes-test.sh. Not a test.
commit_candidate() {
  local repo=$1 tree
  shift
  tree=$(mktemp -d)
  rmdir "$tree"
  if git -C "$repo" show-ref --verify --quiet refs/heads/candidate/7; then
    git -C "$repo" worktree add -q "$tree" candidate/7
  else
    git -C "$repo" worktree add -q -b candidate/7 "$tree" main
  fi
  for file in "$@"; do
    mkdir -p "$tree/$(dirname "$file")"
    echo changed >> "$tree/$file"
  done
  git -C "$tree" add -A
  git -C "$tree" commit -q -m "Ticket 7: change"
  git -C "$repo" worktree remove "$tree"
}
EOF

fresh_repo build-handoff
issue_json "$demo/issue/body.md" ready-for-build type:feature size:medium
run build-handoff implementation 7
[ "$code" = 0 ] || fail "build: a step exited $code: $output"
has "build agent" "$agent_calls" "[--agent=implementation]"
has "build agent" "$agent_calls" "[Implement ticket 7 from the Markdown tracker."
has "build agent" "$agent_calls" "[--deny-tool=shell(git push:*)]"
lacks "build agent" "$agent_calls" "$title"
has "build" "$calls" "gh [issue] [edit] [7] [--add-label] [ready-for-review] [--remove-label] [ready-for-build]"
has "build" "$calls" "Handed over to Review."
has "build" "$calls" "candidate: candidate/7"
has "build" "$calls" "gh [pr] [create] [--base] [main] [--head] [candidate/7]"
pr_body=$(printf '%s\n' "$calls" | awk '/^gh \[pr\] \[create\]/ { inside = 1; next } inside && /^--- end$/ { exit } inside && !/^--- body$/')
has "build pull request" "$pr_body" "#7"
revision=$(git -C "$REVIEW_REPO" rev-parse candidate/7)
[ "$(git -C "$work/build-handoff/origin.git" rev-parse candidate/7 2> /dev/null)" = "$revision" ] ||
  fail "build: candidate/7 was not pushed to origin"
[ "$(line_of '[--add-label] [ready-for-review]')" -lt "$(line_of '[pr] [create]')" ] ||
  fail "build: the pull request was opened before ready-for-review was set"
has "build pull request title" "$calls" "[--title] [Ticket 7: $title]"

# Review sent the ticket back: candidate/7 is on origin and its pull request is open.
# The runner fetches the branch for the agent, pushes the new commit and opens no
# second pull request.
cat > "$work/agents/implementation.sh" <<EOF
source "$work/lanes-agent.sh"
git -C "\$REVIEW_REPO" show-ref --verify --quiet refs/heads/candidate/7 || exit 1
commit_candidate "\$REVIEW_REPO" tests/Catalog.FunctionalTests/CatalogApiTests.cs
EOF
git -C "$REVIEW_REPO" branch -q -D candidate/7
echo '[{"number": 12}]' > "$work/pr-list.json"
export FAKE_PR_LIST="$work/pr-list.json"
issue_json "$demo/issue/body.md" ready-for-build type:feature size:medium
run build-round-two implementation 7
unset FAKE_PR_LIST
[ "$code" = 0 ] || fail "build round two: a step exited $code: $output"
lacks "build round two" "$calls" "[pr] [create]"
has "build round two" "$calls" "[--add-label] [ready-for-review]"
[ "$(git -C "$work/build-handoff/origin.git" rev-list --count main..candidate/7)" = 2 ] ||
  fail "build round two: origin's candidate/7 does not have the second commit"

# The agent stops and writes the three-part record: escalate to human, no push, no
# pull request.
cat > "$work/agents/implementation.sh" <<EOF
mkdir -p "\$DEMO_RUNS_DIR"
cp "$PWD/workshop/build/implementation/tests/recorded/retries-used-up.md" "\$DEMO_RUNS_DIR/7-implementation-escalation.md"
EOF
fresh_repo build-escalates
issue_json "$demo/issue/body.md" ready-for-build type:feature size:medium
run build-escalates implementation 7
[ "$code" = 0 ] || fail "build escalates: a step exited $code: $output"
has "build escalates" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-build]"
has "build escalates" "$calls" "Decision needed:"
lacks "build escalates" "$calls" "[pr] [create]"
lacks "build escalates" "$calls" "[ready-for-review]"

# The agent ends without a candidate and without a record: the runner escalates with
# the handoff command's refusal as its record.
printf 'exit 0\n' > "$work/agents/implementation.sh"
fresh_repo build-nothing
issue_json "$demo/issue/body.md" ready-for-build type:feature size:medium
run build-nothing implementation 7
has "build nothing" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-build]"
has "build nothing" "$calls" "there is no candidate"
has "build nothing" "$calls" "What was tried:"
lacks "build nothing" "$calls" "[pr] [create]"

# A candidate without tests: the handoff command refuses it, and the runner escalates.
cat > "$work/agents/implementation.sh" <<EOF
source "$work/lanes-agent.sh"
commit_candidate "\$REVIEW_REPO" src/Catalog.API/CatalogApi.cs
EOF
fresh_repo build-no-tests
issue_json "$demo/issue/body.md" ready-for-build type:feature size:medium
run build-no-tests implementation 7
has "build no tests" "$calls" "[--add-label] [escalate to human]"
has "build no tests" "$calls" "changes no file under tests/"
lacks "build no tests" "$calls" "[pr] [create]"

# A category the demonstration does not trigger automatically is left for a developer.
fresh_repo build-other-category
issue_json "$demo/issue/body.md" ready-for-build type:bug size:small
run build-other-category implementation 7
[ -z "$agent_calls" ] || fail "build other category: the agent ran: $agent_calls"
lacks "build other category" "$calls" "[edit]"
has "build other category" "$output" "feature/medium"

# ---------------------------------------------------------------------------
# Review: a pull request event runs the checks, the review agent, the risk assessment
# and the merge check under the auto-merge policy.

cat > "$work/agents/candidate-review.sh" <<EOF
mkdir -p "\$DEMO_RUNS_DIR"
cp "\${FAKE_FINDINGS:-$PWD/$recorded/review.json}" "\$DEMO_RUNS_DIR/7-review.json"
EOF

# The policy the tests use: the demo policy with only the tests as a required check,
# because the checks runner here has only checks/required/tests.sh.
sed -E 's/^required-checks: .*/required-checks: tests/' "$demo/policy/merge-policy.yml" > "$work/merge-policy.yml"
export DEMO_MERGE_POLICY="$work/merge-policy.yml"

# Puts a pull request of candidate/7 on origin, as Build left it.
# Usage: review_case <name> <file>... ; REVIEWS, a JSON list, sets the pull request's reviews.
review_case() {
  local name=$1
  shift
  fresh_repo "$name"
  commit_candidate "$REVIEW_REPO" "$@"
  git -C "$REVIEW_REPO" push -q origin candidate/7
  revision=$(git -C "$REVIEW_REPO" rev-parse candidate/7)
  git -C "$REVIEW_REPO" branch -q -D candidate/7
  jq -n --arg oid "$revision" --argjson reviews "${REVIEWS:-[]}" \
    '{number: 12, headRefName: "candidate/7", baseRefName: "main", state: "OPEN", headRefOid: $oid, reviews: $reviews}' > "$FAKE_PR"
  issue_json "$demo/issue/body.md" ready-for-review type:feature size:medium
}

# Green checks, no blocking finding, risk within policy: the pull request merges with no
# approval and the issue gets ready-for-deploy. The issue shows the accepted revision
# and each check's result.
review_case review-merges src/Catalog.API/CatalogApi.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs
run review-merges review 12
[ "$code" = 0 ] || fail "review: a step exited $code: $output"
has "review agent" "$agent_calls" "[--agent] [candidate-review]"
has "review agent" "$agent_calls" "[Review the candidate of ticket 7.]"
lacks "review agent" "$agent_calls" "--allow-all"
has "review" "$calls" "gh [pr] [merge] [12] [--merge] [--match-head-commit] [$revision]"
has "review" "$calls" "gh [issue] [edit] [7] [--add-label] [ready-for-deploy] [--remove-label] [ready-for-review]"
has "review" "$calls" "check tests: passed"
has "review" "$calls" "decision: ready-for-deploy"
has "review" "$calls" "revision: $revision"
has "review" "$calls" "Accepted revision \`$revision\` of \`candidate/7\`"
has "review" "$calls" "pull request #12"
has "review" "$calls" "risk: low"
has "review" "$calls" "auto-merge: feature/medium"
has "review" "$calls" "\`\`\`findings"
has "review" "$calls" "gh [pr] [comment] [12] [--body-file]"
has "review statuses" "$calls" "[repos/{owner}/{repo}/statuses/$revision]"
has "review statuses" "$calls" "[context=factory/tests]"
has "review statuses" "$calls" "[state=success]"
[ "$(line_of '[pr] [merge]')" -lt "$(line_of '[--add-label] [ready-for-deploy]')" ] ||
  fail "review: ready-for-deploy was set before the pull request merged"
[ "$(line_of '[issue] [comment]')" -lt "$(line_of '[--add-label] [ready-for-deploy]')" ] ||
  fail "review: the label moved before the comment was posted"

# GitHub refuses the merge: no label moves.
review_case review-merge-refused src/Catalog.API/CatalogApi.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs
export FAKE_MERGE_STATUS=1
run review-merge-refused review 12
unset FAKE_MERGE_STATUS
[ "$code" = 1 ] || fail "merge refused: expected the apply step to exit 1, got $code"
lacks "merge refused" "$calls" "[ready-for-deploy]"

# A failed required check: no merge, whatever the policy says. The ticket goes back to
# Build with the findings, and the check's status on the pull request is failure.
review_case review-failed-check status tests/Catalog.FunctionalTests/CatalogApiTests.cs
run review-failed-check review 12
[ "$code" = 0 ] || fail "failed check: a step exited $code: $output"
lacks "failed check" "$calls" "[pr] [merge]"
has "failed check" "$calls" "gh [issue] [edit] [7] [--add-label] [ready-for-build] [--remove-label] [ready-for-review]"
has "failed check" "$calls" "check tests: failed"
has "failed check" "$calls" "[state=failure]"
lacks "failed check" "$calls" "[ready-for-deploy]"

# A candidate on a risk path is high risk: it waits for a person's approval, and no
# label moves.
review_case review-risk-path src/Identity.API/Program.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs
run review-risk-path review 12
[ "$code" = 0 ] || fail "risk path: a step exited $code: $output"
lacks "risk path" "$calls" "[pr] [merge]"
lacks "risk path" "$calls" "[--add-label]"
has "risk path" "$calls" "risk: high"
has "risk path" "$output" "waiting for 1 approval"

# A person approves the pull request's head commit on GitHub: the approval counts, and
# the change merges.
review_case review-approved src/Identity.API/Program.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs
REVIEWS=$(jq -n --arg oid "$revision" '[{author: {login: "instructor"}, state: "APPROVED", submittedAt: "2026-12-11T09:30:00Z", commit: {oid: $oid}}]')
jq --argjson reviews "$REVIEWS" '.reviews = $reviews' "$FAKE_PR" > "$FAKE_PR.new" && mv "$FAKE_PR.new" "$FAKE_PR"
run review-approved review 12
[ "$code" = 0 ] || fail "approved: a step exited $code: $output"
has "approved" "$calls" "[pr] [merge] [12]"
has "approved" "$calls" "approvals: instructor"
has "approved" "$calls" "[--add-label] [ready-for-deploy]"

# An approval of an older commit does not count.
review_case review-stale-approval src/Identity.API/Program.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs
jq '.reviews = [{author: {login: "instructor"}, state: "APPROVED", submittedAt: "2026-12-11T09:30:00Z", commit: {oid: "0000000000000000000000000000000000000000"}}]' "$FAKE_PR" > "$FAKE_PR.new" && mv "$FAKE_PR.new" "$FAKE_PR"
run review-stale-approval review 12
lacks "stale approval" "$calls" "[pr] [merge]"

# Malformed findings: escalate to human, no merge.
review_case review-malformed src/Catalog.API/CatalogApi.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs
export FAKE_FINDINGS="$PWD/workshop/review/review/tests/recorded/malformed-prose.txt"
run review-malformed review 12
unset FAKE_FINDINGS
lacks "malformed findings" "$calls" "[pr] [merge]"
has "malformed findings" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-review]"

# A blocking finding: back to Build, no merge.
review_case review-blocking src/Catalog.API/CatalogApi.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs
export FAKE_FINDINGS="$PWD/workshop/review/review/tests/recorded/vulnerable-change.json"
run review-blocking review 12
unset FAKE_FINDINGS
lacks "blocking finding" "$calls" "[pr] [merge]"
has "blocking finding" "$calls" "[--add-label] [ready-for-build] [--remove-label] [ready-for-review]"

# Review's rounds count across runs: the merge check's provenance comments come back
# from the issue. After three rounds back to Build, the fourth escalates.
review_case review-round-limit status tests/Catalog.FunctionalTests/CatalogApiTests.cs
round='### merge-gate, 2026-12-10T09:00:00Z\n\nReview provenance.\n\n```provenance\nactivity: review\ndecision: ready-for-build\n```'
COMMENTS=$(jq -n --arg round "$(printf "$round")" '[range(3) | {author: {login: "factory-bot"}, createdAt: "2026-12-10T09:00:00Z", body: $round}]')
export COMMENTS
issue_json "$demo/issue/body.md" ready-for-review type:feature size:medium
unset COMMENTS
run review-round-limit review 12
has "round limit" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-review]"
lacks "round limit" "$calls" "[pr] [merge]"

# A pull request that is not a candidate's is left alone.
fresh_repo review-other-pr
jq -n '{number: 13, headRefName: "feature/other", baseRefName: "main", state: "OPEN", headRefOid: "abc", reviews: []}' > "$FAKE_PR"
run review-other-pr review 13
[ "$code" = 0 ] || fail "other pull request: a step exited $code: $output"
[ -z "$calls" ] || fail "other pull request: GitHub was called: $calls"
[ -z "$agent_calls" ] || fail "other pull request: an agent ran: $agent_calls"

# The issue is escalated: the pull request event runs nothing.
review_case review-escalated src/Catalog.API/CatalogApi.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs
issue_json "$demo/issue/body.md" ready-for-review "escalate to human" type:feature size:medium
run review-escalated review 12
[ -z "$calls" ] || fail "escalated review: GitHub was called: $calls"
[ -z "$agent_calls" ] || fail "escalated review: an agent ran: $agent_calls"

# ---------------------------------------------------------------------------
# The policies and the workflows.

policy=$(tr -d '\r' < "$demo/policy/merge-policy.yml")
printf '%s\n' "$policy" | grep -q -x 'required-checks: tests, coverage, security' || fail "merge policy: the required checks are not tests, coverage and security"
printf '%s\n' "$policy" | grep -q -x 'review-findings: required' || fail "merge policy: review findings are not required"
printf '%s\n' "$policy" | grep -q -x 'auto-merge: feature/medium' || fail "merge policy: feature/medium does not merge without approval"
printf '%s\n' "$policy" | grep -q -E '^auto-merge-risk: (low|medium)$' || fail "merge policy: no auto-merge risk of low or medium"
tr -d '\r' < "$demo/policy/build-policy.yml" | grep -q -x 'auto-trigger: feature/medium' || fail "build policy: feature/medium is not triggered automatically"

for workflow in specification-spec-writing build-implementation review; do
  [ -f "$demo/workflows/$workflow.yml" ] || fail "workflows: there is no $workflow.yml"
done
lint=$(ws_run "$demo/workflow-lint.sh" "$demo"/workflows/*.yml 2>&1) || fail "lint: the demo workflows fail the lint: $lint"
review_workflow=$(tr -d '\r' < "$demo/workflows/review.yml" 2> /dev/null)
has "review workflow" "$review_workflow" "pull_request:"
has "review workflow" "$review_workflow" "pull_request_review:"
lacks "review workflow" "$review_workflow" "pull_request_target"
# The checks run the candidate's code. No secret is in their environment.
checks_step=$(printf '%s\n' "$review_workflow" | awk '/run-activity.sh checks/ { found = 1 } { lines[NR] = $0 } /^      - name:/ { if (found) exit; start = NR } END { for (i = start; i <= NR; i++) print lines[i] }')
has "review workflow checks step" "$checks_step" "run-activity.sh checks"
lacks "review workflow checks step" "$checks_step" "secrets."
for workflow in "$demo"/workflows/specification-spec-writing.yml "$demo"/workflows/build-implementation.yml "$demo"/workflows/review.yml; do
  [ -f "$workflow" ] || continue
  grep -q 'persist-credentials: false' "$workflow" || fail "$workflow: the checkout keeps its credentials on disk"
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "demo lanes tests passed"
