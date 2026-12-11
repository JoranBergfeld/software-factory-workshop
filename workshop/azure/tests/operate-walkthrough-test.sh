#!/usr/bin/env bash
# Tests the Azure part of the Operate walkthrough (workshop/operate/README.md, section
# Optional) through its commands: the checkout revisions, the preventive monitor, and
# one incident from the 5xx alert to the prevention ticket.
# Run from anywhere: bash workshop/azure/tests/operate-walkthrough-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions of the scripts instead (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The tests need no Azure subscription, .NET or Docker. Stand-ins for az (stubs/az),
# dotnet and curl come first on the PATH. The az stand-in models ordering-api's
# revisions and traffic; the curl stand-in from the Operate lab answers as the
# revision that takes the traffic, and checkout-3 fails a basket of two products.

set -u
cd "$(dirname "$0")/../../.." || exit 1
. workshop/test-helpers.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cp workshop/azure/tests/stubs/az workshop/operate/mitigation/tests/stubs/curl "$work/bin/"
cat > "$work/bin/dotnet" <<'STUB'
#!/usr/bin/env bash
# Records each publish with the revision the handler file held at that moment.
revision=$(sed -n -E 's/.*Revision \{ get; init; \} = "([^"]+)";.*/\1/p' "$ORDERING_HANDLER_PATH")
echo "dotnet $* handler=$revision" >> "$STUB_STATE/calls"
[ -z "${STUB_PUBLISH_FAILS:-}" ] || exit 1
STUB
chmod +x "$work/bin"/*
# pwsh on Windows does not run an extensionless stand-in: copy the PowerShell runner beside each one.
for stub in "$work/bin"/*; do case $stub in *.ps1) ;; *) cp workshop/azure/tests/stubs/stand-in.ps1 "$stub.ps1" ;; esac; done
export PATH="$work/bin:$PATH"
export STUB_STATE="$work/state"
export STUB_FIXTURES="$work/fixtures"
export TRACKER_NOW=2026-12-11T10:05:00Z
export ORDERING_HANDLER_PATH="$work/CreateOrderDraftCommandHandler.cs"
revision=workshop/azure/checkout-revision.sh

reset() {
  rm -rf "$STUB_STATE" "$work/incidents" "$work/tracker" "$work/runs"
  mkdir -p "$STUB_STATE" "$work/runs"
  echo 'original handler' > "$ORDERING_HANDLER_PATH"
  export INCIDENTS_DIR="$work/incidents" TRACKER_DIR="$work/tracker"
}
run() {
  output=$("$@" 2>&1)
  code=$?
}
expect_code() {
  [ "$code" = "$1" ] || fail "$2: exit code $code, expected $1. Output: $output"
}
expect_line() {
  printf '%s\n' "$output" | grep -q -E "$1" || fail "$2: no line matching '$1'. Output: $output"
}
expect_call() {
  grep -q -E -- "$1" "$STUB_STATE/calls" 2> /dev/null || fail "$2: no command matching '$1'. Commands: $(cat "$STUB_STATE/calls" 2> /dev/null)"
}

# --- checkout-revision.sh build ---

# An image of each revision goes to the registry ordering-api's image comes from,
# tagged with the revision, built from that revision's handler. The handler is put back.
reset
run ws_run "$revision" build checkout-3
expect_code 0 "build checkout-3"
expect_line '^BUILT: acrworkshop\.azurecr\.io/ordering-api:checkout-3$' "build checkout-3"
expect_call 'acr login .*--name acrworkshop' "build signs in to the registry"
expect_call '^dotnet publish src/Ordering\.API/Ordering\.API\.csproj .*-t:PublishContainer .*-p:ContainerRegistry=acrworkshop\.azurecr\.io .*-p:ContainerRepository=ordering-api .*-p:ContainerImageTag=checkout-3 .*handler=checkout-3$' "build publishes the checkout-3 handler"
[ "$(cat "$ORDERING_HANDLER_PATH")" = 'original handler' ] || fail "build checkout-3: the handler was not put back"
grep -q 'containerapp update' "$STUB_STATE/calls" && fail "build checkout-3: it created a revision"

# A failed publish still puts the handler back.
reset
STUB_PUBLISH_FAILS=1 run ws_run "$revision" build checkout-2
expect_code 1 "failed build"
expect_line '^NOT BUILT' "failed build"
[ "$(cat "$ORDERING_HANDLER_PATH")" = 'original handler' ] || fail "failed build: the handler was not put back"

run ws_run "$revision" build checkout-9
expect_code 64 "build of a revision the checkpoint does not have"

# --- checkout-revision.sh deploy ---

# The first deploy creates the Container Apps revision from the image and gives it all traffic.
reset
run ws_run "$revision" deploy checkout-2 --timeout 5
expect_code 0 "deploy checkout-2"
expect_line '^DEPLOYED: ordering-api--checkout-2 takes 100% of traffic' "deploy checkout-2"
expect_call 'containerapp update .*--name ordering-api .*--image acrworkshop\.azurecr\.io/ordering-api:checkout-2 .*--revision-suffix checkout-2' "deploy creates the revision"
expect_call 'containerapp update .*--set-env-vars OTEL_RESOURCE_ATTRIBUTES=service\.version=checkout-2' "deploy tags the revision's telemetry"
expect_call 'containerapp update .*--remove-env-vars OTEL_EXPORTER_OTLP_ENDPOINT' "deploy sends telemetry to the managed agent"
expect_call 'ingress traffic set .*--revision-weight ordering-api--checkout-2=100 latest=0' "deploy moves all traffic"

# Deploying the faulty revision moves every other revision to 0. Its deploy passes:
# the one-product request answers 200.
run ws_run "$revision" deploy checkout-3 --timeout 5
expect_code 0 "deploy checkout-3"
expect_call 'ingress traffic set .*ordering-api--checkout-3=100 ordering-api--checkout-2=0' "deploy checkout-3 takes the traffic from checkout-2"

# The walkthrough's probe, two products, gets a 5xx from it.
ORDERING_API_URL=https://ordering-api.example.swedencentral.azurecontainerapps.io run ws_run workshop/operate/mitigation/checks/checkout-probe.sh
expect_code 1 "two-product probe on checkout-3"
expect_line '^FAIL: POST /api/orders/draft answered 500' "two-product probe on checkout-3"

# A second deploy of an existing revision activates it instead of creating it again.
: > "$STUB_STATE/calls"
run ws_run "$revision" deploy checkout-2 --timeout 5
expect_code 0 "deploy an existing revision"
expect_call 'containerapp revision activate .*--revision ordering-api--checkout-2' "deploy an existing revision"
grep -q 'containerapp update' "$STUB_STATE/calls" && fail "deploy an existing revision: it created the revision again"

# An image that was never built: the revision cannot be created.
reset
STUB_UPDATE_FAILS=1 run ws_run "$revision" deploy checkout-3 --timeout 5
expect_code 1 "deploy without an image"
expect_line '^NOT DEPLOYED' "deploy without an image"

# --- one incident, from the 5xx alert to the prevention ticket ---

reset
mkdir -p "$STUB_FIXTURES"
cp workshop/operate/investigation/tests/azure-stand-in/*.json "$STUB_FIXTURES/"
incident() { ws_run workshop/operate/incident.sh "$@"; }
export ORDERING_API_URL=https://ordering-api.example.swedencentral.azurecontainerapps.io
folder="$work/runs/azure-checkout-5xx"

# Provisioning left checkout-2 with the traffic. The walkthrough deploys checkout-3.
run ws_run "$revision" deploy checkout-2 --timeout 5
run ws_run "$revision" deploy checkout-3 --timeout 5
expect_code 0 "walkthrough: deploy checkout-3"

# The probe fails, again and again.
for attempt in 1 2 3; do
  run ws_run workshop/operate/mitigation/checks/checkout-probe.sh
  expect_code 1 "walkthrough: probe $attempt on checkout-3"
done

# The alert arrives and opens the incident.
run ws_run workshop/operate/investigation/checks/read-live-telemetry.sh "$folder" alert
expect_code 0 "walkthrough: read the alert"
number=$(incident open "$folder")
[ "$(incident labels "$number")" = ready-for-investigation ] || fail "walkthrough: the incident is not ready for investigation"

# The agent reads the live telemetry and writes its diagnosis; here, a recorded one.
run ws_run workshop/operate/investigation/checks/read-live-telemetry.sh "$folder" requests --failed
expect_line '  checkout-3  POST /api/orders/draft  500  ' "walkthrough: the failing requests and their revision"
run ws_run workshop/operate/investigation/checks/read-live-telemetry.sh "$folder" exceptions
expect_line '  checkout-3  System\.NotImplementedException  ' "walkthrough: the exceptions and their revision"
run ws_run workshop/operate/investigation/checks/diagnosis-check.sh "$number" "$STUB_FIXTURES/diagnosis.json"
expect_line "^incident $number: ready-for-investigation -> rollback-proposed \\(restore checkout-2 on ordering-api\\)$" "walkthrough: diagnosis"

# A person approves. The Azure rollback tool moves the traffic back.
incident set-labels "$number" rollback-approved
run ws_run workshop/operate/mitigation/checks/rollback-azure.sh "$number" --timeout 5
expect_line "^incident $number: rollback-approved -> rolled-back \\(checkout-2 on ordering-api\\)$" "walkthrough: rollback"

# The same probe passes, through the unchanged recovery check.
run ws_run workshop/operate/mitigation/checks/recovery-check.sh "$number"
expect_line "^incident $number: rolled-back -> recovered$" "walkthrough: recovery"
expect_line '^PASS: POST /api/orders/draft answered 200 .*"revision":"checkout-2"' "walkthrough: recovery"

# The prevention ticket is filed in the tracker, on needs-triage, by the unchanged tracker write action.
run ws_run workshop/operate/prevention-handoff/checks/file-follow-up.sh "$number" workshop/operate/prevention-handoff/tests/recorded/follow-up.json
expect_line "^incident $number: recovered -> follow-up-filed \\(ticket [0-9]+ on needs-triage\\)$" "walkthrough: prevention ticket"
ticket=$(printf '%s\n' "$output" | sed -n -E 's/.*\(ticket ([0-9]+) on needs-triage\)$/\1/p')
[ -n "$ticket" ] && ws_run workshop/tracker/tracker.sh labels "$ticket" | grep -q -x needs-triage ||
  fail "walkthrough: the tracker has no ticket $ticket on needs-triage"
unset ORDERING_API_URL

# --- preventive-monitor.sh ---

# The monitor sends the prevention criterion's request, the Operate probe's basket of
# two products, to the checkout endpoint every five minutes, and alerts when it fails.
reset
run ws_run workshop/azure/preventive-monitor.sh
expect_code 0 "preventive monitor"
expect_line '^MONITOR: checkout-probe sends the checkout probe to https://ordering-api\.example\.swedencentral\.azurecontainerapps\.io/api/orders/draft every 5 minutes; checkout-probe-failed alerts ag-checkout$' "preventive monitor"
expect_call 'monitor app-insights web-test create .*--name checkout-probe .*--resource-group rg-software-factory-workshop .*--web-test-kind standard' "the monitor is a standard availability test"
expect_call 'web-test create .*--http-verb POST .*--request-url https://ordering-api\.example\.swedencentral\.azurecontainerapps\.io/api/orders/draft\?api-version=1\.0' "the monitor asks the checkout endpoint"
expect_call 'web-test create .*--expected-status-code 200 .*--frequency 300' "the monitor expects 200 every five minutes"
expect_call 'web-test create .*--tags hidden-link:/subscriptions/.*/components/appi-eshop=Resource' "the monitor reports to Application Insights"
body=$(sed -n -E 's/.*--request-body ([^ ]+).*/\1/p' "$STUB_STATE/calls" | head -n 1 | base64 -d 2> /dev/null)
[ "$(printf '%s' "$body" | grep -o '"productId"' | wc -l)" = 2 ] || fail "the monitor's request has not two products: $body"
case "$body" in *'"buyerId":"probe"'*) ;; *) fail "the monitor's request is not the Operate probe's basket: $body" ;; esac
expect_call 'monitor metrics alert create .*--name checkout-probe-failed .*--resource-group rg-software-factory-workshop .*availabilityResults/availabilityPercentage < 100 .*checkout-probe.* --action /subscriptions/.*/actionGroups/ag-checkout' "the monitor alerts when the probe fails"

