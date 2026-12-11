#!/usr/bin/env bash
# Tests the Azure provisioning step through the command lines of its scripts:
# the lines they print, their exit codes and the az and aspire commands they run.
# Run from anywhere: bash workshop/azure/tests/azure-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions of the scripts instead (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The tests need no Azure subscription, .NET or Docker. They put stand-ins for
# az, aspire and curl first on the PATH. The az stand-in keeps a small model of
# one subscription in a state folder: whether the resource group exists, its
# tag, the role assignments in it and the key vaults in it, and the revisions of
# ordering-api that the Operate walkthrough adds.

set -u
cd "$(dirname "$0")/../../.." || exit 1
. workshop/test-helpers.sh
probe=workshop/azure/checkout-probe.sh
provision=workshop/azure/provision.sh
teardown=workshop/azure/teardown.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stubs="$work/bin"
mkdir -p "$stubs"

cat > "$stubs/az" <<'STUB'
#!/usr/bin/env bash
echo "az $*" >> "$STUB_STATE/calls"
args=" $* "
has() { case "$args" in *" $1 "*) return 0 ;; *) return 1 ;; esac; }
value_of() {
  previous=""
  for argument in "$@"; do
    [ "$previous" = "$FLAG" ] && { printf '%s' "$argument"; return; }
    previous=$argument
  done
}
case "$1 ${2:-} ${3:-}" in
  "account show "*)
    [ -z "${STUB_NOT_SIGNED_IN:-}" ] || { echo "Please run 'az login' to setup account." >&2; exit 1; }
    case "$args" in
      *" --query id "*) echo 00000000-0000-0000-0000-000000000001 ;;
      *" --query user.type "*) echo "${STUB_USER_TYPE:-user}" ;;
      *" --query user.name "*) echo participant@example.com ;;
    esac
    ;;
  "ad signed-in-user show") echo 11111111-1111-1111-1111-111111111111 ;;
  "ad sp show") echo 22222222-2222-2222-2222-222222222222 ;;
  "group exists "*)
    if [ -e "$STUB_STATE/group" ]; then echo true; else echo false; fi
    ;;
  "group create "*)
    touch "$STUB_STATE/group"
    case "$args" in *" workshop=software-factory-workshop "*) echo software-factory-workshop > "$STUB_STATE/group-tag" ;; esac
    ;;
  "group show "*)
    [ -e "$STUB_STATE/group" ] || exit 3
    cat "$STUB_STATE/group-tag" 2> /dev/null
    ;;
  "group delete "*)
    [ -z "${STUB_DELETE_FAILS:-}" ] || exit 1
    [ -n "${STUB_DELETE_LEAVES_GROUP:-}" ] || rm -f "$STUB_STATE/group"
    # Deleted key vaults stay soft-deleted, and keep their names, until purged.
    [ ! -e "$STUB_STATE/vaults" ] || mv "$STUB_STATE/vaults" "$STUB_STATE/vaults-deleted"
    rm -f "$STUB_STATE/roles"
    ;;
  "containerapp show "*)
    case "$args" in
      *"containers[0].image"*) echo acrworkshop.azurecr.io/ordering-api:aspire-20261210 ;;
      *environmentId*) echo /subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop/providers/Microsoft.App/managedEnvironments/aca-env ;;
      *) echo ordering-api.example.swedencentral.azurecontainerapps.io ;;
    esac
    ;;
  "containerapp revision show")
    revision=$(FLAG=--revision value_of "$@")
    case "$revision" in
      *--checkout-*) grep -q -x -F "$revision" "$STUB_STATE/revisions" 2> /dev/null || exit 3 ;;
    esac
    echo "ordering-api--$revision.example.swedencentral.azurecontainerapps.io"
    ;;
  "containerapp revision activate") ;;
  "containerapp update "*) echo "ordering-api--$(FLAG=--revision-suffix value_of "$@")" >> "$STUB_STATE/revisions" ;;
  "containerapp ingress traffic") echo '[{"latestRevision":true,"weight":100}]' ;;
  "containerapp env telemetry") ;;
  "monitor log-analytics workspace") echo /subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop/providers/Microsoft.OperationalInsights/workspaces/law-aca ;;
  "monitor app-insights component")
    case "$args" in
      *" component create "*) touch "$STUB_STATE/appi" ;;
      *" --query connectionString "*) echo 'InstrumentationKey=00000000-0000-0000-0000-0000000000aa;IngestionEndpoint=https://swedencentral-0.in.applicationinsights.azure.com/' ;;
      *" --query id "*) echo /subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop/providers/microsoft.insights/components/appi-shop ;;
      *) [ -e "$STUB_STATE/appi" ] || exit 3 ;;
    esac
    ;;
  "monitor action-group create") ;;
  "monitor action-group show") echo /subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop/providers/microsoft.insights/actionGroups/ag-checkout ;;
  "monitor scheduled-query create") ;;
  "acr login "*) ;;
  "acr create "*) ;;
  "acr build "*)
    case "$args" in
      *":base "*) [ -z "${STUB_DEPLOY_FAILS:-}" ] || exit 1 ;;
      *)
        [ -z "${STUB_PUBLISH_FAILS:-}" ] || exit 1
        handler=${SHOP_CHECKOUT_PATH:-${ORDERING_HANDLER_PATH:-}}
        if [ -n "$handler" ] && [ -f "$handler" ]; then
          revision=$(sed -n -E 's/.*export const revision = "([^"]+)".*/\1/p' "$handler")
          echo "built handler=$revision" >> "$STUB_STATE/calls"
        fi
        ;;
    esac
    ;;
  "containerapp env create") ;;
  "containerapp create "*) ;;
  "acr list "*) [ -e "$STUB_STATE/group" ] && echo acrworkshop.azurecr.io ;;
  "containerapp revision set-mode") ;;
  "containerapp ingress update") ;;
  "role assignment list")
    if has --all; then
      cat "$STUB_STATE/roles-orphaned" 2> /dev/null
      exit 0
    fi
    role=$(FLAG=--role value_of "$@")
    if [ -e "$STUB_STATE/roles" ]; then grep -c -x -F "$role" "$STUB_STATE/roles"; else echo 0; fi
    exit 0
    ;;
  "role assignment create")
    [ -z "${STUB_ROLE_CREATE_FAILS:-}" ] || exit 1
    FLAG=--role value_of "$@" >> "$STUB_STATE/roles"
    echo >> "$STUB_STATE/roles"
    ;;
  "role assignment delete") rm -f "$STUB_STATE/roles-orphaned" ;;
  "keyvault list "*) cat "$STUB_STATE/vaults" 2> /dev/null ;;
  "keyvault purge "*)
    vault=$(FLAG=--name value_of "$@")
    grep -q -x -F "$vault" "$STUB_STATE/vaults-deleted" 2> /dev/null || exit 1
    grep -v -x -F "$vault" "$STUB_STATE/vaults-deleted" > "$STUB_STATE/vaults-left"
    mv "$STUB_STATE/vaults-left" "$STUB_STATE/vaults-deleted"
    ;;
  *) echo "az stand-in: unexpected command: $*" >&2; exit 99 ;;
