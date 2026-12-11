#!/usr/bin/env bash
# Graduation: build-ready without approval, for a category of work a person has graduated.
# See workshop/specification/spec-writing/README.md#graduation.
#
#   bash workshop/specification/spec-writing/checks/graduate.sh <ticket number>
#
# It moves a ticket on ready-for-spec to ready-for-build with no person's approval when
# all of these hold:
#
#   - the ticket is not size:large and not cross-cutting: a Wayfinder map never graduates;
#   - the graduation policy grants graduation to the ticket's category, <type>/<size>;
#   - the ledger for that category is within the policy's thresholds (checks/ledger.sh);
#   - the build-ready check passes on the spec;
#   - the newest spec-critic comment finds every acceptance criterion of the spec verifiable.
#
# Then it replaces ready-for-spec with ready-for-build, comments as spec-graduation and
# exits 0. Otherwise it prints one line per reason, changes nothing and exits 1: approval
# by a person is still required (checks/approve.sh). Exit 2 when the command was wrong,
# the ticket is not on ready-for-spec, or the ledger or the policy cannot be read.
#
# SPEC_LEDGER and GRADUATION_POLICY pass through to ledger.sh. TRACKER_DIR and
# TRACKER_NOW pass through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)
tracker="$here/../../../tracker/tracker.sh"

[ $# -eq 1 ] || { echo "usage: graduate.sh <ticket number>" >&2; exit 2; }
ticket=$1
path=$(bash "$tracker" path "$ticket") || exit 2

current=()
on_spec=no
type=""
size=""
wayfinder=""
while IFS= read -r label; do
  current+=("$label")
  case "$label" in
    ready-for-spec) on_spec=yes ;;
    type:*) type=${label#type:} ;;
    size:*) size=${label#size:} ;;
  esac
  case "$label" in size:large | cross-cutting) wayfinder=$label ;; esac
done < <(bash "$tracker" labels "$ticket")
if [ "$on_spec" = no ]; then
  echo "ticket $ticket is not on ready-for-spec. Nothing changed." >&2
  exit 2
fi

refuse() {
  echo "ticket $ticket: approval is still required, it stays on ready-for-spec"
  printf -- '- %s\n' "$@"
  exit 1
}

if [ -n "$wayfinder" ]; then
  refuse "the ticket is $wayfinder: it gets a Wayfinder map, and Wayfinder maps never graduate"
fi
[ -n "$type" ] && [ -n "$size" ] || refuse "the ticket has no type: or no size: label, so it is in no category"
category="$type/$size"

reasons=()
details=$(bash "$here/ledger.sh" "$category" 2>&1)
within=$?
if [ "$within" = 2 ]; then
  printf '%s\n' "$details" >&2
  exit 2
fi
printf '%s\n' "$details" | grep -q -x 'grant: yes' ||
  reasons+=("the graduation policy grants no graduation to $category")
if [ "$within" != 0 ]; then
  reasons+=("the ledger for $category is outside the policy's thresholds: $(printf '%s\n' "$details" | sed -n 's/^override rate: //p'), $(printf '%s\n' "$details" | sed -n 's/^thresholds: //p')")
fi

if ! check=$(bash "$here/build-ready.sh" "$ticket"); then
  reasons+=("the build-ready check failed: $(printf '%s\n' "$check" | sed -n 's/^- //p' | paste -s -d ';' - | sed 's/;/; /g')")
fi

# The number of acceptance criteria in the spec, counted as the build-ready check counts them.
criteria=$(tr -d '\r' < "$path" | awk '
  /^## / { spec = ($0 == "## Spec"); next }
  spec && /^### / { inside = ($0 == "### Acceptance criteria"); next }
  spec && inside' | sed -e ':a' -e '/<!--/ { /-->/! { N; ba; }; s/<!--.*-->//g; }' |
  sed -E 's/^([[:space:]]*([-*]|[0-9]+\.)[[:space:]]+)\[[ xX]?\]/\1/' |
  grep -c -E '^[[:space:]]*([-*]|[0-9]+\.)[[:space:]]+[^[:space:]]')

# The "Verifiable criteria:" line of the newest spec-critic comment.
verdict=$(tr -d '\r' < "$path" | awk '
  /^## Comments$/ { comments = 1; next }
  comments && /^### / { critic = ($0 ~ /^### spec-critic, /); if (critic) line = ""; next }
  comments && critic && /^Verifiable criteria: / { line = $0 }
  END { print line }')
if [ -z "$verdict" ]; then
  reasons+=("spec-critic has not critiqued the spec")
elif ! printf '%s\n' "$verdict" | grep -q -x -E "Verifiable criteria: $criteria of $criteria" || [ "$criteria" = 0 ]; then
  reasons+=("the newest critique does not find all $criteria criteria verifiable: $verdict")
fi

[ ${#reasons[@]} -eq 0 ] || refuse "${reasons[@]}"

labels=()
for label in "${current[@]}"; do
  [ "$label" = ready-for-spec ] && label=ready-for-build
  labels+=("$label")
done
bash "$tracker" set-labels "$ticket" "${labels[@]}"
summary=$(printf '%s\n' "$details" | sed -n 's/^override rate: //p')
printf 'Graduated: %s. No person approved this spec. The build-ready check passed, spec-critic finds every criterion verifiable, the graduation policy grants %s, and the ledger is within its thresholds. Override rate: %s. A person can still override this spec. Graduation does not set priority.\n' \
  "$category" "$category" "$summary" | bash "$tracker" comment "$ticket" spec-graduation
echo "ticket $ticket: ready-for-spec -> ready-for-build (graduated: $category)"
