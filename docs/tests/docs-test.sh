#!/usr/bin/env bash
# Tests the workshop's documents: those at the repository root, under docs/ and under workshop/.
# Run from anywhere: bash docs/tests/docs-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.

set -u
cd "$(dirname "$0")/../.." || exit 1

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

expected_files="
GLOSSARY.md
AGENTS.md
docs/agents/domain.md
docs/agents/issue-tracker.md
docs/agents/triage-labels.md
docs/agents/writing.md
"
for file in $expected_files; do
  [ -f "$file" ] || fail "missing file: $file"
done


# Every relative Markdown link in these documents points at a file that exists.
# Covers inline links, [text](target), and reference definitions, [label]: target.
documents=$(git ls-files "*.md")
for document in $documents; do
  folder=$(dirname "$document")
  targets=$(
    sed '/^```/,/^```/d' "$document" | tr -d '\r' | grep -o -E '\]\([^)[:space:]]+' | sed -E 's/^\]\(//'
    sed '/^```/,/^```/d' "$document" | tr -d '\r' | grep -E '^\[[^]]+\]:[[:space:]]+[^[:space:]]+' |
      sed -E 's/^\[[^]]+\]:[[:space:]]+([^[:space:]]+).*/\1/'
  )
  for target in $targets; do
    case "$target" in
      http://* | https://* | mailto:* | '#'*) continue ;;
    esac
    path="${target%%#*}"
    [ -e "$folder/$path" ] || fail "$document links to $target, which does not exist"
  done
done

# AGENTS.md names the documents an agent must read as paths in code spans.
if [ -f AGENTS.md ]; then
  named=$(tr -d '\r' < AGENTS.md | grep -o -E '`[^`[:space:]]+\.md`' | tr -d '`')
  for path in $named; do
    [ -f "$path" ] || fail "AGENTS.md names $path, which does not exist"
  done
  grep -q -F 'docs/agents/writing.md' AGENTS.md ||
    fail "AGENTS.md does not point to docs/agents/writing.md"
fi

# The writing rules link to the catalogue they are built on.
if [ -f docs/agents/writing.md ]; then
  grep -q -F 'https://en.wikipedia.org/wiki/Wikipedia:Signs_of_AI_writing' docs/agents/writing.md ||
    fail "docs/agents/writing.md does not link to the Wikipedia list"
fi

for lane in intake specification build review deploy operate demo; do
  [ -s "workshop/$lane/README.md" ] || fail "Missing $lane guide"
done
for guide in README.md workshop/README.md; do
  grep -Ei '(^|[^a-z])(node(js)?|npm|npx|pipx?|python|brew|bash|pwsh)([^a-z]|$)' "$guide" &&
    fail "$guide sends participants through the maintainer toolchain"
done
for phrase in macOS Windows starter/index.html preview/index.html faulty/index.html recovered/index.html; do
  grep -Fq "$phrase" workshop/README.md || fail "Missing participant instruction: $phrase"
done
for command in 'bash workshop/demo/rehearse.sh' 'node workshop/operate/incident.mjs' 'node workshop/demo/pack.mjs'; do
  grep -Fq "$command" workshop/MAINTAINERS.md || fail "Missing maintainer command: $command"
done
for file in workshop/demo/workflows/*.yml; do
  for script in $(grep -oE 'workshop/[a-zA-Z0-9._/-]+\.(sh|mjs)' "$file"); do
    [ -s "$script" ] || fail "$file calls missing $script"
  done
done
[ "$failures" -eq 0 ] || exit 1
echo "Document checks passed"
