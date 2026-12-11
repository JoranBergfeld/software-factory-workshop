#!/usr/bin/env bash
# Tests the demo environment of the instructor demonstration's last part: connecting
# Azure to the demo repository (connect-azure.sh), the prepared fault (trigger-fault.sh),
# the labels, the Deploy and Operate workflows, and the README's script, rehearsal
# checklist, reset steps and placement notes.
# Run from anywhere: bash workshop/demo/tests/environment-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls GitHub or Azure. connect-azure.sh runs against stand-ins for az and gh
# that log every call. trigger-fault.sh runs against the az stand-in of the Azure
# Operate walkthrough and the curl stand-in of the Operate lab.
# WORKSHOP_SHELL=pwsh runs the PowerShell versions of the scripts (workshop/test-helpers.sh).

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

has() {
  printf '%s\n' "$2" | grep -q -F -- "$3" || fail "$1: expected '$3' in: $2"
}
lacks() {
  printf '%s\n' "$2" | grep -q -F -- "$3" && fail "$1: did not expect '$3' in: $2"
}

# ---------------------------------------------------------------------------
# connect-azure.sh

mkdir -p "$work/connect/bin"
cat > "$work/connect/bin/az" <<'EOF'
#!/usr/bin/env bash
# Stand-in for the Azure CLI: logs each call, and answers lookups from $STUB_STATE.
printf 'az' >> "$STUB_STATE/calls"
for arg in "$@"; do printf ' [%s]' "$arg" >> "$STUB_STATE/calls"; done
printf '\n' >> "$STUB_STATE/calls"
for arg in "$@"; do
  case "$arg" in @*) { echo "--- file"; cat "${arg#@}"; echo "--- end"; } >> "$STUB_STATE/calls" ;; esac
done
[ -z "${STUB_SIGNED_OUT:-}" ] || { echo "Please run 'az login'" >&2; exit 1; }
case "$1 ${2:-} ${3:-}" in
  "account show "*)
    case " $* " in *tenantId*) echo 00000000-0000-0000-0000-0000000000aa ;; *) echo 00000000-0000-0000-0000-000000000001 ;; esac ;;
  "group show "*)
    case " $* " in *location*) echo swedencentral ;; *) echo /subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop ;; esac ;;
  "ad app list") cat "$STUB_STATE/app" 2> /dev/null ;;
  "ad app create") echo 11111111-1111-1111-1111-111111111111 | tee "$STUB_STATE/app" ;;
  "ad sp list") cat "$STUB_STATE/sp" 2> /dev/null ;;
  "ad sp create") echo 22222222-2222-2222-2222-222222222222 | tee "$STUB_STATE/sp" ;;
  "ad app federated-credential")
    case "$4" in
      list) cat "$STUB_STATE/federated" 2> /dev/null ;;
      create) echo demo-main > "$STUB_STATE/federated" ;;
    esac ;;
  "role assignment list") grep -F -- "$(printf '%s' "$*" | sed -n 's/.*--role \(.*\) --scope.*/\1/p')" "$STUB_STATE/roles" 2> /dev/null | head -1 ;;
  "role assignment create") printf '%s\n' "$*" | sed -n 's/.*--role \(.*\) --scope.*/\1/p' >> "$STUB_STATE/roles" ;;
  "containerapp revision set-mode" | "containerapp ingress update") ;;
  "resource create "*) echo /subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop/providers/Microsoft.Logic/workflows/la-checkout-dispatch ;;
  "rest --method post") echo 'https://prod-01.swedencentral.logic.azure.com/workflows/abc/triggers/manual/paths/invoke?sig=secret' ;;
  "monitor action-group show") cat "$STUB_STATE/receivers" 2> /dev/null || echo 0 ;;
  "monitor action-group update") echo 1 > "$STUB_STATE/receivers" ;;
  *) echo "az stand-in: unexpected command: $*" >&2; exit 99 ;;
