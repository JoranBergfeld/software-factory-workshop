#!/usr/bin/env bash
# Incident records for the Operate lane. An incident record is a Markdown file with
# the same format as a tracker ticket, kept in its own folder so that Intake never
# picks it up. See workshop/operate/README.md.
#
#   bash workshop/operate/incident.sh open <telemetry folder>     plays the alert; prints the incident's number
#   bash workshop/operate/incident.sh field <number> <name>       prints a front matter field
#   bash workshop/operate/incident.sh set-field <number> <name> <value>
#   bash workshop/operate/incident.sh escalate <number> <author> <label to remove> <what happened> <what was tried> <decision needed>
#   bash workshop/operate/incident.sh list | show | path | labels | set-labels | comment ...   as in workshop/tracker/tracker.sh
#
# INCIDENTS_DIR overrides the incidents folder (default workshop/operate/incidents).
# TRACKER_NOW overrides the time stamped on comments.

set -u
here=$(cd "$(dirname "$0")" && pwd)
export TRACKER_DIR="${INCIDENTS_DIR:-$here/incidents}"
tracker="$here/../tracker/tracker.sh"

die() {
  echo "incident: $1" >&2
  exit 2
}

command=${1:-}
[ $# -gt 0 ] && shift

case "$command" in
  open)
    [ $# -eq 1 ] && [ -f "$1/alert.json" ] || die "usage: open <telemetry folder with an alert.json>"
    command -v jq > /dev/null || die "jq is not installed"
    telemetry=${1%/}
    alert="$telemetry/alert.json"
    title=$(jq -r '"\(.name) on \(.service)"' "$alert" | tr -d '\r')
    seed=$(mktemp)
    {
      echo "---"
      echo "title: $title"
      echo "---"
      echo
      echo "## Alert"
      echo
      jq -r '"- Alert: \(.id)",
             "- Fired at: \(.firedAt)",
             "- Service: \(.service)",
             "- Endpoint: \(.endpoint)",
             "- Condition: \(.condition)",
             "- Window: \(.window.from) to \(.window.to)"' "$alert" | tr -d '\r'
      echo "- Telemetry: \`$telemetry\`"
    } > "$seed"
    number=$(bash "$tracker" import "$seed") || { rm -f "$seed"; exit 2; }
    rm -f "$seed"
    bash "$tracker" set-labels "$number" ready-for-investigation
    bash "$0" set-field "$number" telemetry "$telemetry"
    echo "$number"
    ;;
  field)
    [ $# -eq 2 ] || die "usage: field <number> <name>"
    path=$(bash "$tracker" path "$1") || exit 2
    awk -v name="$2" '
      NR == 1 && $0 == "---" { inside = 1; next }
      inside && $0 == "---" { exit }
      inside && index($0, name ": ") == 1 { print substr($0, length(name) + 3); exit }
    ' "$path"
    ;;
  set-field)
    [ $# -eq 3 ] || die "usage: set-field <number> <name> <value>"
    path=$(bash "$tracker" path "$1") || exit 2
    awk -v name="$2" -v value="$3" '
      NR == 1 && $0 == "---" { inside = 1; print; next }
      inside && index($0, name ": ") == 1 { if (!done) print name ": " value; done = 1; next }
      inside && $0 == "---" { if (!done) print name ": " value; done = 1; inside = 0 }
      { print }
    ' "$path" > "$path.new" && mv "$path.new" "$path"
    ;;
  escalate)
    [ $# -eq 6 ] || die "usage: escalate <number> <author> <label to remove> <what happened> <what was tried> <decision needed>"
    printf 'What happened: %s\n\nWhat was tried: %s\n\nDecision needed: %s\n' "$4" "$5" "$6" |
      bash "$here/../escalation/escalate.sh" "$1" "$3" "$2" > /dev/null
    ;;
  list | show | path | labels | set-labels | comment)
    exec bash "$tracker" "$command" "$@"
    ;;
  *)
    sed -n '2,13p' "$0" | sed 's/^# \{0,1\}//'
    [ -z "$command" ] || exit 2
    ;;
esac
