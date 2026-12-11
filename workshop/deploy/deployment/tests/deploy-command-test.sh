#!/usr/bin/env bash
# Tests the sample deploy command through its command line: the lines it prints
# and its exit code.
# Run from anywhere: bash workshop/deploy/deployment/tests/deploy-command-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell version of the command (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The tests need no .NET, Aspire or Docker. They put stand-ins for aspire and curl
# first on the PATH. The stand-ins model one service: the source holds the
# response the edited code would give, and the service serves the response of the
# last build. A rebuild copies the source to the service unless the test says
# the rebuild changes nothing.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
. workshop/test-helpers.sh
command=workshop/deploy/deployment/samples/deploy-checkout.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stubs="$work/bin"
mkdir -p "$stubs"

cat > "$stubs/aspire" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$STUB_STATE/aspire-calls"
case "$1 ${2:-} ${3:-}" in
  "resource ordering-api rebuild")
    [ -z "${STUB_REBUILD_FAILS:-}" ] || exit 1
    if [ -n "${STUB_REBUILD_CHANGES_NOTHING_ONCE:-}" ] && [ ! -e "$STUB_STATE/rebuilt-once" ]; then
      touch "$STUB_STATE/rebuilt-once"
      exit 0
    fi
    [ -n "${STUB_REBUILD_CHANGES_NOTHING:-}" ] || cp "$STUB_STATE/source" "$STUB_STATE/served"
    ;;
esac
STUB

cat > "$stubs/curl" <<'STUB'
#!/usr/bin/env bash
for argument in "$@"; do
  case "$argument" in
    */health)
      if [ -n "${STUB_NEVER_READY:-}" ]; then printf 000; exit 7; fi
      printf 200
      exit 0
      ;;
    */api/orders/draft*)
      cat "$STUB_STATE/served"
      exit 0
      ;;
  esac