esac
EOF
cat > "$work/connect/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh' >> "$STUB_STATE/calls"
for arg in "$@"; do printf ' [%s]' "$arg" >> "$STUB_STATE/calls"; done
printf '\n' >> "$STUB_STATE/calls"
exit 0
EOF
chmod +x "$work/connect/bin"/*
ws_shim "$work/connect/bin"

export STUB_STATE="$work/connect/state"
mkdir -p "$STUB_STATE"
connect() {
  output=$(PATH="$work/connect/bin:$PATH" DEMO_DISPATCH_TOKEN=github_pat_dispatch ws_run "$demo/connect-azure.sh" "$@" 2>&1)
  code=$?
  calls=$(cat "$STUB_STATE/calls")
}

connect --repo owner/eshop-factory-demo
[ "$code" = 0 ] || fail "connect: exit code $code: $output"
has "connect" "$output" "CONNECTED: owner/eshop-factory-demo"
# The identity the workflows sign in as, with a federated credential for the demo
# repository's main branch: no Azure secret is stored.
has "connect identity" "$calls" "az [ad] [app] [create] [--display-name] [eshop-factory-demo]"
has "connect identity" "$calls" "az [ad] [sp] [create] [--id] [11111111-1111-1111-1111-111111111111]"
has "connect identity" "$calls" '"subject": "repo:owner/eshop-factory-demo:ref:refs/heads/main"'
has "connect identity" "$calls" '"issuer": "https://token.actions.githubusercontent.com"'
# The roles to deploy, change traffic and read telemetry, on the resource group only.
for role in "Container Apps Contributor" AcrPush "Monitoring Reader" "Log Analytics Reader"; do
  has "connect roles" "$calls" "[--role] [$role] [--scope] [/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop]"
done
has "connect roles" "$calls" "[--assignee-object-id] [22222222-2222-2222-2222-222222222222]"
# The Catalog API can split traffic between revisions and answers the probe.
has "connect catalog" "$calls" "az [containerapp] [revision] [set-mode] [--name] [catalog-api]"
has "connect catalog" "$calls" "[--mode] [multiple]"
has "connect catalog" "$calls" "az [containerapp] [ingress] [update] [--name] [catalog-api]"
has "connect catalog" "$calls" "[--type] [external]"
# The alert relay: a Logic App that sends checkout-5xx to the repository, called by the
# checkout alert's action group.
has "connect relay" "$calls" "[--resource-type] [Microsoft.Logic/workflows]"
has "connect relay" "$calls" "https://api.github.com/repos/"
has "connect relay" "$calls" '"event_type": "checkout-5xx"'
has "connect relay" "$calls" '"repository": {'
has "connect relay" "$calls" "az [monitor] [action-group] [update] [--name] [ag-checkout]"
has "connect relay" "$calls" "[logicapp] [github-dispatch] [/subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop/providers/Microsoft.Logic/workflows/la-checkout-dispatch]"
# The repository gets the values the workflows sign in with.
has "connect secrets" "$calls" "gh [secret] [set] [AZURE_CLIENT_ID] [--repo] [owner/eshop-factory-demo] [--body] [11111111-1111-1111-1111-111111111111]"
has "connect secrets" "$calls" "gh [secret] [set] [AZURE_TENANT_ID]"
has "connect secrets" "$calls" "gh [secret] [set] [AZURE_SUBSCRIPTION_ID]"
has "connect secrets" "$calls" "gh [variable] [set] [AZURE_RESOURCE_GROUP] [--repo] [owner/eshop-factory-demo] [--body] [rg-software-factory-workshop]"
lacks "connect output" "$output" "github_pat_dispatch"
lacks "connect output" "$output" "sig=secret"

# A second run finds everything in place and creates nothing again.
: > "$STUB_STATE/calls"
connect --repo owner/eshop-factory-demo
[ "$code" = 0 ] || fail "connect again: exit code $code: $output"
lacks "connect again" "$calls" "[ad] [app] [create]"
lacks "connect again" "$calls" "[ad] [sp] [create]"
lacks "connect again" "$calls" "[federated-credential] [create]"
lacks "connect again" "$calls" "[role] [assignment] [create]"
lacks "connect again" "$calls" "[action-group] [update]"

# Not signed in: nothing is created.
rm -rf "$STUB_STATE"; mkdir -p "$STUB_STATE"
STUB_SIGNED_OUT=1 connect --repo owner/eshop-factory-demo
[ "$code" = 2 ] || fail "connect signed out: exit code $code, expected 2: $output"
has "connect signed out" "$output" "NOT SIGNED IN"

# No dispatch token, or no repository: a usage error.
output=$(PATH="$work/connect/bin:$PATH" DEMO_DISPATCH_TOKEN= ws_run "$demo/connect-azure.sh" --repo owner/eshop-factory-demo 2>&1)
[ $? = 64 ] || fail "connect without a token: not a usage error: $output"
output=$(PATH="$work/connect/bin:$PATH" DEMO_DISPATCH_TOKEN=x ws_run "$demo/connect-azure.sh" 2>&1)
[ $? = 64 ] || fail "connect without a repository: not a usage error: $output"

# ---------------------------------------------------------------------------
# trigger-fault.sh deploys checkout-3, whose own one-product probe passes, then sends
# the two-product checkout request three times. Each answers 500.

mkdir -p "$work/fault/bin" "$work/fault/state"
cp workshop/azure/tests/stubs/az workshop/operate/mitigation/tests/stubs/curl "$work/fault/bin/"
chmod +x "$work/fault/bin"/*
ws_shim "$work/fault/bin"
export STUB_STATE="$work/fault/state"
printf 'ordering-api--checkout-2 2026-12-11T08:00:00Z\n' > "$STUB_STATE/revisions"
echo 'ordering-api--checkout-2 100' > "$STUB_STATE/traffic"
echo checkout-2 > "$STUB_STATE/served-revision"
output=$(PATH="$work/fault/bin:$PATH" ws_run "$demo/trigger-fault.sh" 2>&1)
code=$?
[ "$code" = 0 ] || fail "fault: exit code $code: $output"
has "fault" "$output" "DEPLOYED: ordering-api--checkout-3 takes 100% of traffic"
[ "$(printf '%s\n' "$output" | grep -c '^FAIL: POST /api/orders/draft answered 500')" = 3 ] ||
  fail "fault: expected three failed checkout requests: $output"
has "fault" "$output" "FAULT: checkout-3 serves ordering-api, and 3 of 3 checkout requests answered 500."

# When checkout-3 does not fail, the fault is not triggered.
printf 'ordering-api--checkout-2 2026-12-11T08:00:00Z\n' > "$STUB_STATE/revisions"
echo 'ordering-api--checkout-2 100' > "$STUB_STATE/traffic"
cat > "$work/fault/bin/curl" <<'EOF'
#!/usr/bin/env bash
format=""
while [ $# -gt 0 ]; do case "$1" in --write-out) format=$2; shift 2 ;; --data | --output | --max-time | -X | -H) shift 2 ;; *) shift ;; esac; done
printf '{"orderItems":[],"total":10,"revision":"checkout-3"}'
[ -n "$format" ] && printf '%b' "${format//%\{http_code\}/200}"
exit 0
EOF
output=$(PATH="$work/fault/bin:$PATH" ws_run "$demo/trigger-fault.sh" 2>&1)
[ $? = 1 ] || fail "fault without failures: expected exit code 1: $output"
has "fault without failures" "$output" "NOT TRIGGERED: 0 of 3"

# ---------------------------------------------------------------------------
# labels.sh creates the labels Deploy and Operate set, as well as Intake's.

mkdir -p "$work/labels/bin"
cat > "$work/labels/bin/gh" <<'EOF'
#!/usr/bin/env bash
printf 'gh' >> "$FAKE_GH_LOG"
for arg in "$@"; do printf ' [%s]' "$arg" >> "$FAKE_GH_LOG"; done
printf '\n' >> "$FAKE_GH_LOG"
EOF
chmod +x "$work/labels/bin/gh"
ws_shim "$work/labels/bin"
export FAKE_GH_LOG="$work/labels/gh.log"
: > "$FAKE_GH_LOG"
PATH="$work/labels/bin:$PATH" ws_run "$demo/labels.sh" > /dev/null 2>&1 || fail "labels: labels.sh failed"
for label in ready-for-deploy incident ready-for-investigation rollback-proposed rollback-approved rolled-back recovered follow-up-filed; do
  grep -q -F "gh [label] [create] [$label]" "$FAKE_GH_LOG" || fail "labels: no label created named $label"
done

# ---------------------------------------------------------------------------
# The Deploy and Operate workflows.

lint=$(ws_run "$demo/workflow-lint.sh" "$demo"/workflows/*.yml 2>&1) || fail "lint: the demo workflows fail the lint: $lint"
deploy_workflow=$(tr -d '\r' < "$demo/workflows/deploy-rollout.yml" 2> /dev/null)
has "deploy workflow" "$deploy_workflow" "if: github.event.label.name == 'ready-for-deploy'"
has "deploy workflow" "$deploy_workflow" "run: bash workshop/demo/run-activity.sh mirror deployment \"\$ISSUE\""
has "deploy workflow" "$deploy_workflow" "run: bash workshop/demo/run-activity.sh apply deployment \"\$ISSUE\""
has "deploy workflow" "$deploy_workflow" "uses: azure/login@"
has "deploy workflow" "$deploy_workflow" "id-token: write"
has "deploy workflow" "$deploy_workflow" "persist-credentials: false"
operate_workflow=$(tr -d '\r' < "$demo/workflows/operate-incident.yml" 2> /dev/null)
has "operate workflow" "$operate_workflow" "repository_dispatch:"
has "operate workflow" "$operate_workflow" "types: [checkout-5xx]"
has "operate workflow" "$operate_workflow" "uses: azure/login@"
has "operate workflow" "$operate_workflow" "persist-credentials: false"
# The steps run in the order find, diagnose, fix, prevent, and the agent never holds the
# token that changes GitHub.
steps=$(printf '%s\n' "$operate_workflow" | sed -n 's/^ *run: bash workshop\/demo\/run-operate.sh //p' | paste -s -d '|' -)
[ "$steps" = "open|agent investigate|apply investigate|agent mitigate|apply mitigate|agent hand-off|apply hand-off" ] ||
  fail "operate workflow: the steps are not in the order open, investigate, mitigate, hand-off: $steps"
agent_steps=$(printf '%s\n' "$operate_workflow" | awk '/^      - name:/ { if (block ~ /run-operate.sh agent/) printf "%s", block; block = "" } { block = block $0 "\n" } END { if (block ~ /run-operate.sh agent/) printf "%s", block }')
lacks "operate agent steps" "$agent_steps" "GH_TOKEN"

# ---------------------------------------------------------------------------
# The README has the whole script, the rehearsal checklist, the reset steps and the
# placement notes.

readme=$(tr -d '\r' < "$demo/README.md")
for heading in '## Script' '## Rehearsal checklist' '## Reset between deliveries' '## Placing the demonstration' '## Runs'; do
  printf '%s\n' "$readme" | grep -q -x -F "$heading" || fail "README: no section '$heading'"
done
script=$(printf '%s\n' "$readme" | awk '$0 == "## Script" { inside = 1; next } /^## / { inside = 0 } inside')
numbers=$(printf '%s\n' "$script" | sed -n -E 's/^([0-9]+)\. .*/\1/p' | paste -s -d ' ' -)
expected=$(seq 1 "$(printf '%s\n' "$numbers" | wc -w)" | paste -s -d ' ' -)
[ "$numbers" = "$expected" ] || fail "README: the script's steps are not numbered 1 to n: $numbers"
for text in 'gh issue create' 'ready-for-deploy' 'Deploy: rollout' 'trigger-fault.sh' 'Operate: incident' 'Intake: triage' 'needs-triage'; do
  printf '%s\n' "$script" | grep -q -F -- "$text" || fail "README: the script does not mention $text"