# --status prints the monitor's latest results.
mkdir -p "$STUB_FIXTURES"
cat > "$STUB_FIXTURES/availability.json" <<'JSON'
{"tables":[{"name":"PrimaryResult","columns":[{"name":"timestamp","type":"datetime"},{"name":"location","type":"string"},{"name":"success","type":"string"},{"name":"message","type":"string"}],
"rows":[["2026-12-11T10:20:03.1Z","West Europe","1","Passed"],["2026-12-11T10:19:41.7Z","North Europe","1","Passed"]]}]}
JSON
run ws_run workshop/azure/preventive-monitor.sh --status
expect_code 0 "preventive monitor status"
expect_line '^2026-12-11T10:20:03\.1Z  West Europe  passed  Passed$' "preventive monitor status"

# --- the walkthrough in workshop/operate/README.md ---

# The Optional section has the Azure walkthrough as numbered steps, and each step says
# what the participant should see.
walkthrough=$(tr -d '\r' < workshop/operate/README.md | awk '/^### Azure walkthrough$/ { inside = 1; next } /^## / { inside = 0 } inside')
steps=$(printf '%s\n' "$walkthrough" | grep -c -E '^[0-9]+\. ')
[ "$steps" -ge 10 ] || fail "the Azure walkthrough has $steps numbered steps"
seen=$(printf '%s\n' "$walkthrough" | awk '/^[0-9]+\. / { if (step && !said) print step; step = $1; said = 0 } /You should see/ { said = 1 } END { if (step && !said) print step }')
[ -z "$seen" ] || fail "Azure walkthrough steps without 'You should see': $seen"
for command in 'checkout-revision.sh deploy checkout-3' 'read-live-telemetry.sh' 'rollback-approved' 'preventive-monitor.sh' 'teardown.sh'; do
  printf '%s\n' "$walkthrough" | grep -q -F "$command" || fail "the Azure walkthrough does not use $command"
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "operate walkthrough tests passed"