esac
STUB

cat > "$stubs/aspire" <<'STUB'
#!/usr/bin/env bash
echo "aspire $* subscription=${Azure__SubscriptionId:-} location=${Azure__Location:-} group=${Azure__ResourceGroup:-} credential=${Azure__CredentialSource:-}" >> "$STUB_STATE/calls"
[ -z "${STUB_DEPLOY_FAILS:-}" ] || exit 1
touch "$STUB_STATE/group"
STUB

# Records each publish with the revision the handler file held at that moment.
cat > "$stubs/dotnet" <<'STUB'
#!/usr/bin/env bash
revision=$(sed -n -E 's/.*Revision \{ get; init; \} = "([^"]+)";.*/\1/p' "$ORDERING_HANDLER_PATH")
echo "dotnet $* handler=$revision" >> "$STUB_STATE/calls"
[ -z "${STUB_PUBLISH_FAILS:-}" ] || exit 1
STUB

cat > "$stubs/docker" <<'STUB'
#!/usr/bin/env bash
echo "docker $*" >> "$STUB_STATE/calls"
STUB

# The checkout endpoint. It answers 404 for the first STUB_NOT_READY_CALLS calls,
# then STUB_CHECKOUT_STATUS (default 200).
cat > "$stubs/curl" <<'STUB'
#!/usr/bin/env bash
for argument in "$@"; do
  case "$argument" in
    https://*/api/orders/draft*)
      echo "$argument" >> "$STUB_STATE/curl-urls"
      count=$(( $(cat "$STUB_STATE/curl-count" 2> /dev/null || echo 0) + 1 ))
      echo "$count" > "$STUB_STATE/curl-count"
      if [ "$count" -le "${STUB_NOT_READY_CALLS:-0}" ]; then
        printf 'not found\n404'
        exit 0
      fi
      status=${STUB_CHECKOUT_STATUS:-200}
      if [ "$status" = 200 ]; then
        printf '{"orderItems":[{"productId":1,"productName":"Workshop mug","unitPrice":10,"discount":0,"units":1,"pictureUrl":""}],"total":10}\n200'
      else
        printf 'boom\n%s' "$status"
      fi
      exit 0
      ;;
  esac
