#!/usr/bin/env bash
# The escalation command of the implementation agent. When the agent stops, it writes
# the three-part record to a file and runs this command, which puts the record on the
# ticket and replaces ready-for-build with escalate to human.
# See workshop/build/implementation/README.md and workshop/escalation/README.md.
#
#   bash workshop/build/implementation/checks/escalate.sh <ticket number> <record file> [--agent <name>]
#
# The record file has three lines, in this order, each with text after the colon:
#   What happened: ...
#   What was tried: ...
#   Decision needed: ...
#
# Exit 0 when the ticket is escalated. Exit 2, with nothing changed, for a usage error,
# a record without its three parts, or a ticket that is not eligible for
# implementation (see workshop/escalation/eligible.sh).
#
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"

usage() {
  echo "usage: escalate.sh <ticket number> <record file> [--agent <name>]" >&2
  exit 2
}

[ $# -ge 2 ] || usage
ticket=$1
record=$2
shift 2
agent=implementation
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) [ $# -ge 2 ] && [ -n "$2" ] || usage; agent=$2; shift 2 ;;
    *) usage ;;
  esac
done
bash "$tracker" path "$ticket" > /dev/null || exit 2
reason=$(bash "$here/../../../escalation/eligible.sh" "$ticket" implementation) ||
  { echo "escalate: $reason" >&2; exit 2; }
[ -f "$record" ] || { echo "escalate: there is no record file $record" >&2; exit 2; }

# The parts the record lacks, one per line, or nothing when it has all three in order.
problems=$(tr -d '\r' < "$record" | awk '
  BEGIN { split("What happened|What was tried|Decision needed", names, "|") }
  {
    for (i = 1; i <= 3; i++) {
      prefix = names[i] ":"
      if (index($0, prefix) == 1) {
        text = substr($0, length(prefix) + 1)
        gsub(/[[:space:]]/, "", text)
        if (text != "") { line[i] = NR }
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
  echo "escalate: the record $record does not have the three parts; nothing changed" >&2
  printf '%s\n' "$problems" | sed 's/^/- /' >&2
  exit 2
fi

kept=()
while IFS= read -r label; do
  [ "$label" = ready-for-build ] || kept+=("$label")
done < <(bash "$tracker" labels "$ticket")
bash "$tracker" set-labels "$ticket" "escalate to human" "${kept[@]}" || exit 2

{
  echo "Escalated to a human by the implementation agent."
  echo
  tr -d '\r' < "$record" | awk 'NF { print; print "" }'
  echo "To resume, replace \`escalate to human\` with \`ready-for-build\`."
} | bash "$tracker" comment "$ticket" "$agent"

echo "ticket $ticket: ready-for-build -> escalate to human (record from $record)"
