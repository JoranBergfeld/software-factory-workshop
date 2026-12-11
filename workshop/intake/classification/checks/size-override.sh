#!/usr/bin/env bash
# A size override: a person replaces a ticket's size label after classification.
# See workshop/intake/classification/README.md.
#
#   bash workshop/intake/classification/checks/size-override.sh <ticket number> <small|medium|large> --by <name>
#
# It replaces the size:<size> label, adds a comment in the person's name, and appends
# one line to the predicted-versus-actual log. The classification agent's comment and
# the provenance comment stay as they are. The state label does not change.
# The predicted size is read from the ticket's last passed classification provenance.
# Exit 0 when it recorded the override. Exit 2 when the command was wrong, the ticket
# has no size prediction, or it already has that size; then nothing changed.
#
# SIZE_LOG overrides the log file. TRACKER_DIR and TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"
log="${SIZE_LOG:-$here/../predicted-vs-actual.tsv}"

usage() {
  echo "usage: size-override.sh <ticket number> <small|medium|large> --by <name>" >&2
  exit 2
}

[ $# -eq 4 ] && [ "$3" = --by ] && [ -n "$4" ] || usage
ticket=$1
actual=$2
by=$4
case "$actual" in small | medium | large) ;; *) usage ;; esac

path=$(bash "$tracker" path "$ticket") || exit 2

# The size in the last provenance block that classification-gate wrote for a passed output.
predicted=$(awk '
  /^### / { gate = ($0 ~ /^### classification-gate, /) }
  gate && /^```provenance$/ { inside = 1; passed = 0; size = ""; next }
  inside && /^```$/ { inside = 0; if (passed) last = size; next }
  inside && ($0 == "schema-check: passed" || $0 == "schema-gate: passed") { passed = 1 }
  inside && /^size: / { size = substr($0, 7) }
  END { print last }
' "$path")
if [ -z "$predicted" ]; then
  echo "ticket $ticket has no size prediction from classification. Nothing changed." >&2
  exit 2
fi

labels=()
current=""
type=none
while IFS= read -r label; do
  case "$label" in
    size:*) current=${label#size:}; labels+=("size:$actual") ;;
    type:*) type=${label#type:}; labels+=("$label") ;;
    *) labels+=("$label") ;;
  esac
done < <(bash "$tracker" labels "$ticket")
[ -n "$current" ] || labels+=("size:$actual")
if [ "$current" = "$actual" ]; then
  echo "ticket $ticket already has size:$actual. Nothing changed." >&2
  exit 2
fi

now=${TRACKER_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}
bash "$tracker" set-labels "$ticket" "${labels[@]}"
printf 'Size override: %s -> %s. The classification agent predicted %s.\n' "${current:-none}" "$actual" "$predicted" |
  bash "$tracker" comment "$ticket" "$by"
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$now" "$ticket" "$type" "$predicted" "$actual" size-override "$by" >> "$log"
echo "ticket $ticket: size:${current:-none} -> size:$actual (size override, predicted $predicted)"
