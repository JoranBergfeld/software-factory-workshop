#!/usr/bin/env bash
# Tests the graduation lab without a model: the prepared ledger, the starting graduation
# policy, the ledger command and the graduation command, which sets ready-for-build
# without a person's approval for a category that has graduated.
# Run from anywhere: bash workshop/specification/spec-writing/tests/graduation-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
. workshop/test-helpers.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export TRACKER_NOW=2026-12-11T09:00:00Z
activity=workshop/specification/spec-writing
seed=$activity/seed/out-of-stock-item.md
recorded=$activity/tests/recorded
graduate=$activity/checks/graduate.sh
ledger=$activity/checks/ledger.sh
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }
labels() { tracker labels "$1" | paste -s -d '|' -; }
tab=$(printf '\t')

# A policy for the tests: one entry per category, with the grant given.
policy() {
  export GRADUATION_POLICY="$work/policy-$1.yml"
  cat > "$GRADUATION_POLICY" <<EOF
# A test policy.
feature/small:
  grant: $2
  minimum-drafts: 4
  maximum-override-percent: 25
  edits-count-as-overrides: ${3:-no}
EOF
}

# A ledger for the tests: feature/small with the outcomes given, one draft each.
ledger_of() {
  export SPEC_LEDGER="$work/ledger-$1.tsv"
  shift
  printf '# date\tticket\ttype\tsize\toutcome\twhat the person changed\n' > "$SPEC_LEDGER"
  n=100
  for outcome in "$@"; do
    n=$((n + 1))
    printf '2026-11-01\t%s\tfeature\tsmall\t%s\t\n' "$n" "$outcome" >> "$SPEC_LEDGER"
  done
}

# A fresh tracker with the seeded ticket as ticket 1, sized small, its small draft
# written and critiqued: every criterion verifiable.
fresh() {
  export TRACKER_DIR="$work/tickets-$1"
  rm -rf "$TRACKER_DIR"
  tracker import "$seed" > /dev/null
  tracker set-labels 1 ready-for-spec size:small type:feature
  ws_run "$activity/checks/write-spec.sh" 1 < "$recorded/out-of-stock-small-draft.md" > /dev/null
  tracker comment 1 spec-critic < "$recorded/out-of-stock-small-draft-critique.md"
}

# With the grant set and the ledger within thresholds, the draft is build-ready without approval.
policy granted yes
ledger_of within approved approved approved edited overridden
fresh graduated
output=$(ws_run "$graduate" 1 2>&1)
code=$?
[ "$code" = 0 ] || fail "a graduated category exited $code: $output"
[ "$(labels 1)" = "ready-for-build|size:small|type:feature" ] || fail "a graduated category ended on: $(labels 1)"
printf '%s\n' "$output" | grep -q -x -F "ticket 1: ready-for-spec -> ready-for-build (graduated: feature/small)" ||
  fail "graduation did not print the label change: $output"
case "$(tracker show 1)" in *"### spec-graduation, 2026-12-11T09:00:00Z"*"No person approved this spec"*) ;;
  *) fail "graduation left no comment that says no person approved the spec" ;; esac

# Runs graduation on ticket 1 and asserts that approval is still required: exit 1, the
# reason printed, and the ticket unchanged.
still_needs_approval() {
  local name=$1 reason=$2 before output code
  before=$(tracker show 1)
  output=$(ws_run "$graduate" 1 2>&1)
  code=$?
  [ "$code" = 1 ] || fail "$name: graduation exited $code, expected 1: $output"
  [ "$(tracker show 1)" = "$before" ] || fail "$name: graduation changed the ticket"
  printf '%s\n' "$output" | grep -q -x -F "ticket 1: approval is still required, it stays on ready-for-spec" ||
    fail "$name: graduation did not say approval is still required: $output"
  printf '%s\n' "$output" | grep -q -F -- "$reason" || fail "$name: graduation did not print '$reason': $output"
}

