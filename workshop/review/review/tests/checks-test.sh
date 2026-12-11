#!/usr/bin/env bash
# Tests the sample checks: diff coverage and the security scan, in samples/required/.
# Run from anywhere: bash workshop/review/review/tests/checks-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model or runs dotnet or CodeQL. diff-cover, the diff-coverage tool,
# runs for real and has to be installed. The tests work on a copy of the Review
# checkpoint with the sample checks copied into checks/required/, as a participant
# does in the lab, and on throwaway git repositories that have no remote.
#
# Two kinds of throwaway repository stand in for eShop:
#   - a small one whose "tests" are scripts: coverage.sh writes Cobertura that marks
#     every line holding the word UNTESTED as not covered, and scan.sh writes SARIF
#     with one sql-injection result for every line holding the word INJECT.
#   - one that holds the eShop snapshot's Catalog API file, to which the seeded
#     changes apply. The scanner's output there is CodeQL's real SARIF for each seeded
#     change, recorded in tests/recorded/.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
root=$(pwd)
. workshop/test-helpers.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

if ! command -v diff-cover > /dev/null 2>&1; then
  echo "FAIL: diff-cover is not installed. Install it with: pipx install diff-cover==12.0.0"
  exit 1
fi

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export TRACKER_NOW=2026-12-11T09:00:00Z
review=workshop/review/review
recorded=$root/$review/tests/recorded
tracker() { bash workshop/tracker/tracker.sh "$@"; }

# The skeleton in checks/ stays as the Review tracer left it: the participant adds
# the sample checks during the lab.
[ "$(ls "$review/checks/required" | paste -s -d ' ' -)" = "tests.ps1 tests.sh" ] || fail "checks/required/ holds more than tests.sh and tests.ps1: $(ls "$review/checks/required" | paste -s -d ' ' -)"
for name in coverage security; do
  for ext in sh ps1; do
    [ -f "$review/samples/required/$name.$ext" ] || fail "there is no sample check samples/required/$name.$ext"
  done
done

# A copy of the checkpoint with the sample checks active.
active=$work/active
mkdir -p "$active/workshop"
cp -R workshop/tracker workshop/escalation workshop/review workshop/setup "$active/workshop/"
cp "$review"/samples/required/*.sh "$review"/samples/required/*.ps1 "$active/$review/checks/required/"
run_checks() {
  output=$(ws_run "$active/$review/checks/run-checks.sh" "${1:-1}" 2>&1)
  code=$?
}
run_gate() {
  output=$(ws_run "$active/$review/checks/merge-gate.sh" 1 --policy "$work/policy.yml" 2>&1)
  code=$?
  ticket=$(tracker show 1)
  labels=$(tracker labels 1 | paste -s -d '|' -)
}
printf 'required-checks: tests, coverage, security\napprovals: 1\n' > "$work/policy.yml"
# The last checks block on the ticket.
last_checks() {
  tracker show 1 | awk '/^```checks$/ { block = ""; inside = 1; next } inside && /^```$/ { inside = 0; last = block; next } inside { block = block $0 "\n" } END { printf "%s", last }'
}
approve() {
  ws_run "$active/$review/checks/approve.sh" 1 reviewer > /dev/null || fail "approve.sh failed"
}

# A fresh small repository with no remote, and the clean change's ticket on
# ready-for-review. main holds the threshold file that a person owns.
fresh() {
  local name=$1 threshold=${2:-100}
  export REVIEW_REPO="$work/$name/repo" TRACKER_DIR="$work/$name/tickets"
  mkdir -p "$REVIEW_REPO/src" "$REVIEW_REPO/workshop/review"
  git -C "$REVIEW_REPO" init -q -b main
  git -C "$REVIEW_REPO" config core.autocrlf false
  git -C "$REVIEW_REPO" config user.email checks-test@example.com
  git -C "$REVIEW_REPO" config user.name checks-test
  printf 'class App\n{\n}\n' > "$REVIEW_REPO/src/app.cs"
  echo true > "$REVIEW_REPO/run-tests.sh"
  sed -E "s/^diff-coverage: .*/diff-coverage: $threshold/" workshop/review/coverage.yml > "$REVIEW_REPO/workshop/review/coverage.yml"
  cat > "$REVIEW_REPO/coverage.sh" << 'EOF'
