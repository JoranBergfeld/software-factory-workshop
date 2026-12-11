#!/usr/bin/env bash
# Tests the sample evidence collector of the Azure walkthrough through its command
# line: the evidence file it writes, the line it prints and its exit code. The
# evidence is then handed to the sample release policy, as the rollout command does.
# Run from anywhere: bash workshop/deploy/rollout-verification/tests/collect-evidence-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# Needs jq. Needs no Azure subscription: stand-ins for az and curl come first on
# the PATH. The az stand-in answers Azure Monitor with a recorded response from
# tests/recorded/. The curl stand-in is the checkout endpoint of each revision:
# a revision named in STUB_FAILING_REVISIONS answers 500.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
. workshop/test-helpers.sh
collect=workshop/deploy/rollout-verification/samples/collect-evidence.sh
policy=workshop/deploy/release-control/samples/release-policy.sh
recorded=$(pwd)/workshop/deploy/rollout-verification/tests/recorded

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
    ;;
  "containerapp show "*) echo /subscriptions/0001/resourceGroups/rg-software-factory-workshop/providers/Microsoft.App/containerApps/ordering-api ;;
  "staticwebapp environment show")
    revision=$(FLAG=--environment-name value_of "$@")
    echo "$revision.example.swedencentral.azurecontainerapps.io"
    ;;
  "staticwebapp show "*) echo ordering-api.example.swedencentral.azurecontainerapps.io ;;
  "containerapp revision show")
    revision=$(FLAG=--revision value_of "$@")
    case " $* " in
      *properties.fqdn*) echo "$revision.example.swedencentral.azurecontainerapps.io" ;;
      *properties.trafficWeight*) echo "${STUB_WEIGHT:-10}" ;;
    esac
    ;;
  "monitor metrics list")
    [ -z "${STUB_METRICS_FAIL:-}" ] || { echo "metrics are not available" >&2; exit 1; }
    cat "$STUB_METRICS"
    ;;
  *) echo "az stand-in: unexpected command: $*" >&2; exit 99 ;;
esac
STUB

cat > "$stubs/curl" <<'STUB'
#!/usr/bin/env bash
for argument in "$@"; do
  case "$argument" in
    https://*/api/orders/draft*)
      host=${argument#https://}
      revision=${host%%.*}
      echo "$revision" >> "$STUB_STATE/probed"
      case " ${STUB_FAILING_REVISIONS:-} " in
        *" $revision "*) printf 'boom\n500' ;;
        *) printf '{"orderItems":[{"productId":1,"productName":"Workshop mug","unitPrice":10,"discount":0,"units":1,"pictureUrl":""}],"total":10}\n200' ;;
      esac
      exit 0
      ;;
  esac
