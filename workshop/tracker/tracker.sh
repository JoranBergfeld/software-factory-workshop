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
#   bash workshop/tracker/tracker.sh probe                                hosted tracker: prints one ticket
#   bash workshop/tracker/tracker.sh state <number>                       prints open or closed
#   bash workshop/tracker/tracker.sh close <number>                       closes the ticket
#
# With a hosted tracker in the configuration (github, azure-devops or jira), labels,
# set-labels, comment, path and probe go to that tracker through hosted/<tracker>.sh.
# TRACKER_DIR overrides the tickets folder. TRACKER_NOW overrides the time stamped on comments.
#
# Labels are read and written through the label mapping in the workshop configuration,
# workshop/config.yml, which workshop setup writes: the front matter field that holds the
# labels, and the value each state label is stored as. A label the mapping does not name
# is stored as it is. Without a configuration, or without a mapping in it, the field is
# labels and every label is stored as it is. WORKSHOP_CONFIG overrides the configuration file.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tickets="${TRACKER_DIR:-$here/tickets}"
config="${WORKSHOP_CONFIG:-$here/../config.yml}"

die() {
  echo "tracker: $1" >&2
  exit 2
}

# The label mapping. label_field is the front matter field; stored_as maps a state label
# to the value in that field, and state_label maps it back.
label_field=labels
declare -A stored_as=() state_label=() setting=()
if [ -f "$config" ]; then
  while IFS=$'\t' read -r kind key value; do
    case "$kind" in
      setting) setting[$key]=$value ;;
      field) label_field=$key ;;
      map)
        case "$value" in *,*) die "$config maps $key to a value with a comma: $value" ;; esac
        stored_as[$key]=$value
        state_label[$value]=$key
        ;;
    esac
  done < <(tr -d '\r' < "$config" | awk '
    /^[a-z-]+: [^[:space:]]/ { key = $0; sub(/:.*/, "", key); value = substr($0, length(key) + 3); print "setting\t" key "\t" value }
    /^[^[:space:]#]/ { in_labels = ($0 == "labels:"); in_map = 0; next }
    !in_labels { next }
    /^  field: / { field = substr($0, 10); if (field != "none") print "field\t" field "\t"; next }
    /^  map:$/ { in_map = 1; next }
    /^  [^[:space:]]/ { in_map = 0; next }
    in_map && /^    "[^"]*": "[^"]*"$/ {
      line = substr($0, 6); split(line, parts, "\": \"")
      sub(/"$/, "", parts[2]); print "map\t" parts[1] "\t" parts[2]
    }')
fi
kind=${setting[tracker]:-markdown}
case "$kind" in
  markdown)
    case "$label_field" in id | title | '' | *[!A-Za-z0-9_-]*) die "$config names a label field that cannot be used: $label_field" ;; esac
    ;;
  github | azure-devops | jira) ;;
  *) die "$config names a tracker this script does not know: $kind" ;;
esac

# Prints the labels in the given stored field value, one per line, as state labels.
read_labels() {
  printf '%s' "$1" | tr ',' '\n' | to_state_labels
}

# Reads stored label values, one per line, and prints them as state labels.
to_state_labels() {
  local label
  sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//' | grep -v '^$' |
    while IFS= read -r label; do
      printf '%s\n' "${state_label[$label]:-$label}"
    done
}

# A hosted tracker: GitHub Issues, Azure DevOps or Jira. hosted/<tracker>.sh talks to it.
# The commands here map labels and number tickets the same way for every tracker.
if [ "$kind" != markdown ]; then
  set -o pipefail
  command -v jq > /dev/null || die "the $kind tracker needs jq"
  tool=curl
  [ "$kind" = github ] && tool=gh
  command -v "$tool" > /dev/null || die "the $kind tracker needs $tool"
  repository=${setting[repository]:-}
  organization=${setting[organization]:-}
  project=${setting[project]:-}
  site=${setting[site]:-}
  token_variable=${setting[tracker-token-variable]:-}
  # shellcheck source=/dev/null
  . "$here/hosted/$kind.sh"

  hosted_number() {
    case "$1" in '' | *[!0-9]*) die "not a ticket number: $1" ;; esac
  }
  need_token() {
    [ -n "$token_variable" ] && [ "$token_variable" != none ] || die "$config names no tracker-token-variable; run workshop setup again"
    token=${!token_variable:-}
    [ -n "$token" ] || die "the environment variable $token_variable is not set; it holds the $kind token. See workshop/setup/$kind.md."
  }

  command=${1:-}
  [ $# -gt 0 ] && shift
  case "$command" in
    labels)
      hosted_number "${1:-}"; need_token
      stored=$(hosted_read "$1") || die "$kind has no ticket $1, or did not answer"
      printf '%s\n' "$stored" | to_state_labels
      exit 0
      ;;
    set-labels)
      hosted_number "${1:-}"; need_token
      number=$1
      shift
      values=()
      for label in "$@"; do
        case "$label" in *,*) die "a label cannot contain a comma: $label" ;; esac
        values+=("${stored_as[$label]:-$label}")
      done
      hosted_write "$number" "${values[@]}" || die "$kind did not replace the labels on ticket $number"
      ;;
    comment)
      [ $# -eq 2 ] || die "usage: comment <number> <author>, with the comment on stdin"
      hosted_number "$1"; need_token
      text=$(cat)
      [ -n "$text" ] || die "the comment is empty"
      now=${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}
      hosted_comment "$1" "$(printf '### %s, %s\n\n%s' "$2" "$now" "$text")" || die "$kind did not take the comment on ticket $1"
      ;;
    path)
      hosted_number "${1:-}"; need_token
      hosted_url "$1" || die "$kind has no ticket $1, or did not answer"
      ;;
    probe)
      need_token
      item=$(hosted_probe) || die "the $kind token in $token_variable could not list a ticket"
      [ -n "$item" ] || die "the $kind token in $token_variable lists no ticket; create one ticket first"
      echo "$item"
      ;;
    create | import | list | show | state | close)
      die "$command is a command of the Markdown tracker. On the $kind tracker, create, read and close tickets in $kind itself. The tracker commands read labels, replace labels, add comments and probe."
      ;;
    *)
      sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'
      [ -z "$command" ] || exit 2
      ;;
  esac
  exit 0
fi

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
    echo "$label_field: ${stored_as[needs-triage]:-needs-triage}"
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
      printf '%s  %s  %s\n' "$(field "$file" id)" "$(read_labels "$(field "$file" "$label_field")" | paste -s -d ',' - | sed 's/,/, /g')" "$(field "$file" title)"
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
    read_labels "$(field "$path" "$label_field")"
    exit 0
    ;;
  set-labels)
    path=$(ticket_path "${1:-}") || exit 2
    shift
    joined=""
    for label in "$@"; do
      case "$label" in *,*) die "a label cannot contain a comma: $label" ;; esac
      joined="${joined:+$joined, }${stored_as[$label]:-$label}"
    done
    awk -v labels="$joined" -v name="$label_field" '
      NR == 1 && $0 == "---" { inside = 1; print; next }
      inside && $0 == "---" { inside = 0 }
      inside && ($0 == name ":" || index($0, name ": ") == 1) { print (labels == "" ? name ":" : name ": " labels); next }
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
    sed -n '2,19p' "$0" | sed 's/^# \{0,1\}//'
    [ -z "$command" ] || exit 2
    ;;
esac