done
exit 2
STUB
chmod +x "$stubs"/*
# pwsh on Windows does not run an extensionless stand-in: copy the PowerShell runner beside each one.
ws_shim "$stubs"

old_response='{"orderItems":[{"productId":1,"productName":"Workshop mug","unitPrice":10,"discount":0,"units":1,"pictureUrl":""}],"total":10}'
new_response='{"orderItems":[{"productId":1,"productName":"Workshop mug","unitPrice":10,"discount":0,"units":1,"pictureUrl":""}],"total":10,"note":"Free delivery on this order"}'
expected='"note":"Free delivery on this order"'

# Runs the command against a stand-in service that serves the old response and
# whose source has been edited to give the new one. Arguments are VAR=value pairs
# that change the stand-ins, then -- and the command's own arguments. Leaves the
# output in $output and the exit code in $code.
run_command() {
  state="$work/state"
  rm -rf "$state"
  mkdir -p "$state"
  printf '%s' "$old_response" > "$state/served"
  printf '%s' "$new_response" > "$state/source"
  settings=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
    settings+=("$1")
    shift
  done
  [ "${1:-}" = -- ] && shift
  output=$(
    [ "${#settings[@]}" -eq 0 ] || export "${settings[@]}"
    PATH="$stubs:$PATH" STUB_STATE="$state" ws_run "$command" "$@" 2>&1
  )
  code=$?
}

expect_code() {
  [ "$code" = "$1" ] || fail "$2: exit code $code, expected $1. Output: $output"
}

expect_line() {
  printf '%s\n' "$output" | grep -q -E "$1" || fail "$2: no line matching '$1'. Output: $output"
}

# The edit is rebuilt into the service, and the endpoint returns the new response.
run_command -- --expect "$expected"
expect_code 0 "new response"
expect_line '^DEPLOYED' "new response"
# The evidence: the old response is printed first and the new response last.
first=$(printf '%s\n' "$output" | head -n 1)
last=$(printf '%s\n' "$output" | tail -n 1)
[ "$first" = "before: $old_response" ] || fail "new response: the first line is not the old response. Output: $output"
[ "$last" = "DEPLOYED: $new_response" ] || fail "new response: the last line is not the new response. Output: $output"
grep -q -x 'resource ordering-api rebuild --non-interactive' "$state/aspire-calls" 2> /dev/null ||
  fail "new response: the command did not run 'aspire resource ordering-api rebuild --non-interactive'"

# The rebuild leaves the old code running, so the endpoint still returns the old response.
run_command STUB_REBUILD_CHANGES_NOTHING=1 -- --expect "$expected"
expect_code 1 "stale response"
expect_line '^STALE' "stale response"
expect_line '"total":10}' "stale response shows what the endpoint returned"

# A stale response or a service that is not ready is retried up to Deploy's limit in
# workshop/escalation/limits.yml, which is 1. The first rebuild leaves the old code
# running and the retry deploys the edit.
rebuilds() { grep -c -x 'resource ordering-api rebuild --non-interactive' "$state/aspire-calls" 2> /dev/null; }
run_command STUB_REBUILD_CHANGES_NOTHING_ONCE=1 -- --expect "$expected"
expect_code 0 "stale, then deployed on the retry"
expect_line '^retrying \(1 of 1\): the response does not contain' "stale, then deployed on the retry"
[ "$(printf '%s\n' "$output" | tail -n 1)" = "DEPLOYED: $new_response" ] || fail "stale, then deployed on the retry: the last line is not the new response. Output: $output"
[ "$(rebuilds)" = 2 ] || fail "stale, then deployed on the retry: $(rebuilds) rebuilds, expected 2"
# A response that stays stale is rebuilt once more, then the command fails.
run_command STUB_REBUILD_CHANGES_NOTHING=1 -- --expect "$expected"
[ "$(rebuilds)" = 2 ] || fail "stale twice: $(rebuilds) rebuilds, expected 2"
# The limit comes from the limits file: with 0 the command does not retry.
printf 'deploy: 0\n' > "$work/limits.yml"
run_command STUB_REBUILD_CHANGES_NOTHING=1 LIMITS_FILE="$work/limits.yml" -- --expect "$expected"
expect_code 1 "stale, limit 0"
[ "$(rebuilds)" = 1 ] || fail "stale, limit 0: $(rebuilds) rebuilds, expected 1"
printf '%s\n' "$output" | grep -q '^retrying' && fail "stale, limit 0: the command retried. Output: $output"

# The service never answers its health endpoint, so the command gives up after the timeout
# and does not ask the checkout endpoint.
run_command STUB_NEVER_READY=1 -- --expect "$expected" --timeout 2
expect_code 3 "not ready"
expect_line '^NOT READY' "not ready"
printf '%s\n' "$output" | grep -q -E '^(DEPLOYED|STALE)' &&
  fail "not ready: the command judged a response although the service was not ready. Output: $output"

# The rebuild fails, for example because the edit does not compile.
run_command STUB_REBUILD_FAILS=1 -- --expect "$expected"
expect_code 2 "failed rebuild"
expect_line '^NOT DEPLOYED' "failed rebuild"

# Without --expect there is nothing to check the response against.
run_command
expect_code 64 "no --expect"
[ -e "$state/aspire-calls" ] && fail "no --expect: the command rebuilt the service before checking its arguments"

# The checkpoint settings the lab depends on.
# Aspire's watch mode is off in the project's own configuration, which overrides a
# participant's global setting. With watch mode on, an edit would reach the running
# service without the deploy command.
tr -d '\r' < aspire.config.json | tr -d ' \n' | grep -q -F '"features":{"defaultWatchEnabled":false}' ||
  fail "aspire.config.json does not set features.defaultWatchEnabled to false"
# The checkout endpoint answers without a sign-in, so curl can ask it.
tr -d '\r' < src/Ordering.API/Apis/OrdersApi.cs | grep -q -F 'api.MapPost("/draft", CreateOrderDraftAsync).AllowAnonymous();' ||
  fail "src/Ordering.API/Apis/OrdersApi.cs does not map POST /api/orders/draft with AllowAnonymous"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "deploy command tests passed"