done
exit 2
STUB
chmod +x "$stubs"/*
# pwsh on Windows does not run an extensionless stand-in: copy the PowerShell runner beside each one.
ws_shim "$stubs"

run() {
  state="$work/state"
  rm -rf "$state"
  mkdir -p "$state"
  settings=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
    settings+=("$1")
    shift
  done
  [ "${1:-}" = -- ] && shift
  output=$(
    [ "${#settings[@]}" -eq 0 ] || export "${settings[@]}"
    PATH="$stubs:$PATH" STUB_STATE="$state" ROLLOUT_NOW=2026-12-11T10:06:00Z ws_run "$collect" "$@" 2>&1
  )
  code=$?
}
expect_code() {
  [ "$code" = "$1" ] || fail "$2: exit code $code, expected $1. Output: $output"
}
evidence_value() {
  jq -c "$1" "$evidence" 2> /dev/null | tr -d '\r'
}
expect_value() {
  [ "$(evidence_value "$1")" = "$2" ] || fail "$3: $1 is '$(evidence_value "$1")', expected $2. Evidence: $(cat "$evidence" 2> /dev/null)"
}
decision() {
  ws_run "$policy" --revision "$1" "$evidence" | tail -n 1 | cut -d: -f1
}

# A healthy revision: every probe passes and Azure Monitor counts only 2xx.
evidence="$work/note.json"
run STUB_METRICS="$recorded/metrics-note.json" -- --revision ordering-api--note --settle 0 --output "$evidence"
expect_code 0 "healthy revision"
printf '%s\n' "$output" | tail -n 1 | grep -q -E '^EVIDENCE: ordering-api--note: 10 of 10 probes passed, 0 of 48 requests 5xx' ||
  fail "healthy revision: no EVIDENCE line. Output: $output"
expect_value .revision '"ordering-api--note"' "healthy revision"
expect_value .app '"ordering-api"' "healthy revision"
expect_value .trafficWeight 10 "healthy revision"
expect_value .collectedAt '"2026-12-11T10:06:00Z"' "healthy revision"
expect_value .probe '{"runs":10,"passed":10}' "healthy revision"
expect_value .requests '{"from":"2026-12-11T09:56:00Z","to":"2026-12-11T10:06:00Z","total":48,"2xx":48,"4xx":0,"5xx":0}' "healthy revision"
# Every probe asked the revision through its own address, not the app's split address.
[ "$(sort -u "$state/probed" 2> /dev/null)" = ordering-api--note ] || fail "healthy revision: probed $(sort -u "$state/probed" 2> /dev/null | tr '\n' ' ')"
grep -q -F "revisionName eq 'ordering-api--note'" "$state/calls" || fail "healthy revision: Azure Monitor was not asked for this revision only"
[ "$(decision ordering-api--note)" = WIDEN ] || fail "healthy revision: the policy does not widen on the evidence"

# A failing revision. Azure Monitor's answer also holds the revision that serves
# the rest of the traffic; only the requests of this revision count.
evidence="$work/estimate.json"
run STUB_METRICS="$recorded/metrics-estimate.json" STUB_FAILING_REVISIONS=ordering-api--estimate -- \
  --revision ordering-api--estimate --probes 5 --settle 0 --output "$evidence"
expect_code 0 "failing revision"
expect_value .probe '{"runs":5,"passed":0}' "failing revision"
expect_value '.requests | [.total, .["2xx"], .["5xx"]]' '[52,0,52]' "failing revision"
[ "$(decision ordering-api--estimate)" = "ROLL BACK" ] || fail "failing revision: the policy does not roll back on the evidence"
# The evidence names its revision, so the policy rejects it for another one.
[ "$(decision ordering-api--first)" = HOLD ] || fail "failing revision: the policy took the evidence for ordering-api--first"

# Azure Monitor has no data for the revision yet. The evidence says so, and the policy holds.
evidence="$work/empty.json"
run STUB_METRICS="$recorded/metrics-empty.json" -- --revision ordering-api--note --settle 0 --output "$evidence"
expect_code 0 "no metrics yet"
expect_value .requests null "no metrics yet"
[ "$(decision ordering-api--note)" = HOLD ] || fail "no metrics yet: the policy does not hold"

# Azure Monitor cannot be asked at all.
evidence="$work/failed.json"
run STUB_METRICS_FAIL=1 -- --revision ordering-api--note --settle 0 --output "$evidence"
expect_code 0 "metrics query fails"
expect_value .requests null "metrics query fails"

# The window is an option.
evidence="$work/window.json"
run STUB_METRICS="$recorded/metrics-note.json" -- --revision ordering-api--note --settle 0 --window 30 --output "$evidence"
expect_value .requests.from '"2026-12-11T09:36:00Z"' "a 30 minute window"

run STUB_NOT_SIGNED_IN=1 -- --revision ordering-api--note --output "$work/x.json"
expect_code 2 "not signed in"
run -- --output "$work/x.json"
expect_code 64 "no --revision"
run -- --revision ordering-api--note
expect_code 64 "no --output"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "collect evidence tests passed"