# With the grant set and the ledger outside thresholds, approval is still required:
# too many overrides, too few drafts, or edits that the policy counts as overrides.
policy granted yes
ledger_of overrides approved approved overridden overridden
fresh overrides
still_needs_approval "too many overrides" "the ledger for feature/small is outside the policy's thresholds: 50% (2 of 4)"
ledger_of few approved approved approved
fresh few
still_needs_approval "too few drafts" "the ledger for feature/small is outside the policy's thresholds"
policy edits yes yes
ledger_of edits approved approved edited overridden
fresh edits
still_needs_approval "edits counted" "50% (2 of 4), counting overridden and edited drafts"

# With the ledger within thresholds and no grant, approval is still required.
policy no-grant no
ledger_of within-no-grant approved approved approved edited overridden
fresh no-grant
still_needs_approval "no grant" "the graduation policy grants no graduation to feature/small"
# A category the policy does not name has no grant and no thresholds.
cat > "$GRADUATION_POLICY" <<'EOF'
bug/small:
  grant: yes
  minimum-drafts: 1
  maximum-override-percent: 100
EOF
fresh unnamed
still_needs_approval "unnamed category" "the graduation policy grants no graduation to feature/small"

# Approval by a person still works on a category that has not graduated.
ws_run "$activity/checks/approve.sh" 1 --by ana > /dev/null 2>&1 || fail "approval failed where graduation refused"
[ "$(labels 1)" = "ready-for-build|size:small|type:feature" ] || fail "approval after a refused graduation ended on: $(labels 1)"

# Large and cross-cutting work always needs a person, whatever the policy says, even
# with a policy that grants large work and a ledger within its thresholds.
export GRADUATION_POLICY="$work/policy-large.yml"
for size in small medium large; do
  printf 'feature/%s:\n  grant: yes\n  minimum-drafts: 1\n  maximum-override-percent: 100\n' "$size"
done > "$GRADUATION_POLICY"
export SPEC_LEDGER="$work/ledger-large.tsv"
for size in small medium large; do printf '2026-11-01\t1%s\tfeature\t%s\tapproved\t\n' "${#size}" "$size"; done > "$SPEC_LEDGER"
for set_to in "ready-for-spec size:large type:feature" "ready-for-spec size:small type:feature cross-cutting"; do
  fresh wayfinder
  tracker set-labels 1 $set_to
  still_needs_approval "$set_to" "Wayfinder maps never graduate"
done
ws_run "$ledger" feature/large | grep -q -x -F "grant: no, large work gets a Wayfinder map and never graduates" ||
  fail "the ledger command reports a grant for large work"

# The draft itself must pass: the build-ready check, and a critique that finds every
# criterion verifiable. Otherwise a graduated category still needs a person.
policy granted yes
ledger_of within approved approved approved edited overridden
fresh unlinked
ws_run "$activity/checks/write-spec.sh" 1 < "$recorded/out-of-stock-draft-unlinked.md" > /dev/null
still_needs_approval "build-ready check fails" "the build-ready check failed: the Ticket section is not filled"
export TRACKER_DIR="$work/tickets-no-critique"
tracker import "$seed" > /dev/null
tracker set-labels 1 ready-for-spec size:small type:feature
ws_run "$activity/checks/write-spec.sh" 1 < "$recorded/out-of-stock-small-draft.md" > /dev/null
still_needs_approval "no critique" "spec-critic has not critiqued the spec"
fresh one-unverifiable
sed 's/^Verifiable criteria: 2 of 2$/Verifiable criteria: 1 of 2/' "$recorded/out-of-stock-small-draft-critique.md" |
  tracker comment 1 spec-critic
still_needs_approval "newest critique finds one unverifiable" "Verifiable criteria: 1 of 2"
# A critique of an older draft with another number of criteria does not count.
fresh stale-critique
ws_run "$activity/checks/write-spec.sh" 1 < "$recorded/out-of-stock-draft.md" > /dev/null
still_needs_approval "stale critique" "does not find all 4 criteria verifiable"

# Graduation applies only to a ticket on ready-for-spec.
fresh not-on-spec
tracker set-labels 1 ready-for-build size:small type:feature
ws_run "$graduate" 1 > /dev/null 2>&1
[ $? = 2 ] || fail "graduation of a ticket that is not on ready-for-spec did not exit 2"
ws_run "$graduate" > /dev/null 2>&1
[ $? = 2 ] || fail "graduation without a ticket number did not exit 2"