mkdir -p "$COVERAGE_DIR"
{
  echo '<?xml version="1.0"?>'
  echo '<coverage version="1"><sources><source>.</source></sources><packages><package name="app"><classes>'
  echo '<class name="App" filename="src/app.cs"><lines>'
  awk '{ printf "<line number=\"%d\" hits=\"%d\"/>\n", NR, ($0 ~ /UNTESTED/ ? 0 : 1) }' src/app.cs
  echo '</lines></class></classes></package></packages></coverage>'
} > "$COVERAGE_DIR/app.cobertura.xml"
EOF
  cat > "$REVIEW_REPO/scan.sh" << 'EOF'
awk 'BEGIN { printf "{\"version\":\"2.1.0\",\"runs\":[{\"tool\":{\"driver\":{\"name\":\"scan.sh\"}},\"results\":[" }
  /INJECT/ { printf "%s{\"ruleId\":\"cs/sql-injection\",\"level\":\"error\",\"message\":{\"text\":\"This query depends on a user-provided value.\"},\"locations\":[{\"physicalLocation\":{\"artifactLocation\":{\"uri\":\"src/app.cs\"},\"region\":{\"startLine\":%d}}}]}", (n++ ? "," : ""), NR }
  END { print "]}]}" }' src/app.cs > "$SCAN_OUTPUT"
EOF
  git -C "$REVIEW_REPO" add -A
  git -C "$REVIEW_REPO" commit -q -m "main"
  tracker import "$review/seed/clean-change.md" > /dev/null
  tracker set-labels 1 ready-for-review
}
export REVIEW_TESTS_COMMAND="bash run-tests.sh"
export REVIEW_COVERAGE_COMMAND="bash coverage.sh"
export REVIEW_SCAN_COMMAND="bash scan.sh"

# Creates candidate/1 with the given content of src/app.cs.
candidate_with() {
  local tree="$work/tree-$RANDOM"
  git -C "$REVIEW_REPO" worktree add -q -b candidate/1 "$tree" main
  printf '%b' "$1" > "$tree/src/app.cs"
  git -C "$tree" commit -q -a -m "Ticket 1"
  git -C "$REVIEW_REPO" worktree remove "$tree"
}

# The clean change: every added line is covered and nothing is found. It merges.
fresh clean
[ -z "$(git -C "$REVIEW_REPO" remote)" ] || fail "the test repository has a remote"
candidate_with 'class App\n{\n    int Page(int index) => index;\n}\n'
run_checks
[ "$code" = 0 ] || fail "clean change: the runner exited $code: $output"
for line in "check coverage: passed" "check security: passed" "check tests: passed"; do
  last_checks | grep -q -x -F "$line" || fail "clean change: no line '$line' in the checks block"
done
approve
run_gate
[ "$labels" = ready-for-deploy ] || fail "clean change: labels are '$labels', expected ready-for-deploy: $output"

# The change with uncovered lines fails diff coverage, with the lines diff-cover
# names, and returns to ready-for-build even when approved.
fresh uncovered
candidate_with 'class App\n{\n    int Page(int index) => index;\n    int Size(int size) => size; // UNTESTED\n}\n'
run_checks
[ "$code" = 1 ] || fail "uncovered change: the runner exited $code, expected 1: $output"
last_checks | grep -q -x -F "check coverage: failed" || fail "uncovered change: coverage did not fail"
last_checks | grep -q -x -F "check security: passed" || fail "uncovered change: security did not pass"
case "$(tracker show 1)" in
  *'Output of `coverage`'*"src/app.cs (50.0%): Missing lines 4"*) ;;
  *) fail "uncovered change: the ticket does not name the uncovered line" ;;
