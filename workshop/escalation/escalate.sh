#!/usr/bin/env bash
# Escalates a ticket to a human: the one command every activity escalates with.
# See workshop/escalation/README.md.
#
#   bash workshop/escalation/escalate.sh <ticket number> <trigger label> <author> [--by <who>] < record
#
# Reads the three-part record from stdin. It has the lines "What happened:",
# "What was tried:" and "Decision needed:", in that order, each at the start of a line
# and with text after the colon. Other lines, such as a list of findings, may come
# between and after them.
#
# Replaces the trigger label with escalate to human and keeps the ticket's other
# labels. Then it adds the record to the ticket as a comment from <author>, under the
# line "Escalated to a human by <who>.", or "Escalated to a human by `<author>`."
# without --by. Prints "ticket <number>: <trigger label> -> escalate to human".
#
# Exit 0 when the ticket is escalated. Exit 2, with nothing changed, for a usage error,
# a ticket that does not exist or a record without its three parts in order.
#
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../tracker/tracker.sh"

usage() {
  echo "usage: escalate.sh <ticket number> <trigger label> <author> [--by <who>] < record" >&2
  exit 2
}

[ $# -ge 3 ] && [ -n "$2" ] && [ -n "$3" ] || usage
ticket=$1
trigger=$2
author=$3
shift 3
by="\`$author\`"
while [ $# -gt 0 ]; do
  case "$1" in
    --by) [ $# -ge 2 ] && [ -n "$2" ] || usage; by=$2; shift 2 ;;
    *) usage ;;
  esac
done
record=$(tr -d '\r')

# The parts the record lacks, one per line, or nothing when it has all three in order.
problems=$(printf '%s\n' "$record" | awk '
  BEGIN { split("What happened|What was tried|Decision needed", names, "|") }
  {
    for (i = 1; i <= 3; i++) {
      prefix = names[i] ":"
      if (index($0, prefix) == 1) {
        text = substr($0, length(prefix) + 1)
        gsub(/[[:space:]]/, "", text)
        if (text != "" && !line[i]) { line[i] = NR }
      }
    }
  }
  END {
    for (i = 1; i <= 3; i++) {
      if (!line[i]) print "the line \"" names[i] ":\" is missing or has no text"
      else if (i > 1 && line[i - 1] && line[i] < line[i - 1]) print "\"" names[i] ":\" comes before \"" names[i - 1] ":\""
    }
  }')
if [ -n "$problems" ]; then
  echo "escalate: the record does not have the three parts; nothing changed" >&2
  printf '%s\n' "$problems" | sed 's/^/- /' >&2
  exit 2
fi

labels=$(bash "$tracker" labels "$ticket") || exit 2
kept=()
while IFS= read -r label; do
  [ -z "$label" ] || [ "$label" = "$trigger" ] || [ "$label" = "escalate to human" ] || kept+=("$label")
done <<< "$labels"
bash "$tracker" set-labels "$ticket" "escalate to human" "${kept[@]}" || exit 2
printf 'Escalated to a human by %s.\n\n%s\n' "$by" "$record" | bash "$tracker" comment "$ticket" "$author"
echo "ticket $ticket: $trigger -> escalate to human"