done
# The second Intake run is the script's last step.
last=$(printf '%s\n' "$script" | awk '/^[0-9]+\. / { step = "" } /^[0-9]+\. / || step != "" { step = step $0 "\n" } END { printf "%s", step }')
printf '%s\n' "$last" | grep -q -F 'Intake: triage' || fail "README: the script does not end with Intake on the prevention issue: $last"
# Setup installs the agent the Operate workflow runs.
printf '%s\n' "$readme" | grep -q -F 'cp workshop/operate/samples/incident-response.agent.md .github/agents/incident-response.agent.md' ||
  fail "README: Setup does not install the incident-response agent"
reset=$(printf '%s\n' "$readme" | awk '$0 == "## Reset between deliveries" { inside = 1; next } /^## / { inside = 0 } inside')
for text in 'checkout-revision.sh deploy checkout-2' 'deploy-revision.sh rollback' 'demo-start' 'gh issue delete'; do
  printf '%s\n' "$reset" | grep -q -F -- "$text" || fail "README: the reset steps do not use $text"
done
runs=$(printf '%s\n' "$readme" | awk '$0 == "## Runs" { inside = 1; next } /^## / { inside = 0 } inside')
printf '%s\n' "$runs" | grep -q -F 'No run has been made' || fail "README: the Runs section does not say whether a run was made"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "demo environment tests passed"