done
exit 2
STUB
chmod +x "$stubs"/*
# pwsh on Windows does not run an extensionless stand-in: copy the PowerShell runner beside each one.
ws_shim "$stubs"
# checkout-revision.sh builds an image from a copy of the handler, not from eShop's source.
export ORDERING_HANDLER_PATH="$work/CreateOrderDraftCommandHandler.cs"
echo 'original handler' > "$ORDERING_HANDLER_PATH"

# Runs a script against the stand-ins. Arguments: the script, VAR=value pairs that
# change the stand-ins, then -- and the script's own arguments. Leaves the output in
# $output and the exit code in $code. The state folder survives until the next
# call of fresh_state, so a test can run scripts one after another.
fresh_state() {
  state="$work/state"
  rm -rf "$state"
  mkdir -p "$state"
}
run() {
  script=$1
  shift
  settings=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
    settings+=("$1")
    shift
  done
  [ "${1:-}" = -- ] && shift
  output=$(export PATH="$stubs:$PATH" STUB_STATE="$state" "${settings[@]}" && ws_run "$script" "$@" 2>&1)
  code=$?
}

expect_code() {
  [ "$code" = "$1" ] || fail "$2: exit code $code, expected $1. Output: $output"
}
expect_line() {
  printf '%s\n' "$output" | grep -q -E "$1" || fail "$2: no line matching '$1'. Output: $output"
}
expect_call() {
  grep -q -E "$1" "$state/calls" 2> /dev/null || fail "$2: no command matching '$1'. Commands: $(cat "$state/calls" 2> /dev/null)"
}
count_calls() {
  grep -c -E "$1" "$state/calls" 2> /dev/null
}

# --- checkout-probe.sh ---

# The probe finds the Ordering API's address in the resource group and asks the
# same checkout endpoint as the local Deployment lab.
fresh_state
run "$probe" -- --timeout 5
expect_code 0 "probe passes"
expect_line '^PASS: https://ordering-api\.example\.swedencentral\.azurecontainerapps\.io/api/orders/draft' "probe passes"
expect_line '"total":10' "probe prints the response"
expect_call 'containerapp show .*--name ordering-api .*--resource-group rg-software-factory-workshop' "probe looks up the app"

# The probe can ask one revision directly, through the revision's own address.
fresh_state
run "$probe" -- --revision ordering-api--green --timeout 5
expect_code 0 "probe one revision"
expect_line '^PASS: https://ordering-api--ordering-api--green\.example' "probe one revision"

# The endpoint answers 5xx: the probe fails once the timeout runs out.
fresh_state
run "$probe" STUB_CHECKOUT_STATUS=500 -- --timeout 2
expect_code 1 "probe on a 500"
expect_line '^FAIL: .* answered 500' "probe on a 500"

# The endpoint is not ready at first. The probe keeps asking until it answers.
fresh_state
run "$probe" STUB_NOT_READY_CALLS=2 -- --timeout 30
expect_code 0 "probe waits for readiness"
expect_line '^PASS' "probe waits for readiness"

# A given address is used as it is, with no az lookup.
fresh_state
run "$probe" -- --url https://checkout.example.org --timeout 5
expect_code 0 "probe with --url"
expect_line '^PASS: https://checkout\.example\.org/api/orders/draft' "probe with --url"
[ -e "$state/calls" ] && fail "probe with --url: the probe called az: $(cat "$state/calls")"

# --print-url prints the app's base address and asks nothing. The Operate lab's probe
# and recovery check take it as ORDERING_API_URL.
fresh_state
run "$probe" -- --print-url
expect_code 0 "probe --print-url"
[ "$output" = https://ordering-api.example.swedencentral.azurecontainerapps.io ] || fail "probe --print-url: printed '$output'"
[ -e "$state/curl-urls" ] && fail "probe --print-url: it sent a request"

fresh_state
run "$probe" -- --bogus
expect_code 64 "probe usage error"

# --- provision.sh ---

roles='Container Apps Contributor|AcrPush|Monitoring Reader|Log Analytics Reader'

# Not signed in: nothing is created.
fresh_state
run "$provision" STUB_NOT_SIGNED_IN=1
expect_code 2 "provision without sign-in"
expect_line '^NOT SIGNED IN' "provision without sign-in"
grep -q -E 'group create|acr build' "$state/calls" 2> /dev/null &&
  fail "provision without sign-in: it created something: $(cat "$state/calls")"

# A first run from a signed-in Azure CLI.
fresh_state
run "$provision"
expect_code 0 "provision"
expect_line '^PROVISIONED: ordering-api https://ordering-api\.example\.swedencentral\.azurecontainerapps\.io' "provision"
expect_call 'group create .*--name rg-software-factory-workshop .*--location swedencentral .*workshop=software-factory-workshop' "provision creates the tagged resource group"
expect_call 'acr build .*--image ordering-api:base .*--file app/container.Dockerfile' "provision builds the shop image"
expect_call 'containerapp revision set-mode .*--name ordering-api .*--mode multiple' "provision lets ordering-api run two revisions"
expect_call 'containerapp ingress update .*--name ordering-api .*--type external' "provision makes ordering-api reachable"
for role in 'Container Apps Contributor' AcrPush 'Monitoring Reader' 'Log Analytics Reader'; do
  expect_call "role assignment create .*--assignee-object-id 11111111-1111-1111-1111-111111111111 .*--role $role .*--scope /subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop" "provision grants $role"
done
[ -s "$state/curl-urls" ] || fail "provision: the checkout probe did not run"
# The Aspire deployment runs before the changes to ordering-api, which it would undo.
deploy_line=$(grep -n -E 'acr build' "$state/calls" | head -n 1 | cut -d: -f1)
mode_line=$(grep -n -E 'revision set-mode' "$state/calls" | head -n 1 | cut -d: -f1)
[ -n "$deploy_line" ] && [ -n "$mode_line" ] && [ "$deploy_line" -lt "$mode_line" ] ||
  fail "provision: the revision mode is set before the shop image is built"

# The Operate walkthrough's part of provisioning: telemetry, the checkout revisions and the alert.
expect_call 'monitor app-insights component create .*--app appi-shop .*--workspace /subscriptions/.*/workspaces/law-aca' "provision creates Application Insights on the environment's workspace"
expect_call 'containerapp env telemetry app-insights set .*--name aca-env .*--connection-string InstrumentationKey=.* --enable-open-telemetry-traces true --enable-open-telemetry-logs true' "provision sends traces and logs to Application Insights"
expect_call '^built handler=checkout-2$' "provision builds the known-good revision"
expect_call '^built handler=checkout-3$' "provision builds the faulty revision"
[ "$(cat "$ORDERING_HANDLER_PATH")" = 'original handler' ] || fail "provision: the checkout handler was not put back"
expect_call 'containerapp update .*--revision-suffix checkout-2' "provision deploys the known-good revision"
grep -q -E 'containerapp update .*--revision-suffix checkout-3' "$state/calls" && fail "provision: it deployed the faulty revision"
expect_call 'ingress traffic set .*--revision-weight ordering-api--checkout-2=100' "provision gives the known-good revision all traffic"
expect_call 'monitor action-group create .*--name ag-checkout' "provision creates the action group"
expect_call "monitor scheduled-query create .*--name checkout-5xx .*--scopes /subscriptions/.*/components/appi-shop .*--condition count 'Failures' >= 3 .*Failures=requests .*/api/orders/draft.*>= 500.* --window-size 5m --evaluation-frequency 1m .*--action-groups /subscriptions/.*/actionGroups/ag-checkout" "provision creates the checkout 5xx alert"
expect_line '^PROVISIONED: .* checkout-2 takes all traffic; checkout-3 is ready to deploy$' "provision names the revisions"
# Teardown deletes the resource group, so everything provisioning creates must be in it.
outside=$(grep -E ' create | update | set ' "$state/calls" | grep -v -E -- '--resource-group rg-software-factory-workshop|--scope /subscriptions/[^ ]*/resourceGroups/rg-software-factory-workshop|^az group create --name rg-software-factory-workshop |^az acr login')
[ -z "$outside" ] || fail "provision: commands that create or change something outside the resource group: $outside"

