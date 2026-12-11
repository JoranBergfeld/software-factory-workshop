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
# Exit 0 when it wrote the spec. Exit 2 when the command was wrong, the ticket is not on
# ready-for-spec, or the input does not start with "## Spec"; then nothing changed.
#
# TRACKER_DIR passes through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"

[ $# -eq 1 ] || { echo "usage: write-spec.sh <ticket number>, with the spec on stdin" >&2; exit 2; }
ticket=$1
path=$(bash "$tracker" path "$ticket") || exit 2

if ! bash "$tracker" labels "$ticket" | grep -q -x 'ready-for-spec'; then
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
