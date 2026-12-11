#!/usr/bin/env bash
# The security scan. Copy it to checks/required/ to make it a required check.
# The checks runner runs it in a checkout of the candidate's revision, with
# CANDIDATE_BASE set. See workshop/review/review/README.md.
#
# It runs the CodeQL CLI on the checkout while dotnet builds the Catalog API, runs the
# default C# queries and reads the results, written as SARIF. The check fails when a
# result is on a line the candidate added or changed since its base. A result on a line
# the candidate did not touch was already on the target branch: the check counts it and
# does not fail for it.
#
# REVIEW_SCAN_COMMAND replaces the scan. Here it is a bash command. It runs with
# SCAN_OUTPUT set and must write one SARIF file there. security.ps1 is the PowerShell
# version. Another scanner that writes SARIF, such as Semgrep, fits here.
# CODEQL names the CodeQL CLI (the default is codeql on the PATH).

set -u
: "${CANDIDATE_BASE:?security.sh runs from the checks runner, which sets CANDIDATE_BASE}"

scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
SCAN_OUTPUT=$scratch/scan.sarif
export SCAN_OUTPUT SCAN_DATABASE="$scratch/database"
if [ -z "${REVIEW_SCAN_COMMAND:-}" ] && ! command -v "${CODEQL:-codeql}" > /dev/null; then
  echo "The security scan needs the CodeQL CLI, and ${CODEQL:-codeql} is not installed. Install it, or set CODEQL to its path."
  exit 1
fi
command=${REVIEW_SCAN_COMMAND:-'"${CODEQL:-codeql}" database create "$SCAN_DATABASE" --language=csharp --build-mode=manual --source-root . --command "dotnet build src/Catalog.API/Catalog.API.csproj" > /dev/null &&
  "${CODEQL:-codeql}" database analyze "$SCAN_DATABASE" codeql/csharp-queries --format=sarif-latest --output="$SCAN_OUTPUT"'}
echo "running: $command"
started=$(date +%s)
bash -c "$command" || { echo "The scan failed."; exit 1; }
echo "the scan took $(($(date +%s) - started)) seconds"
[ -s "$SCAN_OUTPUT" ] || { echo "The scan wrote no SARIF file."; exit 1; }

# Every result as "<file>:<line><TAB><rule><TAB><level><TAB><message>".
# A result without a level has its rule's default level, which CodeQL leaves on the rule.
results=$(jq -r '.runs[]? |
  ([.tool.driver.rules[]? | {key: .id, value: (.defaultConfiguration.level // "warning")}] | from_entries) as $levels |
  .results[]? |
  (.locations[0].physicalLocation // {}) as $where |
  (.ruleId // .rule.id // "unknown") as $rule |
  [ "\($where.artifactLocation.uri // "unknown"):\($where.region.startLine // 0)",
    $rule, (.level // $levels[$rule] // "warning"),
    (.message.text // "" | split("\n")[0]) ] | @tsv' "$SCAN_OUTPUT" | tr -d '\r') ||
  { echo "The scan's output is not SARIF that the check can read."; exit 1; }

# Every line the candidate added or changed, as "<file>:<line>".
changed=$(git diff -U0 --no-color --no-renames "$CANDIDATE_BASE" HEAD | tr -d '\r' | awk '
  /^\+\+\+ / { file = substr($0, 5); sub(/^b\//, "", file); next }
  /^@@ / {
    split($3, added, ",")
    start = substr(added[1], 2) + 0
    count = (2 in added) ? added[2] + 0 : 1
    for (line = start; line < start + count; line++) print file ":" line
  }')

new=$(printf '%s\n' "$results" | awk -F '\t' 'NR == FNR { changed[$0] = 1; next } NF && ($1 in changed)' <(printf '%s\n' "$changed") -)
old=$(printf '%s\n' "$results" | awk -F '\t' 'NR == FNR { changed[$0] = 1; next } NF && !($1 in changed)' <(printf '%s\n' "$changed") -)

if [ -n "$old" ]; then
  echo "Results on lines this candidate did not change, already on the target branch: $(printf '%s\n' "$old" | grep -c .)"
fi
if [ -n "$new" ]; then
  echo "Results on lines this candidate added or changed:"
  printf '%s\n' "$new" | awk -F '\t' '{ print "  " $1 " " $2 " (" $3 "): " $4 }'
  exit 1
fi
echo "No result on a line this candidate added or changed."