# A second run against the same subscription succeeds and grants nothing twice.
run "$provision"
expect_code 0 "provision a second time"
expect_line '^PROVISIONED' "provision a second time"
[ "$(count_calls 'role assignment create')" = 4 ] ||
  fail "provision a second time: $(count_calls 'role assignment create') role assignments created, expected 4 over both runs"
[ "$(grep -c -E "^($roles)\$" "$state/roles")" = 4 ] || fail "provision a second time: roles in the group: $(cat "$state/roles")"
[ "$(count_calls 'app-insights component create')" = 1 ] ||
  fail "provision a second time: Application Insights created $(count_calls 'app-insights component create') times over both runs"
[ "$(count_calls 'containerapp update')" = 1 ] ||
  fail "provision a second time: the known-good revision created $(count_calls 'containerapp update') times over both runs"

# Location, resource group and subscription can be chosen.
fresh_state
run "$provision" -- --location westeurope --resource-group rg-mine --subscription 33333333-3333-3333-3333-333333333333
expect_code 0 "provision with options"
expect_call 'group create .*--name rg-mine .*--location westeurope' "provision with options"
expect_call 'acr build .*--resource-group rg-mine .*--subscription 33333333-3333-3333-3333-333333333333' "provision with options"
expect_call 'containerapp ingress update .*--resource-group rg-mine .*--subscription 33333333-3333-3333-3333-333333333333' "provision with options"