# The starting policy, which a person owns, grants nothing, and has one entry for each
# category that can graduate: every type, small and medium. It has none for large work.
unset GRADUATION_POLICY SPEC_LEDGER
starting=$activity/graduation-policy.yml
[ -f "$starting" ] || fail "missing file: $starting"
grep -q -E '^[a-z]+/large:' "$starting" && fail "the starting policy has an entry for large work"
for type in bug feature chore; do
  for size in small medium; do
    grep -q -x "$type/$size:" "$starting" || fail "the starting policy has no entry for $type/$size"
  done
done
grep -E '^[[:space:]]+grant:' "$starting" | grep -v -q -E 'grant: no$' && fail "the starting policy grants a category"

# The prepared ledger. Under the starting thresholds, bug/small is within them and
# every other category is outside, each for a reason a participant can read off its
# numbers: too few drafts, or too many overrides.
[ -f "$activity/seed/spec-ledger.tsv" ] || fail "missing file: $activity/seed/spec-ledger.tsv"
expect_category() {
  local category=$1 code=$2 line=$3 output
  output=$(ws_run "$ledger" "$category" 2>&1)
  [ $? = "$code" ] || fail "the prepared ledger for $category exited $?, expected $code: $output"
  printf '%s\n' "$output" | grep -q -x -F -- "$line" || fail "the prepared ledger for $category did not print '$line': $output"
}
expect_category bug/small 0 "bug/small: 26 drafts, 21 approved as drafted, 3 edited, 2 overridden"
expect_category bug/small 0 "thresholds: 20 drafts or more, 10% or less: within"
expect_category feature/small 1 "feature/small: 12 drafts, 10 approved as drafted, 1 edited, 1 overridden"
expect_category chore/small 1 "chore/small: 22 drafts, 16 approved as drafted, 2 edited, 4 overridden"
expect_category bug/medium 1 "bug/medium: 14 drafts, 8 approved as drafted, 3 edited, 3 overridden"
expect_category feature/medium 1 "feature/medium: 18 drafts, 9 approved as drafted, 5 edited, 4 overridden"
expect_category chore/medium 1 "chore/medium: 6 drafts, 4 approved as drafted, 1 edited, 1 overridden"
# The answer for small bugs turns on what counts: with edits counted, they are outside.
export GRADUATION_POLICY="$work/policy-edits-counted.yml"
sed '/^bug\/small:/,/^[^[:space:]]/ s/edits-count-as-overrides: no/edits-count-as-overrides: yes/' "$starting" > "$GRADUATION_POLICY"
expect_category bug/small 1 "override rate: 19% (5 of 26), counting overridden and edited drafts"
# Every overridden or edited draft says what the person changed.
tr -d '\r' < "$activity/seed/spec-ledger.tsv" | awk -F '\t' '!/^#/ && ($5 == "edited" || $5 == "overridden") && $6 == ""' | grep -q . &&
  fail "the prepared ledger has an edited or overridden draft that does not say what changed"
tr -d '\r' < "$activity/seed/spec-ledger.tsv" | awk -F '\t' '!/^#/ && $5 != "approved" && $5 != "edited" && $5 != "overridden"' | grep -q . &&
  fail "the prepared ledger has an outcome other than approved, edited or overridden"

# The table of every category lists them with their grant.
unset GRADUATION_POLICY
table=$(ws_run "$ledger")
printf '%s\n' "$table" | grep -q -E '^bug/small +26 +21 +3 +2 +8% +yes +no$' || fail "the ledger table has no bug/small line: $table"

# The lab: a person grants small bugs in the policy, and a small bug's draft graduates.
export GRADUATION_POLICY="$work/policy-lab.yml"
sed '/^bug\/small:/,/^[^[:space:]]/ s/grant: no/grant: yes/' "$starting" > "$GRADUATION_POLICY"
fresh lab
tracker set-labels 1 ready-for-spec size:small type:bug
output=$(ws_run "$graduate" 1 2>&1) || fail "a small bug did not graduate under the lab's policy: $output"
[ "$(labels 1)" = "ready-for-build|size:small|type:bug" ] || fail "a small bug under the lab's policy ended on: $(labels 1)"
fresh lab-feature
still_needs_approval "small feature under the lab's policy" "the graduation policy grants no graduation to feature/small"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