esac
approve
run_gate
[ "$code" = 1 ] && [ "$labels" = ready-for-build ] || fail "uncovered change: the gate exited $code with labels '$labels', expected 1 and ready-for-build"
case "$ticket" in *"Returned to Build by the merge check"*'The check `coverage` failed'*"Missing lines 4"*) ;; *) fail "uncovered change: the gate's findings do not name the coverage failure" ;; esac

# The vulnerable change fails the scan, which names the rule and the line.
fresh vulnerable
candidate_with 'class App\n{\n    string Find(string name) => $"SELECT * WHERE Name = {name}"; // INJECT\n}\n'
run_checks
[ "$code" = 1 ] || fail "vulnerable change: the runner exited $code, expected 1: $output"
last_checks | grep -q -x -F "check security: failed" || fail "vulnerable change: security did not fail"
last_checks | grep -q -x -F "check coverage: passed" || fail "vulnerable change: coverage did not pass"
case "$(tracker show 1)" in
  *'Output of `security`'*"src/app.cs:3"*"cs/sql-injection"*) ;;
  *) fail "vulnerable change: the ticket does not name the finding" ;;
esac
approve
run_gate
[ "$labels" = ready-for-build ] || fail "vulnerable change: labels are '$labels', expected ready-for-build"

# A finding on a line the candidate did not change is not the candidate's: the scan
# passes. The vulnerability on main is reported, and does not hold this change.
fresh old-finding
printf 'class App\n{\n    string Find(string name) => name; // INJECT\n}\n' > "$REVIEW_REPO/src/app.cs"
git -C "$REVIEW_REPO" commit -q -a -m "a finding already on main"
candidate_with 'class App\n{\n    string Find(string name) => name; // INJECT\n    int Page(int index) => index;\n}\n'
run_checks
last_checks | grep -q -x -F "check security: passed" || fail "finding on main: the scan failed the candidate for a line it did not change: $output"

# The threshold comes from the target branch. A candidate that edits the threshold
# file fails coverage, whatever it sets the threshold to.
fresh edits-threshold
tree="$work/edits-threshold/tree"
git -C "$REVIEW_REPO" worktree add -q -b candidate/1 "$tree" main
printf 'class App\n{\n    int Size(int size) => size; // UNTESTED\n}\n' > "$tree/src/app.cs"
sed -i -E 's/^diff-coverage: .*/diff-coverage: 0/' "$tree/workshop/review/coverage.yml"
git -C "$tree" commit -q -a -m "Ticket 1"
git -C "$REVIEW_REPO" worktree remove "$tree"
run_checks
last_checks | grep -q -x -F "check coverage: failed" || fail "edited threshold: coverage passed on a candidate that lowered the threshold"
case "$(tracker show 1)" in *"workshop/review/coverage.yml"*"a person"*) ;; *) fail "edited threshold: the output does not say that a person owns the threshold file" ;; esac

# The threshold is read from the file: at 50, half the changed lines may go uncovered.
fresh threshold-50 50
candidate_with 'class App\n{\n    int Page(int index) => index;\n    int Size(int size) => size; // UNTESTED\n}\n'
run_checks
last_checks | grep -q -x -F "check coverage: passed" || fail "threshold 50: coverage failed at 50%: $output"

# A coverage run that writes no Cobertura file fails the check and says so.
fresh no-report
candidate_with 'class App\n{\n    int Page(int index) => index;\n}\n'
REVIEW_COVERAGE_COMMAND=true run_checks
last_checks | grep -q -x -F "check coverage: failed" || fail "no report: coverage passed with no Cobertura file"
case "$(tracker show 1)" in *"no Cobertura"*) ;; *) fail "no report: the output does not say the Cobertura file is missing" ;; esac

