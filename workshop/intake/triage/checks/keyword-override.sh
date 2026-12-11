#!/usr/bin/env bash
# The keyword override. It runs after the triage agent writes its output and before
# the schema check moves any label. When the ticket's title or body names a risk word
# from risk-words.txt, it sets crossCutting to true in the output, whatever the agent
# said, and leaves a comment that keeps the agent's value.
# See workshop/intake/triage/README.md, "Extra work".
#
#   bash workshop/intake/triage/checks/keyword-override.sh <ticket number> <output file>
#
# Exit 0 when it ran, whether or not it changed the output. Output that is not a JSON
# object with crossCutting is left as it is, for the schema check to escalate.
# Exit 2 is a usage error, a missing ticket, or a risk-word list it cannot read, and
# changes nothing.
#
# Needs jq. RISK_WORDS overrides the list. TRACKER_DIR and TRACKER_NOW pass through
# to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
words_file="${RISK_WORDS:-$here/risk-words.txt}"
words_name=workshop/intake/triage/checks/risk-words.txt
[ -n "${RISK_WORDS:-}" ] && words_name=$RISK_WORDS

usage() {
  echo "usage: keyword-override.sh <ticket number> <output file>" >&2
  exit 2
}

[ $# -eq 2 ] || usage
ticket=$1
output_file=$2
path=$(bash "$tracker" path "$ticket") || exit 2
command -v jq > /dev/null || { echo "keyword-override: jq is not installed" >&2; exit 2; }
[ -f "$words_file" ] || { echo "keyword-override: no risk-word list at $words_file" >&2; exit 2; }

words=()
while IFS= read -r line || [ -n "$line" ]; do
  line=$(printf '%s' "$line" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')
  case "$line" in '' | '#'*) continue ;; esac
  if ! printf '%s' "$line" | grep -q -E '^[a-z0-9]+([ -][a-z0-9]+)*$'; then
    echo "keyword-override: $words_name has a line that is not a plain word: $line" >&2
    exit 2
  fi
  words+=("$line")
done < <(tr -d '\r' < "$words_file")

# The title and the body: the front matter's title, and everything after the front
# matter up to the comments.
text=$(tr -d '\r' < "$path" | awk '
  NR == 1 && $0 == "---" { part = 1; next }
  part == 1 && index($0, "title: ") == 1 { print substr($0, 8); next }
  part == 1 && $0 == "---" { part = 2; next }
  part == 2 && $0 == "## Comments" { exit }
  part == 2 { print }')

found=""
for word in "${words[@]}"; do
  if printf '%s\n' "$text" | grep -q -i -E "(^|[^[:alnum:]])$word"; then
    found=$word
    break
  fi
done

if [ -z "$found" ]; then
  echo "ticket $ticket: no risk word; the output is unchanged"
  exit 0
fi

if ! jq -s -e 'length == 1 and (.[0] | type == "object" and has("crossCutting"))' "$output_file" > /dev/null 2>&1; then
  echo "ticket $ticket: names the risk word $found, but the output is not a triage output; left for the schema check"
  exit 0
fi

was=$(jq -c .crossCutting "$output_file" | tr -d '\r')
if [ "$was" = true ]; then
  echo "ticket $ticket: names the risk word $found; the output already says crossCutting true"
  exit 0
fi

digest="sha256:$(sha256sum "$output_file" | cut -d ' ' -f 1)"
jq '.crossCutting = true' "$output_file" > "$output_file.new" && mv "$output_file.new" "$output_file"
{
  echo "Keyword override: the ticket names \`$found\`, a risk word in \`$words_name\`. The agent's output said \`crossCutting: $was\`. The override set it to \`true\` before the schema check ran."
  echo
  echo "Agent output before the override: $digest"
} | bash "$tracker" comment "$ticket" keyword-override
echo "ticket $ticket: keyword override: crossCutting $was -> true (risk word: $found)"
