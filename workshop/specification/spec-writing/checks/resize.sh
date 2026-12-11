#!/usr/bin/env bash
# A resize in Specification: a person replaces the size of a ticket on ready-for-spec,
# without sending it back to Intake. See workshop/specification/spec-writing/README.md.
#
#   bash workshop/specification/spec-writing/checks/resize.sh <ticket number> <small|medium|large> --by <name>
#
# It replaces the size:<size> label, adds a comment in the person's name, and appends
# one line to the predicted-versus-actual log, with the source spec-resize. The ticket
# stays on ready-for-spec. What it gets next depends on the new size: a Wayfinder map for
# large work, a short spec for medium work, and acceptance criteria for small work,
# which then goes to Build through approval.
#
# The predicted size is the one in the ticket's last passed classification provenance.
# A ticket that classification did not size predicts the size it had before its first resize.
#
# Exit 0 when it recorded the resize. Exit 2 when the command was wrong, the ticket is
# not on ready-for-spec, or it already has that size; then nothing changed.
#
# SIZE_LOG overrides the log file. TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
log="${SIZE_LOG:-$here/../../../intake/classification/predicted-vs-actual.tsv}"

usage() {
  echo "usage: resize.sh <ticket number> <small|medium|large> --by <name>" >&2
  exit 2
}

[ $# -eq 4 ] && [ "$3" = --by ] && [ -n "$4" ] || usage
ticket=$1
actual=$2
by=$4
case "$actual" in small | medium | large) ;; *) usage ;; esac

path=$(bash "$tracker" path "$ticket") || exit 2

labels=()
current=""
type=none
on_spec=no
while IFS= read -r label; do
  case "$label" in
    size:*) current=${label#size:}; labels+=("size:$actual") ;;
    type:*) type=${label#type:}; labels+=("$label") ;;
    ready-for-spec) on_spec=yes; labels+=("$label") ;;
    *) labels+=("$label") ;;
  esac
done < <(bash "$tracker" labels "$ticket")
[ -n "$current" ] || labels+=("size:$actual")
if [ "$on_spec" = no ]; then
  echo "ticket $ticket is not on ready-for-spec. Nothing changed." >&2
  exit 2
fi
if [ "$current" = "$actual" ]; then
  echo "ticket $ticket already has size:$actual. Nothing changed." >&2
  exit 2
fi

# The size in the last provenance block that classification-gate wrote for a passed output.
predicted=$(awk '
  /^### / { gate = ($0 ~ /^### classification-gate, /) }
  gate && /^```provenance$/ { inside = 1; passed = 0; size = ""; next }
  inside && /^```$/ { inside = 0; if (passed) last = size; next }
  inside && ($0 == "schema-check: passed" || $0 == "schema-gate: passed") { passed = 1 }
  inside && /^size: / { size = substr($0, 7) }
  END { print last }
' "$path")
# A ticket classification did not size predicts what the first resize recorded, and
# without one, the size it has now.
if [ -z "$predicted" ]; then
  predicted=$(sed -n -E 's/^Spec resize: [a-z]+ -> [a-z]+\. The predicted size was ([a-z]+)\..*/\1/p' "$path" | head -1)
fi
predicted=${predicted:-${current:-none}}

case "$actual" in
  large) next="It stays on ready-for-spec and gets a Wayfinder map in place of a short spec." ;;
  medium) next="It stays on ready-for-spec and gets a short spec." ;;
  small) next="It stays on ready-for-spec until its acceptance criteria are written and approved, and then goes to Build." ;;
esac

now=${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}
bash "$tracker" set-labels "$ticket" "${labels[@]}"
printf 'Spec resize: %s -> %s. The predicted size was %s. %s\n' "${current:-none}" "$actual" "$predicted" "$next" |
  bash "$tracker" comment "$ticket" "$by"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$now" "$ticket" "$type" "$predicted" "$actual" spec-resize "$by" >> "$log"
echo "ticket $ticket: size:${current:-none} -> size:$actual (spec resize, predicted $predicted)"
echo "$next"