# A scan that writes no SARIF file fails the check and says so.
REVIEW_SCAN_COMMAND=true run_checks
last_checks | grep -q -x -F "check security: failed" || fail "no SARIF: security passed with no SARIF file"
case "$(tracker show 1)" in *"no SARIF"*) ;; *) fail "no SARIF: the output does not say the SARIF file is missing" ;; esac


# The seeded changes on the eShop Catalog API, with CodeQL's recorded SARIF. The
# security check reads the real scanner output and the real changed lines.
eshop() {
  local name=$1
  export REVIEW_REPO="$work/eshop-$name/repo" TRACKER_DIR="$work/eshop-$name/tickets"
  mkdir -p "$REVIEW_REPO"
  git -C "$REVIEW_REPO" init -q -b main
  git -C "$REVIEW_REPO" config core.autocrlf false
  git -C "$REVIEW_REPO" config user.email checks-test@example.com
  git -C "$REVIEW_REPO" config user.name checks-test
  local path
  for path in src/Catalog.API/Apis/CatalogApi.cs tests/Catalog.FunctionalTests/CatalogApiTests.cs workshop/review/coverage.yml; do
    mkdir -p "$REVIEW_REPO/$(dirname "$path")"
    git -C "$root" cat-file -p "HEAD:$path" > "$REVIEW_REPO/$path"
  done
  git -C "$REVIEW_REPO" add -A
  git -C "$REVIEW_REPO" commit -q -m "main"
  tracker import "$review/seed/$name.md" > /dev/null
  tracker set-labels 1 ready-for-review
  ws_run workshop/review/candidate.sh create 1 "$review/seed/$name.patch" > /dev/null ||
    fail "seed/$name.patch does not apply to the Catalog API"
}
for name in clean-change uncovered-change vulnerable-change; do
  [ -f "$recorded/$name.sarif" ] || fail "there is no recorded SARIF for $name"
done
# The scan stands in for CodeQL by copying the recorded SARIF. It is a bash script, so
# the same command runs from the bash checks and from the PowerShell checks.
printf '%s\n' 'cp "$1" "$SCAN_OUTPUT"' > "$work/recorded-scan.sh"
eshop vulnerable-change
REVIEW_SCAN_COMMAND="bash $work/recorded-scan.sh $recorded/vulnerable-change.sarif" REVIEW_COVERAGE_COMMAND=true run_checks
last_checks | grep -q -x -F "check security: failed" || fail "seeded vulnerable change: the scan passed on CodeQL's recorded output"
case "$(tracker show 1)" in
  *"src/Catalog.API/Apis/CatalogApi.cs:103 cs/sql-injection (error)"*) ;;
  *) fail "seeded vulnerable change: the ticket does not name the SQL injection on line 103" ;;
esac
for name in clean-change uncovered-change; do
  eshop "$name"
  REVIEW_SCAN_COMMAND="bash $work/recorded-scan.sh $recorded/$name.sarif" REVIEW_COVERAGE_COMMAND=true run_checks
  last_checks | grep -q -x -F "check security: passed" || fail "seeded $name: the scan failed on CodeQL's recorded output: $output"
done

# The seeded tickets import, and the seeded changes apply to the eShop snapshot.
export TRACKER_DIR="$work/seed-tickets"
for name in uncovered-change vulnerable-change; do
  tracker import "$review/seed/$name.md" > /dev/null || fail "seed/$name.md does not import"
  git -C "$root" apply --check "$root/$review/seed/$name.patch" 2> /dev/null ||
    fail "seed/$name.patch does not apply to the eShop snapshot"
done

# The guide says who may change the threshold, and the lane README records the
# scanner decision, its reason and the measured scan time.
grep -q -F 'workshop/review/coverage.yml' "$review/README.md" || fail "the lab guide does not name the threshold file"
grep -q -E '^diff-coverage: 100$' workshop/review/coverage.yml || fail "workshop/review/coverage.yml does not set diff-coverage: 100"
grep -q -i -F 'scan time' workshop/review/README.md || fail "the lane README does not record the scan time"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "checks tests passed"
