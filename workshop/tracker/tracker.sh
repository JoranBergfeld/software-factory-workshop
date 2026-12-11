#!/usr/bin/env bash
# The local Markdown tracker. A ticket is one Markdown file in the tickets folder.
# See workshop/tracker/README.md.
#
#   bash workshop/tracker/tracker.sh create <bug|feature|chore> <title>   prints the new ticket's number
#   bash workshop/tracker/tracker.sh import <file>                        prints the new ticket's number
#   bash workshop/tracker/tracker.sh list
#   bash workshop/tracker/tracker.sh show <number>
#   bash workshop/tracker/tracker.sh path <number>
#   bash workshop/tracker/tracker.sh labels <number>                      one label per line
#   bash workshop/tracker/tracker.sh set-labels <number> [<label>...]     replaces every label
#   bash workshop/tracker/tracker.sh comment <number> <author>            reads the comment from stdin
#   bash workshop/tracker/tracker.sh state <number>                       prints open or closed
#   bash workshop/tracker/tracker.sh close <number>                       closes the ticket
#
# TRACKER_DIR overrides the tickets folder. TRACKER_NOW overrides the time stamped on comments.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tickets="${TRACKER_DIR:-$here/tickets}"

die() {
  echo "tracker: $1" >&2
  exit 2
}

ticket_path() {
  case "$1" in '' | *[!0-9]*) die "not a ticket number: $1" ;; esac
  local match
  for match in "$tickets/$1"-*.md; do
    [ -f "$match" ] && { echo "$match"; return 0; }
  done
  die "no ticket $1 in $tickets"
}

next_number() {
  local highest=0 file number
  for file in "$tickets"/*.md; do
    [ -f "$file" ] || continue
    number=$(basename "$file")
    number=${number%%-*}
    case "$number" in '' | *[!0-9]*) continue ;; esac
    [ "$number" -gt "$highest" ] && highest=$number
  done
  echo $((highest + 1))
}

slug() {
  printf '%s' "$1" | tr '[:upper:]' '[:lower:]' | sed -E 's/[^a-z0-9]+/-/g; s/^-+//; s/-+$//' | cut -c1-60
}

# Writes a new ticket: number, title, the needs-triage label and a body read from stdin.
write_ticket() {
  local number=$1 title=$2 path
  mkdir -p "$tickets"
  path="$tickets/$number-$(slug "$title").md"
  {
    echo "---"
    echo "id: $number"
    echo "title: $title"
    echo "labels: needs-triage"
    echo "---"
    echo
    cat
  } > "$path"
  echo "$number"
}

# Prints the value of a front matter field.
field() {
  awk -v name="$2" '
    NR == 1 && $0 == "---" { inside = 1; next }
    inside && $0 == "---" { exit }
    inside && index($0, name ": ") == 1 { print substr($0, length(name) + 3); exit }
    inside && $0 == name ":" { exit }
  ' "$1"
}

command=${1:-}
[ $# -gt 0 ] && shift

case "$command" in
  create)
    [ $# -eq 2 ] || die "usage: create <bug|feature|chore> <title>"
    form="$here/forms/$1.md"
    [ -f "$form" ] || die "no issue form named $1; the forms are bug, feature and chore"
    write_ticket "$(next_number)" "$2" < "$form"
    ;;
  import)
    [ $# -eq 1 ] && [ -f "$1" ] || die "usage: import <file>"
    title=$(field "$1" title)
    [ -n "$title" ] || die "$1 has no title in its front matter"
    # The body is everything after the front matter, without the blank lines that open it.
    awk 'NR == 1 && $0 == "---" { part = 1; next }
         part == 1 && $0 == "---" { part = 2; next }
         part == 2 { if (!started && $0 == "") next; started = 1; print }' "$1" |
      write_ticket "$(next_number)" "$title"
    ;;
  list)
    for file in "$tickets"/*.md; do
      [ -f "$file" ] || continue
      printf '%s  %s  %s\n' "$(field "$file" id)" "$(field "$file" labels)" "$(field "$file" title)"
    done | sort -n
    ;;
  show)
    path=$(ticket_path "${1:-}") || exit 2
    cat "$path"
    ;;
  path)
    ticket_path "${1:-}"
    ;;
  labels)
    path=$(ticket_path "${1:-}") || exit 2
    field "$path" labels | tr ',' '\n' | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -v '^$'
    exit 0
    ;;
  set-labels)
    path=$(ticket_path "${1:-}") || exit 2
    shift
    joined=""
    for label in "$@"; do
      case "$label" in *,*) die "a label cannot contain a comma: $label" ;; esac
      joined="${joined:+$joined, }$label"
    done
    awk -v labels="$joined" '
      NR == 1 && $0 == "---" { inside = 1; print; next }
      inside && $0 == "---" { inside = 0 }
      inside && ($0 == "labels:" || index($0, "labels: ") == 1) { print (labels == "" ? "labels:" : "labels: " labels); next }
      { print }
    ' "$path" > "$path.new" && mv "$path.new" "$path"
    ;;
  comment)
    [ $# -eq 2 ] || die "usage: comment <number> <author>, with the comment on stdin"
    path=$(ticket_path "$1") || exit 2
    text=$(cat)
    [ -n "$text" ] || die "the comment is empty"
    now=${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}
    {
      grep -q -x -F '## Comments' "$path" || printf '\n## Comments\n'
      printf '\n### %s, %s\n\n%s\n' "$2" "$now" "$text"
    } >> "$path"
    ;;
  state)
    path=$(ticket_path "${1:-}") || exit 2
    state=$(field "$path" state)
    echo "${state:-open}"
    ;;
  close)
    path=$(ticket_path "${1:-}") || exit 2
    # A closed ticket has the line state: closed after its labels.
    awk '
      NR == 1 && $0 == "---" { inside = 1; print; next }
      inside && index($0, "state:") == 1 { next }
      inside && $0 == "---" { if (!written) print "state: closed"; inside = 0; print; next }
      { print }
      inside && ($0 == "labels:" || index($0, "labels: ") == 1) { print "state: closed"; written = 1 }
    ' "$path" > "$path.new" && mv "$path.new" "$path"
    ;;
  *)
    sed -n '2,16p' "$0" | sed 's/^# \{0,1\}//'
    [ -z "$command" ] || exit 2
    ;;
esac