# Signed in as a service principal, for example in CI: the rights go to that principal.
fresh_state
run "$provision" STUB_USER_TYPE=servicePrincipal
expect_code 0 "provision as a service principal"
expect_call 'role assignment create .*--assignee-object-id 22222222-2222-2222-2222-222222222222 .*--assignee-principal-type ServicePrincipal' "provision as a service principal"

# Rights can go to another principal, for example the identity an agent runs as.
fresh_state
run "$provision" -- --assignee 44444444-4444-4444-4444-444444444444
expect_code 0 "provision with --assignee"
expect_call 'role assignment create .*--assignee-object-id 44444444-4444-4444-4444-444444444444' "provision with --assignee"

# The account may not grant roles. It keeps the rights it has, and the run says so.
fresh_state
run "$provision" STUB_ROLE_CREATE_FAILS=1
expect_code 0 "provision without the right to grant roles"
expect_line '^WARNING: .*Container Apps Contributor' "provision without the right to grant roles"

# The alert can also send an email.
fresh_state
run "$provision" -- --alert-email participant@example.com
expect_code 0 "provision with --alert-email"
expect_call 'monitor action-group create .*--action email participant participant@example\.com' "provision with --alert-email"

# The image of a revision cannot be built.
fresh_state
run "$provision" STUB_PUBLISH_FAILS=1
expect_code 3 "provision with a failed image build"
expect_line '^NOT PROVISIONED: .*checkout-2' "provision with a failed image build"
[ "$(cat "$ORDERING_HANDLER_PATH")" = 'original handler' ] || fail "provision with a failed image build: the handler was not put back"

