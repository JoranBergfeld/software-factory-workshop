#!/usr/bin/env bash
# The lint on the demonstration's workflows. See workshop/demo/README.md.
#
#   bash workshop/demo/workflow-lint.sh <workflow file>...
#
# Fails a workflow that
# - names issue, comment or pull request text (github.event.issue.title and the like)
#   anywhere: the runner reads that text with gh and gives it to the agent as a file,
# - has a ${{ }} expression inside a run block: a value reaches a step through env
#   and is read as "$NAME", so it is never pasted into the script,
# - does not declare permissions at its top level.
#
# Prints one line per problem. Exit 0 when every file passes, 1 when any fails, 2 for
# a usage error.

set -u
[ $# -gt 0 ] || { echo "usage: workflow-lint.sh <workflow file>..." >&2; exit 2; }

problems=0
problem() {
  echo "$1"
  problems=$((problems + 1))
}

# The event fields that carry text someone outside the factory wrote.
untrusted='github\.event\.(issue\.(title|body)|comment\.body|pull_request\.(title|body)|review\.body|review_comment\.body|discussion\.(title|body)|head_commit\.message|commits)|github\.head_ref'

for file in "$@"; do
  [ -f "$file" ] || { problem "$file: no such file"; continue; }
  content=$(tr -d '\r' < "$file")

  while IFS= read -r line; do
    [ -n "$line" ] && problem "$file:${line%%:*}: names untrusted text: $(printf '%s' "${line#*:}" | grep -o -E "$untrusted" | head -1)"
  done < <(printf '%s\n' "$content" | grep -n -E "$untrusted")

  while IFS= read -r line; do
    [ -n "$line" ] && problem "$file:$line: has a \${{ }} expression in a run block; pass it through env"
  done < <(printf '%s\n' "$content" | awk '
    function indent(s) { match(s, /^ */); return RLENGTH }
    {
      if (inside) {
        if ($0 ~ /^ *$/ || indent($0) > key) { if (index($0, "${{")) print NR; next }
        inside = 0
      }
      if (match($0, /^ *(- )?run:/)) {
        key = indent($0)
        if ($0 ~ /^ *- /) key += 2
        rest = $0; sub(/^ *(- )?run:[ ]*/, "", rest)
        if (index(rest, "${{")) print NR
        if (rest ~ /^[|>][-+0-9]*[ ]*$/ || rest == "") inside = 1
      }
    }')

  printf '%s\n' "$content" | grep -q -E '^permissions:' ||
    problem "$file: declares no permissions at its top level"
done

[ "$problems" -eq 0 ] || exit 1
exit 0
