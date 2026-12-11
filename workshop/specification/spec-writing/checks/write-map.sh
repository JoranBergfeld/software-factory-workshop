#!/usr/bin/env bash
# Writes a Wayfinder map for a large or cross-cutting ticket. The wayfinder skill maps
# with it. See workshop/specification/spec-writing/README.md#wayfinder-maps.
#
#   bash workshop/specification/spec-writing/checks/write-map.sh <ticket number> < map
#
# Reads the map from stdin: a "## Wayfinder map" section with a "### Destination", a
# "### Decisions" section that holds one "#### <title>" subsection per decision, each
# with its question, and any other "### " sections, such as "### Out of scope".
#
# For each decision it creates one decision ticket, titled with the decision's title,
# whose body is the question and a link back to the ticket. A decision ticket carries
# the label wayfinder:decision and no state label, so no activity starts on it: a person
# answers it. The map goes into the ticket's body in place of its short spec, with each
# decision as "- [ ] #<number> <title>". The ticket's labels do not change.
#
# Exit 0 when it wrote the map. Exit 2 when the command was wrong, the ticket is not on
# ready-for-spec, is neither size:large nor cross-cutting, already has a map, or the
# input is not a map with at least one decision; then nothing changed.
#
# TRACKER_DIR passes through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"

[ $# -eq 1 ] || { echo "usage: write-map.sh <ticket number>, with the map on stdin" >&2; exit 2; }
ticket=$1
path=$(bash "$tracker" path "$ticket") || exit 2

on_spec=no
large=no
while IFS= read -r label; do
  case "$label" in
    ready-for-spec) on_spec=yes ;;
    size:large | cross-cutting) large=yes ;;
  esac
done < <(bash "$tracker" labels "$ticket")
if [ "$on_spec" = no ]; then
  echo "ticket $ticket is not on ready-for-spec. Nothing changed." >&2
  exit 2
fi
if [ "$large" = no ]; then
  echo "ticket $ticket is neither size:large nor cross-cutting: it gets a short spec, not a Wayfinder map. Nothing changed." >&2
  exit 2
fi
if tr -d '\r' < "$path" | grep -q -x '## Wayfinder map'; then
  echo "ticket $ticket already has a Wayfinder map. Nothing changed." >&2
  exit 2
fi

map=$(tr -d '\r')
first=$(printf '%s\n' "$map" | grep -v '^[[:space:]]*$' | head -1)
if [ "$first" != "## Wayfinder map" ]; then
  echo "the map must start with \"## Wayfinder map\". Nothing changed." >&2
  exit 2
fi
map=$(printf '%s\n' "$map" | sed -n '/^## Wayfinder map$/,$p')
titles=()
while IFS= read -r title; do titles+=("$title"); done < <(printf '%s\n' "$map" | awk '
  /^### / { decisions = ($0 == "### Decisions"); next }
  decisions && /^#### / { print substr($0, 6) }')
if [ ${#titles[@]} -eq 0 ]; then
  echo "the map has no decision: no \"#### <title>\" under \"### Decisions\". Nothing changed." >&2
  exit 2
fi

parent_title=$(tr -d '\r' < "$path" | sed -n 's/^title: //p' | head -1)
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# One decision ticket per decision.
numbers=()
for i in "${!titles[@]}"; do
  question=$(printf '%s\n' "$map" | awk -v want="$((i + 1))" '
    /^### / { decisions = ($0 == "### Decisions"); inside = 0; next }
    decisions && /^#### / { n++; inside = (n == want); next }
    inside { print }' | sed -e '/./,$!d' | sed -e ':a' -e '/^\n*$/{$d;N;ba' -e '}')
  {
    printf -- '---\ntitle: %s\n---\n\n## Question\n\n%s\n\n## Map\n\n' "${titles[$i]}" "$question"
    printf 'A decision on the Wayfinder map of #%s, %s. A person answers it.\n' "$ticket" "$parent_title"
  } > "$work/decision.md"
  number=$(bash "$tracker" import "$work/decision.md") || exit 2
  bash "$tracker" set-labels "$number" wayfinder:decision
  numbers+=("$number")
done

# The map, with each decision's subsection replaced by a line that links its ticket.
for i in "${!titles[@]}"; do printf -- '- [ ] #%s %s\n' "${numbers[$i]}" "${titles[$i]}"; done > "$work/list"
printf '%s\n' "$map" | awk -v listfile="$work/list" '
  /^### / {
    if (decisions && !listed) { while ((getline line < listfile) > 0) print line; print ""; listed = 1 }
    decisions = ($0 == "### Decisions"); print; if (decisions) print ""; next
  }
  decisions { next }
  { print }
  END { if (decisions && !listed) while ((getline line < listfile) > 0) print line }
' > "$work/map"

# Drops the short spec, then puts the map before "## Comments" or at the end.
tr -d '\r' < "$path" | awk -v mapfile="$work/map" '
  function put(blank_after) {
    while ((getline line < mapfile) > 0) print line
    if (blank_after) print ""
    done = 1
  }
  comments { print; next }
  $0 == "## Comments" { comments = 1; put(1); print; next }
  /^## / { skipping = ($0 == "## Spec") }
  skipping { next }
  { last = $0; n++; print }
  END { if (!done) { if (n && last != "") print ""; put(0) } }
' > "$path.new"
mv "$path.new" "$path"

list=$(printf '#%s, ' "${numbers[@]}")
echo "ticket $ticket: Wayfinder map written, decisions ${list%, }"
