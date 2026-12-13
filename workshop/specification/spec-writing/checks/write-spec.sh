#!/usr/bin/env bash
# Writes a spec into a ticket. The to-spec skill drafts with it.
# See workshop/specification/spec-writing/README.md.
#
#   bash workshop/specification/spec-writing/checks/write-spec.sh <ticket number> < spec
#
# Reads the spec from stdin: a "## Spec" section written from spec-template.md. The spec
# replaces the ticket's "## Spec" section when it has one. Otherwise it goes in before
# "## Comments", or at the end of a ticket with no comments. The command changes no label.
#
# Each comment from spec-critic since the ticket last escalated ends a round between the
# drafter and the critic. When there have been more rounds than Specification's limit in
# workshop/escalation/limits.yml, the command writes no spec and escalates instead:
# escalate to human replaces ready-for-spec, with the three-part record
# (workshop/escalation/README.md).
#
# Exit 0 when it wrote the spec. Exit 1 when it escalated. Exit 2 when the command was
# wrong, the ticket is not on ready-for-spec, or the input does not start with "## Spec";
# then nothing changed.
#
# TRACKER_DIR and TRACKER_NOW pass through to the tracker. LIMITS_FILE passes through
# to workshop/escalation/limit.sh.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"

[ $# -eq 1 ] || { echo "usage: write-spec.sh <ticket number>, with the spec on stdin" >&2; exit 2; }
ticket=$1
path=$(bash "$tracker" path "$ticket") || exit 2

if ! bash "$tracker" labels "$ticket" | grep -x 'ready-for-spec' > /dev/null; then
  echo "ticket $ticket is not on ready-for-spec. Nothing changed." >&2
  exit 2
fi

spec=$(tr -d '\r')
first=$(printf '%s\n' "$spec" | grep -v '^[[:space:]]*$' | head -1)
if [ "$first" != "## Spec" ]; then
  echo "the spec must start with \"## Spec\". Nothing changed." >&2
  exit 2
fi
spec=$(printf '%s\n' "$spec" | sed -n '/^## Spec$/,$p')

# The critiques since the ticket last escalated: the comments from spec-critic after the
# last comment with an escalation record.
limit=$(bash "$here/../../../escalation/limit.sh" specification) || exit 2
rounds=$(bash "$tracker" show "$ticket" | tr -d '\r' | awk '
  /^## Comments$/ && fence == "" { comments = 1; next }
  !comments { next }
  fence == "" && /^### / { if (index($0, "### spec-critic, ") == 1) count++; next }
  fence == "" && index($0, "Escalated to a human") == 1 { count = 0 }
  {
    if (fence == "" && match($0, /^`{3,}/)) fence = substr($0, 1, RLENGTH)
    else if (fence != "" && $0 == fence) fence = ""
  }
  END { print count + 0 }')
if [ "$rounds" -gt "$limit" ]; then
  {
    echo "What happened: spec-critic has critiqued $rounds drafts of this spec, and Specification's round limit is $limit, in \`workshop/escalation/limits.yml\`. The new draft was not written."
    echo
    echo "What was tried: the drafter wrote a draft and spec-critic critiqued it, $rounds times. No state label advanced: \`ready-for-spec\` was replaced by \`escalate to human\`."
    echo
    echo "Decision needed: read the newest critique, then finish the spec by hand, or add what the drafter is missing to the ticket. To have the drafter draft again, replace \`escalate to human\` with \`ready-for-spec\`. The round count starts again after the relabel."
  } | bash "$here/../../../escalation/escalate.sh" "$ticket" ready-for-spec write-spec > /dev/null || exit 2
  echo "ticket $ticket: ready-for-spec -> escalate to human (round limit $limit reached)"
  exit 1
fi

# Drops the old "## Spec" section, then puts the new one before "## Comments" or at the end.
printf '%s\n' "$spec" > "$path.spec"
tr -d '\r' < "$path" | awk -v specfile="$path.spec" '
  function put(blank_after) {
    while ((getline line < specfile) > 0) print line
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
mv "$path.new" "$path" && rm -f "$path.spec"
echo "ticket $ticket: spec written"
