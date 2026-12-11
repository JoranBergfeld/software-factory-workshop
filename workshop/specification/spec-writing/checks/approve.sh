#!/usr/bin/env bash
# Approval of a spec: a person approves the spec in a ticket on ready-for-spec.
# See workshop/specification/spec-writing/README.md.
#
#   bash workshop/specification/spec-writing/checks/approve.sh <ticket number> --by <name>
#
# Approval moves the ticket to ready-for-build only when the build-ready check passes
# on its spec. Then it replaces ready-for-spec with ready-for-build and adds a comment
# in the person's name. Approval sets no priority: when the work is built stays with a
# person. A large or cross-cutting ticket is not approved here: it gets a Wayfinder map.
#
# Exit 0 when the ticket moved to ready-for-build. Exit 1 when the spec is not
# build-ready or the ticket needs a Wayfinder map; then nothing changed and the lines
# say why. Exit 2 when the command was wrong or the ticket is not on ready-for-spec.
#
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"

[ $# -eq 3 ] && [ "$2" = --by ] && [ -n "$3" ] ||
  { echo "usage: approve.sh <ticket number> --by <name>" >&2; exit 2; }
ticket=$1
by=$3
bash "$tracker" path "$ticket" > /dev/null || exit 2

current=()
while IFS= read -r label; do current+=("$label"); done < <(bash "$tracker" labels "$ticket")
on_spec=no
for label in "${current[@]}"; do
  case "$label" in
    ready-for-spec) on_spec=yes ;;
    size:large | cross-cutting) wayfinder=$label ;;
  esac
done
if [ "$on_spec" = no ]; then
  echo "ticket $ticket is not on ready-for-spec. Nothing changed." >&2
  exit 2
fi
if [ -n "${wayfinder:-}" ]; then
  echo "ticket $ticket: not approved, it stays on ready-for-spec"
  echo "- the ticket is $wayfinder: it gets a Wayfinder map, not a short spec"
  exit 1
fi

if ! check=$(bash "$here/build-ready.sh" "$ticket"); then
  printf '%s\n' "$check"
  echo "ticket $ticket: not approved, it stays on ready-for-spec"
  exit 1
fi

labels=()
for label in "${current[@]}"; do
  [ "$label" = ready-for-spec ] && label=ready-for-build
  labels+=("$label")
done
bash "$tracker" set-labels "$ticket" "${labels[@]}"
printf 'Approved the spec. The build-ready check passed. Approval does not set priority.\n' |
  bash "$tracker" comment "$ticket" "$by"
echo "ticket $ticket: ready-for-spec -> ready-for-build (approved by $by)"
