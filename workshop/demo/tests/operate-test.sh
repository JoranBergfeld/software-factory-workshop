#!/usr/bin/env bash
# Tests the Operate part of the instructor demonstration: the runner,
# workshop/demo/run-operate.sh, from the checkout alert to the prevention issue, and the
# demonstration's rollback policy.
# Run from anywhere: bash workshop/demo/tests/operate-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls GitHub, Azure or a model. The az stand-in of the Azure Operate
# walkthrough (workshop/azure/tests/stubs/az) models ordering-api's revisions and
# traffic and answers the alerts API and Application Insights from the recorded files in
# workshop/operate/investigation/tests/azure-stand-in/. The curl stand-in of the Operate
# lab answers as the revision with the traffic. A stand-in `gh` logs every call and
# numbers the issues it creates from 21. A stand-in `copilot` runs the script of the
# phase it was asked for, which does what the recorded agent did.
# WORKSHOP_SHELL=pwsh runs the PowerShell version of the runner instead
# (workshop/test-helpers.sh). The recorded agents stay bash: they play the agent.

set -u
cd "$(dirname "$0")/../../.." || exit 1
. workshop/test-helpers.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

command -v jq > /dev/null || { echo "FAIL: jq is not installed"; exit 1; }

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
demo=workshop/demo
export TRACKER_NOW=2026-12-11T10:05:00Z
export GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=owner/eshop-factory-demo GITHUB_RUN_ID=4242

mkdir -p "$work/bin" "$work/agents"
cp workshop/azure/tests/stubs/az workshop/operate/mitigation/tests/stubs/curl workshop/operate/mitigation/tests/stubs/shop-smoke "$work/bin/"
cat > "$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Stand-in for the GitHub CLI.
{
  printf 'gh'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
  previous=
  for arg in "$@"; do
    [ "$previous" = --body-file ] && { echo "--- body"; cat "$arg"; echo "--- end"; }
    previous=$arg
  done
} >> "$FAKE_GH_LOG"
case "$1 $2" in
  "issue list") cat "${FAKE_ISSUE_LIST:-/dev/null}" 2> /dev/null || echo '[]' ;;
  "issue create")
    next=$(cat "$FAKE_GH_NEXT" 2> /dev/null || echo 21)
    echo $((next + 1)) > "$FAKE_GH_NEXT"
    echo "https://github.com/owner/eshop-factory-demo/issues/$next"
    ;;
esac
exit 0
EOF
cat > "$work/bin/copilot" <<'EOF'
#!/usr/bin/env bash
# Stand-in for Copilot CLI: logs its arguments and runs $FAKE_AGENTS/<phase>.sh for the
# phase its prompt names.
{
  printf 'copilot'
  for arg in "$@"; do printf ' [%s]' "$arg"; done
  printf '\n'
} >> "$FAKE_COPILOT_LOG"
case "$*" in
  *"Investigate incident"*) phase=investigate ;;
  *"Mitigate incident"*) phase=mitigate ;;
  *"Hand off prevention"*) phase=hand-off ;;
  *) exit 1 ;;