# The Aspire deployment fails: ordering-api is not changed.
fresh_state
run "$provision" STUB_DEPLOY_FAILS=1
expect_code 3 "provision with a failed deployment"
expect_line '^NOT PROVISIONED: the shop image was not built' "provision with a failed deployment"
grep -q 'set-mode' "$state/calls" && fail "provision with a failed deployment: it went on to change ordering-api"

# The checkout probe fails at the end.
fresh_state
run "$provision" STUB_CHECKOUT_STATUS=500 -- --probe-timeout 2
expect_code 4 "provision with a failing probe"
expect_line '^NOT PROVISIONED: the checkout probe failed' "provision with a failing probe"

# --- teardown.sh ---

fresh_state
run "$teardown" STUB_NOT_SIGNED_IN=1
expect_code 2 "teardown without sign-in"
expect_line '^NOT SIGNED IN' "teardown without sign-in"

# Provision, then tear down: the resource group goes, and so do the key vaults
# in it, which would otherwise wait soft-deleted for 90 days.
fresh_state
run "$provision"
echo kv-eshop > "$state/vaults"
run "$teardown"
expect_code 0 "teardown"
expect_line '^TORN DOWN: rg-software-factory-workshop' "teardown"
expect_call 'group delete .*--name rg-software-factory-workshop .*--yes' "teardown deletes the resource group"
expect_call 'keyvault purge .*--name kv-eshop' "teardown purges the key vault"
expect_call '^docker logout acrworkshop\.azurecr\.io' "teardown removes the registry sign-in that the image builds left"
[ -s "$state/vaults-deleted" ] && fail "teardown: key vaults left soft-deleted: $(cat "$state/vaults-deleted")"

# A second teardown finds nothing and succeeds.
run "$teardown"
expect_code 0 "teardown a second time"
expect_line '^TORN DOWN: rg-software-factory-workshop does not exist' "teardown a second time"

# A resource group without the workshop's tag was not made by provision.sh. Teardown leaves it.
fresh_state
touch "$state/group"
run "$teardown"
expect_code 5 "teardown of an untagged resource group"
expect_line '^REFUSED' "teardown of an untagged resource group"
grep -q 'group delete' "$state/calls" && fail "teardown of an untagged resource group: it deleted the group"

# Role assignments on the deleted group's scope that Azure left behind are removed.
fresh_state
run "$provision"
echo /subscriptions/00000000-0000-0000-0000-000000000001/resourceGroups/rg-software-factory-workshop/providers/Microsoft.Authorization/roleAssignments/r1 > "$state/roles-orphaned"
run "$teardown"
expect_code 0 "teardown with leftover role assignments"
expect_call 'role assignment delete .*--ids /subscriptions/.*/roleAssignments/r1' "teardown with leftover role assignments"

# The deletion fails, or the group is still there afterwards.
fresh_state
run "$provision"
run "$teardown" STUB_DELETE_FAILS=1
expect_code 3 "teardown with a failed delete"
expect_line '^NOT TORN DOWN' "teardown with a failed delete"
run "$teardown" STUB_DELETE_LEAVES_GROUP=1
expect_code 3 "teardown that leaves the group"
expect_line '^NOT TORN DOWN: rg-software-factory-workshop still exists' "teardown that leaves the group"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "azure tests passed"
