#!/usr/bin/env bash
# The diff-coverage check. Copy it to checks/required/ to make it a required check.
# The checks runner runs it in a checkout of the candidate's revision, with
# CANDIDATE_BASE set. See workshop/review/review/README.md.
#
# It runs the tests with the test platform's built-in coverage, written as Cobertura,
# and gives the Cobertura files to diff-cover. diff-cover compares the candidate's
# revision with its base, a commit in the local repository, so no git remote is needed.
# The check passes when the share of changed and added lines that a test exercises
# reaches the threshold in workshop/review/coverage.yml.
#
# The threshold is read from the base, the target branch's side, and never from the
# candidate. A candidate that changes the threshold file fails: a person owns it.
#
# REVIEW_COVERAGE_COMMAND replaces the coverage run. Here it is a bash command. It runs
# with COVERAGE_DIR set and must write one or more *.cobertura.xml files under that
# folder. coverage.ps1 is the PowerShell version.

set -u
config=workshop/review/coverage.yml
: "${CANDIDATE_BASE:?coverage.sh runs from the checks runner, which sets CANDIDATE_BASE}"

if ! git diff --quiet "$CANDIDATE_BASE" HEAD -- "$config"; then
  echo "The candidate changes $config. Only a person changes the coverage threshold, with a commit to main."
  exit 1
fi
threshold=$(git show "$CANDIDATE_BASE:$config" 2> /dev/null | tr -d '\r' | sed -n -E 's/^diff-coverage:[[:space:]]*([0-9]+)[[:space:]]*(#.*)?$/\1/p')
if [ -z "$threshold" ] || [ "$threshold" -gt 100 ]; then
  echo "There is no diff-coverage threshold from 0 to 100 in $config on the base $CANDIDATE_BASE."
  exit 1
fi

command -v diff-cover > /dev/null || {
  echo "The coverage check needs diff-cover, and diff-cover is not installed. Install it with: pipx install diff-cover==12.0.0"
  exit 1
}

COVERAGE_DIR=$(mktemp -d)
export COVERAGE_DIR
trap 'rm -rf "$COVERAGE_DIR"' EXIT
command=${REVIEW_COVERAGE_COMMAND:-'node --test --experimental-test-coverage --test-reporter=spec --test-reporter=lcov --test-reporter-destination=/dev/stdout --test-reporter-destination="$COVERAGE_DIR/lcov.info" app/js/catalog.test.js app/js/basket.test.js app/js/checkout.test.js app/js/orders.test.js'}
if [ -z "${REVIEW_COVERAGE_COMMAND:-}" ] && ! command -v node > /dev/null; then
  echo "The coverage check needs node, and node is not installed."
  exit 1
fi
echo "running: $command"
bash -c "$command" || { echo "The coverage run failed."; exit 1; }

reports=()
while IFS= read -r report; do reports+=("$report"); done < <(find "$COVERAGE_DIR" \( -name '*.cobertura.xml' -o -name 'lcov.info' \) -type f | sort)
if [ "${#reports[@]}" -eq 0 ]; then
  echo "The coverage run wrote no Cobertura file under its results folder."
  exit 1
fi

echo "running: diff-cover --compare-branch=$CANDIDATE_BASE --fail-under=$threshold"
diff-cover "${reports[@]}" --compare-branch="$CANDIDATE_BASE" --ignore-staged --ignore-unstaged --fail-under="$threshold"
