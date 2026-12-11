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

# The shared escalation command checks the three parts, replaces ready-for-build with
# escalate to human and posts the record. Each line of the record is its own paragraph.
{
  tr -d '\r' < "$record" | awk 'NF { print; print "" }'
  echo "To resume, replace \`escalate to human\` with \`ready-for-build\`."
} | bash "$here/../../../escalation/escalate.sh" "$ticket" ready-for-build "$agent" --by "the implementation agent" > /dev/null || exit 2

echo "ticket $ticket: ready-for-build -> escalate to human (record from $record)"
