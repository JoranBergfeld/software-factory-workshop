#!/usr/bin/env bash
# Reads the spec ledger against the graduation policy.
# See workshop/specification/spec-writing/README.md#the-ledger.
#
#   bash workshop/specification/spec-writing/checks/ledger.sh                  every category in the ledger
#   bash workshop/specification/spec-writing/checks/ledger.sh <type>/<size>    one category, such as bug/small
#
# The ledger has one line per past draft of to-spec: the date, the ticket, its type and
# size, and what a person did to the draft: approved (as drafted), edited or overridden.
# The policy has one entry per category: the grant, the fewest drafts the ledger must
# hold, the highest override rate it allows, and whether an edit counts as an override.
#
# With no category it prints one line per category and exits 0. With a category it
# prints the counts, the override rate, the policy's thresholds and the grant, and exits
# 0 when the ledger is within the thresholds and 1 when it is outside them or the policy
# has no entry for the category. Large work never graduates: its grant is always no.
# Exit 2 on a usage error. It changes nothing.
#
# SPEC_LEDGER overrides the ledger, GRADUATION_POLICY the policy.

set -u
here=$(cd "$(dirname "$0")" && pwd)
ledger="${SPEC_LEDGER:-$here/../seed/spec-ledger.tsv}"
policy="${GRADUATION_POLICY:-$here/../graduation-policy.yml}"

usage() {
  echo "usage: ledger.sh [<bug|feature|chore>/<small|medium|large>]" >&2
  exit 2
}
[ $# -le 1 ] || usage
[ -f "$ledger" ] || { echo "ledger.sh: no ledger at $ledger" >&2; exit 2; }
[ -f "$policy" ] || { echo "ledger.sh: no policy at $policy" >&2; exit 2; }

# Prints one policy value of a category, or nothing when the policy does not say.
policy_value() {
  tr -d '\r' < "$policy" | sed 's/[[:space:]]*#.*$//' | awk -v category="$1:" -v key="$2" '
    /^[^[:space:]]/ { inside = ($1 == category); next }
    inside && $1 == key ":" { print $2; exit }'
}

# Prints the counts of one category: drafts, approved, edited, overridden.
counts() {
  tr -d '\r' < "$ledger" | awk -F '\t' -v category="$1" '
    /^#/ || NF < 5 { next }
    $3 "/" $4 == category { drafts++; n[$5]++ }
    END { printf "%d %d %d %d\n", drafts, n["approved"], n["edited"], n["overridden"] }'
}

# Sets drafts, approved, edited, overridden, counted, rate, grant, minimum, maximum,
# edits and within for one category.
read_category() {
  read -r drafts approved edited overridden < <(counts "$1")
  minimum=$(policy_value "$1" minimum-drafts)
  maximum=$(policy_value "$1" maximum-override-percent)
  edits=$(policy_value "$1" edits-count-as-overrides)
  grant=$(policy_value "$1" grant)
  [ "$grant" = yes ] || grant=no
  case "$1" in */large) grant=no ;; esac
  counted=$overridden
  [ "$edits" = yes ] && counted=$((overridden + edited))
  rate=-
  [ "$drafts" -gt 0 ] && rate="$(( (counted * 100 + drafts / 2) / drafts ))%"
  within=no
  if [ -n "$minimum" ] && [ -n "$maximum" ] && [ "$drafts" -gt 0 ] &&
    [ "$drafts" -ge "$minimum" ] && [ $((counted * 100)) -le $((maximum * drafts)) ]; then
    within=yes
  fi
}

if [ $# -eq 0 ]; then
  printf '%-16s %6s %9s %7s %11s %14s %8s %6s\n' category drafts approved edited overridden "override rate" within grant
  for category in $(tr -d '\r' < "$ledger" | awk -F '\t' '!/^#/ && NF >= 5 { print $3 "/" $4 }' | sort -u); do
    read_category "$category"
    printf '%-16s %6s %9s %7s %11s %14s %8s %6s\n' "$category" "$drafts" "$approved" "$edited" "$overridden" "$rate" "$within" "$grant"
  done
  exit 0
fi

category=$1
printf '%s\n' "$category" | grep -q -x -E '(bug|feature|chore)/(small|medium|large)' || usage
read_category "$category"
echo "$category: $drafts drafts, $approved approved as drafted, $edited edited, $overridden overridden"
if [ "$edits" = yes ]; then counting="overridden and edited drafts"; else counting="overridden drafts only"; fi
echo "override rate: $rate ($counted of $drafts), counting $counting"
if [ -z "$minimum" ] || [ -z "$maximum" ]; then
  echo "thresholds: the policy has no thresholds for $category"
else
  echo "thresholds: $minimum drafts or more, $maximum% or less: $([ "$within" = yes ] && echo within || echo outside)"
fi
case "$category" in
  */large) echo "grant: no, large work gets a Wayfinder map and never graduates" ;;
  *) echo "grant: $grant" ;;
esac
[ "$within" = yes ]
