#!/usr/bin/env bash
# Tests the instructor's slide deck in workshop/slides/.
# Run from anywhere: bash workshop/slides/tests/slides-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.

set -u
cd "$(dirname "$0")/../../.." || exit 1

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

slides=workshop/slides
render_command="pandoc --to revealjs --standalone --slide-level 2 --output $slides/deck.html $slides/[0-9]*.md"

# The README records the tool and the render command, and the command renders the deck.
if [ -f "$slides/README.md" ]; then
  grep -q -F "$render_command" "$slides/README.md" ||
    fail "$slides/README.md does not record the render command: $render_command"
else
  fail "missing file: $slides/README.md"
fi
if command -v pandoc > /dev/null; then
  output=$(mktemp -d)
  # shellcheck disable=SC2086 # the glob is part of the documented command
  if pandoc --to revealjs --standalone --slide-level 2 --output "$output/deck.html" $slides/[0-9]*.md 2> "$output/stderr"; then
    grep -q '<section' "$output/deck.html" || fail "the rendered deck has no slides"
  else
    fail "pandoc did not render the deck: $(head -c 500 "$output/stderr")"
  fi
  rm -rf "$output"
else
  fail "pandoc is not installed; the dev container installs it"
fi

# One file per section, in the order the ticket gives. Pandoc reads them in name order.
sections="
01-orientation.md
02-arc.md
03-intake.md
04-specification.md
05-build.md
06-review.md
07-deploy.md
08-operate.md
09-test.md
10-graduation.md
11-escalation.md
12-wrap-up.md
"
for file in $sections; do
  [ -f "$slides/$file" ] || fail "missing section: $slides/$file"
done
actual=$(cd "$slides" && ls [0-9]*.md 2> /dev/null | tr '\n' ' ')
expected=$(echo $sections | tr '\n' ' ')
[ "$actual" = "$expected" ] || fail "the section files are '$actual'; expected '$expected'"

deck=$(for file in $sections; do [ -f "$slides/$file" ] && echo "$slides/$file"; done)

# Every slide has speaker notes. A level-one or level-two heading opens a slide,
# and a pandoc notes block with at least one line of text belongs to it.
while IFS= read -r line; do
  [ -n "$line" ] && fail "$line"
done < <(for file in $deck; do
  tr -d '\r' < "$file" | awk -v file="$file" '
    function check() {
      if (title != "" && !noted) print file ": the slide \"" title "\" has no speaker notes"
    }
    /^```/ { fenced = !fenced; next }
    fenced { next }
    /^##? / { check(); title = $0; sub(/^##? /, "", title); noted = 0; innotes = 0; next }
    /^::: notes$/ { innotes = 1; next }
    /^:::$/ { innotes = 0; next }
    innotes && NF > 0 { noted = 1 }
    END { check() }
  '
done)

# Every in-scope lane has a section with a slide each for its activities, its maturity
# steps, its progression criteria, what the lab builds and what it does not build.
# The maturity steps start at a baseline.
for lane in 03-intake 04-specification 05-build 06-review 07-deploy 08-operate; do
  file="$slides/$lane.md"
  [ -f "$file" ] || continue
  headings=$(tr -d '\r' < "$file" | grep -E '^## ')
  for slide in 'activities' 'maturity steps' 'progression criteria' 'in the .* lab' 'not built in the .* lab'; do
    echo "$headings" | grep -q -i -E "^## .*$slide" || fail "$file has no slide titled with '$slide'"
  done
  grep -q -i 'baseline' "$file" || fail "$file does not show the baseline"
done

# The arc shows the time envelope as a table and calls it a planning envelope.
if [ -f "$slides/02-arc.md" ]; then
  for row in 'Setup and orientation \| 10' 'Greenfield introduction \| 15' 'Intake \| 25' 'Specification \| 25' \
    'Build and Review, including verification of the unit \| 35' 'Deploy and Operate \| 25' 'Wrap-up and next steps \| 15'; do
    grep -q -E "^\| $row \|$" "$slides/02-arc.md" || fail "$slides/02-arc.md has no time envelope row: $row"
  done
  grep -q -i 'planning envelope' "$slides/02-arc.md" || fail "$slides/02-arc.md does not call the time envelope a planning envelope"
fi

# Graduation goes lane by lane, with a different example in Specification, Review and Deploy,
# and one slide says that a workshop run does not produce the evidence graduation needs.
if [ -f "$slides/10-graduation.md" ]; then
  graduation=$(tr -d '\r' < "$slides/10-graduation.md")
  section() { echo "$graduation" | awk -v title="$1" '/^## / { on = ($0 == "## " title) } on'; }
  section 'Graduation in Specification' | grep -q -i 'type and size category' ||
    fail "the Specification graduation slide does not delegate drafting for a type and size category"
  section 'Graduation in Review' | grep -q -i 'risk of the diff' ||
    fail "the Review graduation slide does not delegate merging by the risk of the diff"
  section 'Graduation in Deploy' | grep -q -i 'rollback and widening separately' ||
    fail "the Deploy graduation slide does not grant rollback and widening separately"
  echo "$graduation" | grep -q -F 'A workshop run does not produce the evidence graduation needs.' ||
    fail "no slide states that a workshop run does not produce the evidence graduation needs"
fi

# No slide uses a word the glossary lists under "Avoid". A word is exempt when it is
# itself part of a glossary term, as "Activity" is, or "step" in "maturity step".
if [ -f GLOSSARY.md ]; then
  term_words=$(tr -d '\r' < GLOSSARY.md | grep -E '^\*\*[^*]+\*\*:$' | tr -d '*:' | tr 'A-Z ' 'a-z\n')
  avoided=$(tr -d '\r' < GLOSSARY.md | grep '^_Avoid_:' | sed -e 's/^_Avoid_: *//' -e 's/([^)]*)//g' |
    tr ',' '\n' | sed -e 's/^ *//' -e 's/ *$//' | tr 'A-Z' 'a-z' | sort -u)
  while IFS= read -r word; do
    [ -z "$word" ] && continue
    case "$word" in *' '*) ;; *) echo "$term_words" | grep -q -x -F "$word" && continue ;; esac
    for file in $deck; do
      while IFS= read -r hit; do
        fail "$file:$hit uses '$word', which the glossary says to avoid"
      done < <(tr -d '\r' < "$file" | grep -n -i -w -E "${word}(s|es)?")
    done
  done <<< "$avoided"
fi

# The writing rules in docs/agents/writing.md, where a script can check them: no em dashes,
# no curly quotation marks, no bold label opening a bullet, and none of the words the rules
# name as carriers of importance or as chatbot vocabulary.
writing_words='crucial|pivotal|testament|underscores?|delve|leverage|showcase|foster|enhance|multifaceted|additionally|prioriti[sz]e|serves as|stands as|boasts?|in summary|overall'
for file in $deck; do
  while IFS= read -r hit; do
    fail "$file:$hit breaks the writing rules"
  done < <(tr -d '\r' < "$file" |
    grep -n -i -E $'\u2014|[\u2018\u2019\u201c\u201d]|^[[:space:]]*[-*0-9.]+[[:space:]]+\\*\\*[^*]+:\\*\\*|\\b('"$writing_words"')\\b')
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "slides tests passed"