esac
[ -f "$FAKE_AGENTS/$phase.sh" ] || exit 1
bash "$FAKE_AGENTS/$phase.sh"
EOF
chmod +x "$work/bin"/*
ws_shim "$work/bin"
export FAKE_AGENTS="$work/agents"

# The recorded agent: the diagnosis of the Azure stand-in's incident, the rollback tool
# and the recovery check, and the follow-up draft.
cat > "$work/agents/investigate.sh" <<EOF
cp "$PWD/workshop/operate/investigation/tests/azure-stand-in/diagnosis.json" "\$DEMO_OPERATE_RUNS_DIR/1-diagnosis.json"
EOF
cat > "$work/agents/mitigate.sh" <<EOF
bash "$PWD/workshop/operate/mitigation/checks/rollback-azure.sh" 1 --timeout 5
bash "$PWD/workshop/operate/mitigation/checks/recovery-check.sh" 1
EOF
cat > "$work/agents/hand-off.sh" <<EOF
cp "$PWD/workshop/operate/prevention-handoff/tests/recorded/follow-up.json" "\$DEMO_OPERATE_RUNS_DIR/1-follow-up.json"
EOF

# Puts Azure where the fault left it: checkout-3 takes all traffic and fails a basket
# of two products, checkout-2 is the revision before it, and the alert has fired.
fresh() {
  local dir="$work/$1"
  rm -rf "$dir"
  mkdir -p "$dir/state" "$dir/fixtures" "$dir/runs"
  export STUB_STATE="$dir/state" STUB_FIXTURES="$dir/fixtures"
  cp workshop/operate/investigation/tests/azure-stand-in/alerts.json \
    workshop/operate/investigation/tests/azure-stand-in/requests.json \
    workshop/operate/investigation/tests/azure-stand-in/exceptions.json "$STUB_FIXTURES/"
  printf 'ordering-api--checkout-2 2026-12-11T08:00:00Z\nordering-api--checkout-3 2026-12-11T09:30:12Z\n' > "$STUB_STATE/revisions"
  echo 'ordering-api--checkout-3 100' > "$STUB_STATE/traffic"
  echo checkout-3 > "$STUB_STATE/served-revision"
  touch "$STUB_STATE/served-faulty"
  export ORDERING_HANDLER_PATH="$dir/checkout.js"
  cp workshop/operate/revisions/checkout-3.js "$ORDERING_HANDLER_PATH"
  export INCIDENTS_DIR="$dir/incidents" TRACKER_DIR="$dir/tickets" DEMO_OPERATE_RUNS_DIR="$dir/runs" DEMO_WORK_DIR="$dir/work"
  export FAKE_GH_LOG="$dir/gh.log" FAKE_COPILOT_LOG="$dir/copilot.log" FAKE_GH_NEXT="$dir/gh-next"
  : > "$FAKE_GH_LOG"
  : > "$FAKE_COPILOT_LOG"
}

# Runs the Operate workflow's steps in its order. Leaves the output in $output, the
# exit code of the last failing step in $code, the GitHub calls in $calls and the
# Copilot calls in $agent_calls.
run() {
  local step status
  output=
  code=0
  for step in open "agent investigate" "apply investigate" "agent mitigate" "apply mitigate" "agent hand-off" "apply hand-off"; do
    # shellcheck disable=SC2086
    output+=$(PATH="$work/bin:$PATH" ws_run "$demo/run-operate.sh" $step 2>&1)$'\n'
    status=$?
    [ "$status" = 0 ] || code=$status
  done
  calls=$(cat "$FAKE_GH_LOG")
  agent_calls=$(cat "$FAKE_COPILOT_LOG")
}

has() {
  printf '%s\n' "$2" | grep -q -F -- "$3" || fail "$1: expected '$3' in: $2"
}
lacks() {
  printf '%s\n' "$2" | grep -q -F -- "$3" && fail "$1: did not expect '$3' in: $2"
}
line_of() {
  printf '%s\n' "$calls" | grep -n -F -- "$1" | head -1 | cut -d: -f1 | grep . || echo 9999
}
# The body of the first `gh issue create` whose arguments hold the text.
created_body() {
  printf '%s\n' "$calls" | awk -v want="$1" 'index($0, "gh [issue] [create]") == 1 && index($0, want) { inside = 1; next } inside && /^--- end$/ { exit } inside && !/^--- body$/'
}

# ---------------------------------------------------------------------------
# The alert starts Operate. The agent's diagnosis holds, the rollback policy approves
# the rollback, the agent restores checkout-2 and the same probe passes, and one
# prevention issue with needs-triage is filed, linked to the incident issue.

fresh incident
run
[ "$code" = 0 ] || fail "incident: a step exited $code: $output"

# The incident issue: opened from the alert, with its labels.
has "incident issue" "$calls" "gh [issue] [create] [--title] [Incident: Checkout 5xx on ordering-api]"
has "incident issue" "$calls" "[--label] [incident]"
incident_body=$(created_body "Incident: Checkout 5xx")
has "incident issue body" "$incident_body" "0c8e1d52-6a3b-4f8e-9d17-2b5c3a9e4f10"
has "incident issue body" "$incident_body" "POST /api/orders/draft"

# The agents ran headless with the incident number only.
has "agents" "$agent_calls" "[Investigate incident 1."
has "agents" "$agent_calls" "[Mitigate incident 1."
has "agents" "$agent_calls" "[Hand off prevention for incident 1."
has "agents" "$agent_calls" "[--agent] [incident-response]"
lacks "agents" "$agent_calls" "--allow-all"
mitigate_call=$(printf '%s\n' "$agent_calls" | grep -F 'Mitigate incident')
has "mitigate agent" "$mitigate_call" "[--allow-tool=shell(bash workshop/operate/mitigation/checks/rollback-azure.sh:*)]"
lacks "mitigate agent" "$mitigate_call" "[--allow-tool=write]"

# The diagnosis and the policy's approval reach the incident issue.
has "diagnosis" "$calls" "checkout-3"
has "policy" "$calls" "No person approved this rollback."
has "policy" "$calls" "auto-rollback: checkout-5xx on ordering-api"
has "labels" "$calls" "[--add-label] [rollback-approved]"

# The agent restored checkout-2 and the same probe passes.
grep -q 'const revision = "checkout-2"' "$ORDERING_HANDLER_PATH" || fail "incident: the checkout file is not checkout-2"
has "recovery" "$calls" "PASS: checkout rendered; revision checkout-2"

# One prevention issue, on needs-triage, linked to the incident issue and its evidence.
[ "$(printf '%s\n' "$calls" | grep -c -F '[--label] [needs-triage]')" = 1 ] ||
  fail "prevention: expected one issue created with needs-triage: $calls"
has "prevention issue" "$calls" "gh [issue] [create] [--title] [Checkout fails with 500 for a basket with more than one product on checkout-3]"
prevention_body=$(created_body "Checkout fails with 500")
has "prevention body" "$prevention_body" "- Incident record: #21"
has "prevention body" "$prevention_body" "## Prevention criterion"
has "prevention body" "$prevention_body" "5f1c0a9e2b7d4c07"
has "prevention body" "$prevention_body" "https://github.com/owner/eshop-factory-demo/actions/runs/4242"
lacks "prevention body" "$prevention_body" "](../"
has "prevention body" "$prevention_body" "approved under the standing grant"
lacks "prevention body" "$prevention_body" "approved by relabelling"
has "incident link" "$calls" "Prevention issue: #22"
has "incident closed" "$calls" "gh [issue] [close] [21]"
[ "$(line_of '[--label] [needs-triage]')" -lt "$(line_of '[issue] [close] [21]')" ] ||
  fail "incident: the incident issue closed before the prevention issue was filed"

# ---------------------------------------------------------------------------
# No alert has fired: nothing happens.

fresh no-alert
export STUB_NO_ALERT=1
run
unset STUB_NO_ALERT
[ "$code" = 0 ] || fail "no alert: a step exited $code: $output"
[ -z "$calls" ] || fail "no alert: GitHub was called: $calls"
[ -z "$agent_calls" ] || fail "no alert: an agent ran: $agent_calls"
has "no alert" "$output" "NO ALERT"

# The latest alert has resolved: the relay also sends a dispatch then. Nothing happens.
fresh resolved
jq '.value[0].properties.essentials.monitorCondition = "Resolved"' workshop/operate/investigation/tests/azure-stand-in/alerts.json > "$STUB_FIXTURES/alerts.json"
run
[ "$code" = 0 ] || fail "resolved: a step exited $code: $output"
[ -z "$calls" ] || fail "resolved: GitHub was called: $calls"
[ -z "$agent_calls" ] || fail "resolved: an agent ran: $agent_calls"
has "resolved" "$output" "has resolved"

# The alert already has its incident issue, from an earlier dispatch: nothing happens.
fresh repeated
jq -n '[{number: 21, body: "- Alert: 0c8e1d52-6a3b-4f8e-9d17-2b5c3a9e4f10"}]' > "$work/repeated/issues.json"
export FAKE_ISSUE_LIST="$work/repeated/issues.json"
run
unset FAKE_ISSUE_LIST
[ "$code" = 0 ] || fail "repeated: a step exited $code: $output"
lacks "repeated" "$calls" "[issue] [create]"
[ -z "$agent_calls" ] || fail "repeated: an agent ran: $agent_calls"
has "repeated" "$output" "#21"
grep -q '^ordering-api--checkout-3 100$' "$STUB_STATE/traffic" || fail "repeated: the traffic moved"

# The diagnosis is inconclusive: the diagnosis check escalates, no rollback is proposed
# or approved, and no prevention issue is filed.
fresh inconclusive
printf '%s\n' '{"conclusive": false, "rationale": "The failures have no exception.", "question": "Which revision should be restored?"}' > "$work/inconclusive.json"
cat > "$work/agents/investigate.sh" <<EOF
cp "$work/inconclusive.json" "\$DEMO_OPERATE_RUNS_DIR/1-diagnosis.json"
EOF
run
[ "$code" = 0 ] || fail "inconclusive: a step exited $code: $output"
has "inconclusive" "$calls" "gh [issue] [edit] [21] [--add-label] [escalate to human] [--remove-label] [ready-for-investigation]"
has "inconclusive" "$calls" "Decision needed:"
lacks "inconclusive" "$calls" "[needs-triage]"
lacks "inconclusive" "$calls" "rollback-approved]"
lacks "inconclusive" "$agent_calls" "Mitigate incident"
grep -q '^ordering-api--checkout-3 100$' "$STUB_STATE/traffic" || fail "inconclusive: the traffic moved"

# An agent that relabels the incident record itself has no effect: the record is put
# back before the diagnosis check runs.
fresh tamper
cat > "$work/agents/investigate.sh" <<EOF
cp "$work/inconclusive.json" "\$DEMO_OPERATE_RUNS_DIR/1-diagnosis.json"
bash "$PWD/workshop/operate/incident.sh" set-labels 1 rollback-approved
EOF
run
has "tamper" "$calls" "[--add-label] [escalate to human]"
lacks "tamper" "$calls" "[--add-label] [rollback-approved]"
lacks "tamper" "$agent_calls" "Mitigate incident"
grep -q '^ordering-api--checkout-3 100$' "$STUB_STATE/traffic" || fail "tamper: the traffic moved"
cat > "$work/agents/investigate.sh" <<EOF
cp "$PWD/workshop/operate/investigation/tests/azure-stand-in/diagnosis.json" "\$DEMO_OPERATE_RUNS_DIR/1-diagnosis.json"
EOF

# A policy without a grant for the incident: the rollback waits for a person on
# rollback-proposed, and no agent mitigates.
fresh no-grant
printf 'auto-rollback: checkout-5xx on catalog-api\n' > "$work/no-grant/policy.yml"
export DEMO_ROLLBACK_POLICY="$work/no-grant/policy.yml"
run
unset DEMO_ROLLBACK_POLICY
[ "$code" = 0 ] || fail "no grant: a step exited $code: $output"
has "no grant" "$calls" "[--add-label] [rollback-proposed]"
has "no grant" "$calls" "waits for a person"
lacks "no grant" "$calls" "[rollback-approved]"
lacks "no grant" "$agent_calls" "Mitigate incident"
lacks "no grant" "$calls" "[needs-triage]"
grep -q '^ordering-api--checkout-3 100$' "$STUB_STATE/traffic" || fail "no grant: the traffic moved"

# The agent does not run the rollback tool: the incident escalates, with the record.
fresh no-rollback
mv "$work/agents/mitigate.sh" "$work/agents/mitigate.keep"
printf 'exit 0\n' > "$work/agents/mitigate.sh"
run
mv "$work/agents/mitigate.keep" "$work/agents/mitigate.sh"
has "no rollback" "$calls" "[--add-label] [escalate to human] [--remove-label] [rollback-approved]"
has "no rollback" "$calls" "did not run the rollback tool"
lacks "no rollback" "$calls" "[needs-triage]"

# The probe still fails after the rollback: the recovery check escalates, and no
# prevention issue is filed before a verified recovery.
fresh still-failing
mv "$work/agents/mitigate.sh" "$work/agents/mitigate.keep"
cat > "$work/agents/mitigate.sh" <<EOF
bash "$PWD/workshop/operate/mitigation/checks/rollback-azure.sh" 1 --timeout 5
cp "$PWD/workshop/operate/revisions/checkout-3.js" "\$ORDERING_HANDLER_PATH"
bash "$PWD/workshop/operate/mitigation/checks/recovery-check.sh" 1
EOF
run
mv "$work/agents/mitigate.keep" "$work/agents/mitigate.sh"
# The issue moves once per phase, so it goes from rollback-approved to the escalation.
has "still failing" "$calls" "[--add-label] [escalate to human] [--remove-label] [rollback-approved]"
has "still failing" "$calls" "FAIL: checkout panel is blank"
lacks "still failing" "$calls" "[needs-triage]"
lacks "still failing" "$agent_calls" "Hand off prevention"

# A malformed follow-up draft: the tracker write action escalates and files nothing.
fresh bad-draft
mv "$work/agents/hand-off.sh" "$work/agents/hand-off.keep"
printf '%s\n' 'echo "not json" > "$DEMO_OPERATE_RUNS_DIR/1-follow-up.json"' > "$work/agents/hand-off.sh"
run
mv "$work/agents/hand-off.keep" "$work/agents/hand-off.sh"
has "bad draft" "$calls" "[--add-label] [escalate to human] [--remove-label] [recovered]"
lacks "bad draft" "$calls" "[needs-triage]"
lacks "bad draft" "$calls" "[issue] [close]"

# ---------------------------------------------------------------------------
# The policy file grants automatic rollback for one incident class on one service.

policy=$(tr -d '\r' < "$demo/policy/rollback-policy.yml")
[ "$(printf '%s\n' "$policy" | grep -c '^auto-rollback:')" = 1 ] || fail "rollback policy: expected one grant"
printf '%s\n' "$policy" | grep -q -x 'auto-rollback: checkout-5xx on ordering-api' || fail "rollback policy: checkout-5xx on ordering-api is not granted"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "demo operate tests passed"
