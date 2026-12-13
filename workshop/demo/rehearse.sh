#!/usr/bin/env bash
# Replay recorded agent output against real gates in an isolated repository.
set -euo pipefail
cd "$(dirname "$0")/../.."
root=$PWD
export FACTORY_STATE="${FACTORY_STATE:-$PWD/.factory}"
export TRACKER_DIR="$FACTORY_STATE/tickets" WORKSHOP_CONFIG="$FACTORY_STATE/config.yml"
export REVIEW_REPO="$FACTORY_STATE/repo"
mkdir -p "$FACTORY_STATE"
git clone -q --no-hardlinks . "$REVIEW_REPO"
cd "$REVIEW_REPO"
git switch -q -C main HEAD
git config user.name Workshop
git config user.email workshop@example.invalid
demo=workshop/demo
recorded=$demo/tests/recorded
review=workshop/review/review
tracker() { bash workshop/tracker/tracker.sh "$@"; }

{ printf '%s\n' '---' "title: $(cat "$demo/issue/title.txt")" '---'; cat "$demo/issue/body.md"; } > "$FACTORY_STATE/request.md"
id=$(tracker import "$FACTORY_STATE/request.md")
for step in triage classification; do
  bash "workshop/intake/$step/checks/$step-gate.sh" "$id" "$recorded/$step.json" --agent "$step"
done
spec=workshop/specification/spec-writing/checks
sed "s/#7/#$id/g" "$recorded/spec.md" | bash "$spec/write-spec.sh" "$id"
sed "s/#7/#$id/g" "$recorded/critique.md" | tracker comment "$id" spec-critic
GRADUATION_POLICY=$demo/policy/graduation-policy.yml bash "$spec/graduate.sh" "$id"

category=$(tracker labels "$id" | sed -n 's/^type://p')/$(tracker labels "$id" | sed -n 's/^size://p')
grep -Fxq "auto-trigger: $category" "$demo/policy/build-policy.yml"
bash workshop/review/candidate.sh create "$id" "$recorded/price.patch"
DEMO_CATALOG_ONLY=1 bash workshop/build/implementation/checks/handoff.sh "$id"
head=$(git rev-parse "candidate/$id")

cp "$review/samples/required/coverage.sh" "$review/checks/required/"
cp "$demo/security.sh" "$review/checks/required/"
export REVIEW_TESTS_COMMAND="bash workshop/demo/test-shop.sh"
if ! bash "$review/checks/run-checks.sh" "$id"; then tracker show "$id"; fi
bash "$review/checks/record-findings.sh" "$id" "$recorded/review.json"
bash "$review/samples/assess-risk.sh" "$id"
bash "$review/checks/merge-gate.sh" "$id" --policy "$demo/policy/merge-policy.yml"
grep -Fxq "auto-deploy: $category" "$demo/policy/deploy-policy.yml"
bash workshop/escalation/eligible.sh "$id" deployment
cd "$root"
if ! node workshop/deploy/release.mjs ticket "$(tracker path "$id")" "$(bash workshop/escalation/limit.sh deploy)"; then
  printf '%s\n' 'What happened: Release verification failed.' 'What was tried: Preview and production checks.' 'Decision needed: Inspect the browser evidence.' |
    bash workshop/escalation/escalate.sh "$id" ready-for-deploy deployment
  exit 1
fi
tracker comment "$id" deployment <<< "Verified $head. See production-smoke.png."
tracker set-labels "$id" "type:feature" "size:medium"
tracker close "$id"
echo "Verified $head in $FACTORY_STATE/production"
