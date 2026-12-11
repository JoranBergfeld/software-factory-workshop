#!/usr/bin/env bash
# Tests the workshop's documents: those at the repository root, under docs/ and under workshop/.
# The eShop snapshot's own documents are not tested.
# Run from anywhere: bash docs/tests/docs-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.

set -u
cd "$(dirname "$0")/../.." || exit 1

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

# The files ticket #23 lands, at the paths the ticket names.
expected_files="
GLOSSARY.md
AGENTS.md
docs/agents/domain.md
docs/agents/issue-tracker.md
docs/agents/triage-labels.md
docs/agents/writing.md
docs/research/dotnet-sample-apps.md
docs/research/copilot-surfaces-off-github.md
docs/research/participant-toolchain.md
"
for file in $expected_files; do
  [ -f "$file" ] || fail "missing file: $file"
done

# Two reports sat in a top-level research/ folder on their branches. They moved.
[ -e research ] && fail "research/ exists at the root; reports belong in docs/research/"

# Every relative Markdown link in these documents points at a file that exists.
# Covers inline links, [text](target), and reference definitions, [label]: target.
documents=$(ls GLOSSARY.md AGENTS.md README.md 2>/dev/null; find docs workshop -name '*.md' 2>/dev/null | sort)
for document in $documents; do
  folder=$(dirname "$document")
  targets=$(
    tr -d '\r' < "$document" | grep -o -E '\]\([^)[:space:]]+' | sed -E 's/^\]\(//'
    tr -d '\r' < "$document" | grep -E '^\[[^]]+\]:[[:space:]]+[^[:space:]]+' |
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

# The workshop README is for participants: it opens with the aim of the workshop,
# then how to work through it, and links to the maintainers' page.
if [ -f workshop/README.md ]; then
  readme_headings=$(tr -d '\r' < workshop/README.md | grep -E '^## ' | tr '\n' '|')
  readme_layout='## What the workshop is for|## Shop, the sample application|## How to work through it|## Before the first lab|## Index of labs|## Time envelope|'
  [ "$readme_headings" = "$readme_layout" ] || fail "workshop/README.md does not have the participant sections in order: $readme_headings"
  grep -q -F '](MAINTAINERS.md)' workshop/README.md || fail "workshop/README.md does not link to MAINTAINERS.md"
else
  fail "missing file: workshop/README.md"
fi

# The maintainers' page describes the shop and holds the layouts that later documents link to.
if [ -f workshop/MAINTAINERS.md ]; then
  grep -q -F 'app/index.html' workshop/MAINTAINERS.md ||
    fail "workshop/MAINTAINERS.md does not describe the shop"
  grep -q -F 'node --test' workshop/MAINTAINERS.md ||
    fail "workshop/MAINTAINERS.md does not name node --test"
  for heading in '## The sample application' '## Repository layout' '## Activity folder shape' '## Lab guide layout' '## Checks and tests'; do
    grep -q -x -F "$heading" workshop/MAINTAINERS.md || fail "workshop/MAINTAINERS.md has no section: $heading"
  done
else
  fail "missing file: workshop/MAINTAINERS.md"
fi
grep -q -F '](workshop/README.md)' README.md 2> /dev/null || fail "README.md does not link to workshop/README.md"
# The root README is for participants: its first section says where to start.
first_heading=$(tr -d '\r' < README.md 2> /dev/null | grep -m 1 -E '^## ')
[ "$first_heading" = '## Where to start' ] || fail "README.md does not open with the section: ## Where to start"
[ -f workshop/preflight/README.md ] || fail "missing file: workshop/preflight/README.md"

# Every activity's lab guide has the sections of the lab guide layout, in that order,
# and its maturity steps section has one subsection per maturity step.
lanes="intake specification build test review deploy operate"
for lane in $lanes; do
  for guide in workshop/"$lane"/*/README.md; do
    [ -f "$guide" ] || continue
    headings=$(tr -d '\r' < "$guide" | grep -E '^## ')
    expected=$'## What this activity owns\n## State labels\n## What the checkpoint provides\n## Maturity steps\n## Lab\n## Extra work\n## Optional'
    [ "$headings" = "$expected" ] || fail "$guide does not have the sections of the lab guide layout in order"
    steps=$(tr -d '\r' < "$guide" | awk '/^## Maturity steps$/ { inside = 1; next } /^## / { inside = 0 } inside && /^### /' | wc -l)
    [ "$steps" -ge 2 ] || fail "$guide has fewer than two maturity step subsections"
  done
  [ -d "workshop/$lane" ] && { [ -f "workshop/$lane/README.md" ] || fail "missing lane README: workshop/$lane/README.md"; }
done

# The triage, classification and review lab guides have a subsection for each of their four maturity steps.
for guide in workshop/intake/triage/README.md workshop/intake/classification/README.md workshop/review/review/README.md; do
  for step in baseline decoration augmentation graduation; do
    tr -d '\r' 2> /dev/null < "$guide" | grep -q -i -E "^### [0-9. ]*$step" ||
      fail "$guide has no subsection for the $step maturity step"
  done
done

# The spec-writing lab guide has a subsection for each of its four maturity steps,
# including augmentation and graduation, which the lab does not build.
for step in baseline decoration augmentation graduation; do
  tr -d '\r' 2> /dev/null < workshop/specification/spec-writing/README.md | grep -q -i -E "^### [0-9. ]*$step" ||
    fail "workshop/specification/spec-writing/README.md has no subsection for the $step maturity step"
done

# The Specification lane README sets spec depth by size and says where specs and
# durable decisions live.
if [ -f workshop/specification/README.md ]; then
  for phrase in 'size:small' 'size:medium' 'size:large' 'short spec' 'Wayfinder map' 'tracker' 'ADR' 'GLOSSARY.md'; do
    grep -q -F "$phrase" workshop/specification/README.md || fail "workshop/specification/README.md does not mention $phrase"
  done
else
  fail "missing file: workshop/specification/README.md"
fi

# The Build lane README names the labels Build consumes and sets. The implementation lab
# guide has one subsection per maturity step of Build's three, and its Playwright MCP
# section is marked optional and names its prerequisite.
if [ -f workshop/build/README.md ]; then
  for label in ready-for-build ready-for-review 'escalate to human'; do
    grep -q -F "\`$label\`" workshop/build/README.md || fail "workshop/build/README.md does not name the label $label"
  done
else
  fail "missing file: workshop/build/README.md"
fi
guide=workshop/build/implementation/README.md
if [ -f "$guide" ]; then
  steps=$(tr -d '\r' < "$guide" | awk '/^## Maturity steps$/ { inside = 1; next } /^## / { inside = 0 } inside && /^### /' | wc -l)
  [ "$steps" -eq 3 ] || fail "$guide has $steps maturity step subsections, expected 3"
  lab_steps=$(tr -d '\r' < "$guide" | awk '/^## Lab$/ { inside = 1; next } /^## / { inside = 0 } inside && /^[0-9]+\. /' | wc -l)
  [ "$lab_steps" -ge 4 ] || fail "$guide has $lab_steps numbered lab steps"
  playwright=$(tr -d '\r' < "$guide" | awk '/^### .*Playwright MCP/ { inside = 1; print; next } /^##/ { inside = 0 } inside')
  [ -n "$playwright" ] || fail "$guide has no Playwright MCP subsection"
  printf '%s\n' "$playwright" | head -1 | grep -q -i 'optional' || fail "$guide does not mark the Playwright MCP section optional"
  printf '%s\n' "$playwright" | grep -q -i 'prerequisite' || fail "$guide does not name the prerequisite of Playwright MCP"
else
  fail "missing file: $guide"
fi

# The maintainers' page names the one command that runs every test under workshop/.
grep -q -F 'bash workshop/run-tests.sh' workshop/MAINTAINERS.md 2> /dev/null || fail "workshop/MAINTAINERS.md does not name bash workshop/run-tests.sh"
[ -f LICENSE ] || fail "missing file: LICENSE"

# The Deploy lane README lists its three activities in the maturity table.
if [ -f workshop/deploy/README.md ]; then
  grep -q -x -F '| Activity | Baseline | Progression criteria |' workshop/deploy/README.md ||
    fail "workshop/deploy/README.md has no maturity table"
  for activity in Deployment 'Rollout verification' 'Release control'; do
    grep -q -E "^\| $activity \| " workshop/deploy/README.md ||
      fail "workshop/deploy/README.md has no table row for $activity"
  done
  # The Azure walkthrough has numbered steps, and the guided checkpoint links to
  # the recorded output of both runs.
  for heading in '## Azure walkthrough' '## Guided checkpoint' '## Optional'; do
    grep -q -x -F "$heading" workshop/deploy/README.md || fail "workshop/deploy/README.md has no section: $heading"
  done
  tr -d '\r' < workshop/deploy/README.md | awk '/^## Azure walkthrough$/ { inside = 1; next } /^## / { inside = 0 } inside && /^[0-9]+\. /' |
    grep -q . || fail "workshop/deploy/README.md has no numbered steps in the Azure walkthrough"
  for run in healthy-run.txt failing-run.txt; do
    grep -q -F "](release-control/tests/recorded/$run)" workshop/deploy/README.md ||
      fail "the guided checkpoint in workshop/deploy/README.md does not link to $run"
  done
else
  fail "missing file: workshop/deploy/README.md"
fi

# The Operate lane README has the maturity table of its three activities and numbered lab steps.
if [ -f workshop/operate/README.md ]; then
  operate=$(tr -d '\r' < workshop/operate/README.md)
  printf '%s\n' "$operate" | grep -q -x -F '| Activity | Baseline and supervised use | Evidence for greater autonomy |' ||
    fail "workshop/operate/README.md has no maturity table"
  for activity in Investigation 'Mitigation and recovery verification' 'Prevention handoff'; do
    printf '%s\n' "$operate" | grep -q -E "^\| $activity \| .*\| .*\|$" ||
      fail "workshop/operate/README.md has no maturity table row for $activity"
  done
  lab_steps=$(printf '%s\n' "$operate" | awk '/^## Lab$/ { inside = 1; next } /^## / { inside = 0 } inside && /^[0-9]+\. /' | wc -l)
  [ "$lab_steps" -ge 10 ] || fail "workshop/operate/README.md has $lab_steps numbered lab steps"
else
  fail "missing file: workshop/operate/README.md"
fi

# The Azure provisioning README covers the path without Azure, each step, the
# resources and their cost, and how to confirm teardown.
if [ -f workshop/azure/README.md ]; then
  for heading in '## Without Azure' '## Provision' '## What it creates' '## Cost per day' '## Tear down' '## Runs on a real subscription'; do
    grep -q -x -F "$heading" workshop/azure/README.md || fail "workshop/azure/README.md has no section: $heading"
  done
  for command in 'bash workshop/azure/provision.sh' 'bash workshop/azure/teardown.sh'; do
    grep -q -F "$command" workshop/azure/README.md || fail "workshop/azure/README.md does not give the command: $command"
  done
else
  fail "missing file: workshop/azure/README.md"
fi

# Every lab guide has the sections of the lab guide layout, in order.
for guide in workshop/deploy/deployment/README.md workshop/deploy/rollout-verification/README.md \
  workshop/deploy/release-control/README.md workshop/operate/investigation/README.md \
  workshop/operate/mitigation/README.md workshop/operate/prevention-handoff/README.md; do
  if [ ! -f "$guide" ]; then
    fail "missing file: $guide"
    continue
  fi
  headings=$(tr -d '\r' < "$guide" | grep -E '^## ' | tr '\n' '|')
  layout='## What this activity owns|## State labels|## What the checkpoint provides|## Maturity steps|## Lab|## Extra work|## Optional|'
  [ "$headings" = "$layout" ] || fail "$guide does not have the lab guide sections in order: $headings"
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "docs tests passed"
