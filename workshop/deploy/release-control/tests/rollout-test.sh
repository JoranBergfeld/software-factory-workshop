#!/usr/bin/env bash
# Tests the sample rollout command of the Azure walkthrough through its command line
# and the work ticket it leaves behind: the lines it prints, its exit code, the
# ticket's state, labels and comments, and the traffic of each revision.
# Run from anywhere: bash workshop/deploy/release-control/tests/rollout-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The rollout command runs the real starter deployment script, evidence collector and release
# policy. Only az, dotnet and curl are stand-ins, first on the PATH, so the tests
# need no Azure subscription, .NET or Docker. They need jq.
#
# The az stand-in keeps a model of ordering-api in a state folder: one line per
# revision with its traffic weight and whether it is active. Its Azure Monitor
# counts STUB_REQUESTS requests (default 48) for a revision: 5xx for a revision
# named in STUB_FAILING_REVISIONS, 2xx for any other. The curl stand-in is the
# checkout endpoint of each revision, and a failing revision answers 500.
#
# The two walkthrough runs are recorded in tests/recorded/healthy-run.txt and
# tests/recorded/failing-run.txt, which the lane README's guided checkpoint quotes.
# The tests check that the recorded runs still match what the samples print.
# RECORD=1 rewrites them.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
. workshop/test-helpers.sh
rollout=workshop/deploy/release-control/samples/rollout.sh
deploy=workshop/deploy/deployment/samples/deploy-revision.sh
seed=workshop/deploy/deployment/seed
tracker=workshop/tracker/tracker.sh
recorded=workshop/deploy/release-control/tests/recorded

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
revisions="$STUB_STATE/revisions"
# Prints "name weight state" per revision, with the latest-revision weight counted.
effective() {
  awk '$1 == "latest" { latest = $2; next }
       { name[++n] = $1; weight[n] = $2; state[n] = $3 }
       END { weight[n] += latest; for (i = 1; i <= n; i++) print name[i], weight[i], state[i] }' "$revisions"
}
case "$1 ${2:-} ${3:-}" in
  "account show "*) ;;
  "acr list "*)
    case " $* " in *loginServer*) echo workshopacr.azurecr.io ;; *) echo workshopacr ;; esac
    ;;
  "acr login "*) ;;
  "containerapp show "*) echo /subscriptions/0001/resourceGroups/rg-software-factory-workshop/providers/Microsoft.App/containerApps/ordering-api ;;
  "containerapp revision list")
    effective | awk '$3 == "active" { print $1 "\t" $2 }'
    ;;
  "staticwebapp environment show")
    revision=$(FLAG=--environment-name value_of "$@")
    echo "$revision.example.swedencentral.azurecontainerapps.io"
    ;;
  "staticwebapp show "*) echo ordering-api.example.swedencentral.azurecontainerapps.io ;;
  "containerapp revision show")
    revision=$(FLAG=--revision value_of "$@")
    case " $* " in
      *properties.fqdn*) echo "$revision.example.swedencentral.azurecontainerapps.io" ;;
      *properties.trafficWeight*) effective | awk -v r="$revision" '$1 == r { print $2 }' ;;
      *properties.runningState*) echo Running ;;
    esac
    ;;
  "containerapp revision deactivate")
    revision=$(FLAG=--revision value_of "$@")
    awk -v r="$revision" '$1 == r { $3 = "inactive" } { print }' "$revisions" > "$revisions.new" && mv "$revisions.new" "$revisions"
    ;;
  "containerapp update "*)
    suffix=$(FLAG=--revision-suffix value_of "$@")
    echo "ordering-api--$suffix 0 active" >> "$revisions"
    ;;
  "containerapp ingress traffic")
    [ -z "${STUB_TRAFFIC_FAILS:-}" ] || { echo "(AuthorizationFailed) no permission to change traffic" >&2; exit 1; }
    collecting=""
    for argument in "$@"; do
      case "$argument" in
        --revision-weight) collecting=1; continue ;;
        --*) collecting="" ;;
      esac
      [ -n "$collecting" ] || continue
      name=${argument%=*}
      weight=${argument#*=}
      if [ "$name" = latest ]; then
        grep -v '^latest ' "$revisions" > "$revisions.new"; mv "$revisions.new" "$revisions"
        continue
      fi
      awk -v r="$name" -v w="$weight" '$1 == r { $2 = w } { print }' "$revisions" > "$revisions.new" && mv "$revisions.new" "$revisions"
    done
    ;;
  "monitor metrics list")
    filter=$(FLAG=--filter value_of "$@")
    revision=${filter#*revisionName eq \'}
    revision=${revision%%\'*}
    category=2xx
    case " ${STUB_FAILING_REVISIONS:-} " in *" $revision "*) category=5xx ;; esac
    if [ -n "${STUB_NO_METRICS:-}" ]; then
      echo '{"value":[{"name":{"value":"Requests"},"timeseries":[]}]}'
    else
      printf '{"value":[{"name":{"value":"Requests"},"timeseries":[{"metadatavalues":[{"name":{"value":"revisionName"},"value":"%s"},{"name":{"value":"statusCodeCategory"},"value":"%s"}],"data":[{"timeStamp":"2026-12-11T10:04:00Z","total":%s.0}]}]}]}\n' \
        "$revision" "$category" "${STUB_REQUESTS:-48}"
    fi
    ;;
  *) echo "az stand-in: unexpected command: $*" >&2; exit 99 ;;
esac
STUB

cat > "$stubs/shop-image" <<'STUB'
#!/usr/bin/env bash
exit 0
STUB

cat > "$stubs/curl" <<'STUB'
#!/usr/bin/env bash
for argument in "$@"; do
  case "$argument" in
    https://*/api/orders/draft*)
      host=${argument#https://}
      revision=${host%%.*}
      case " ${STUB_FAILING_REVISIONS:-} " in
        *" $revision "*) printf '{"type":"https://tools.ietf.org/html/rfc9110#section-15.6.1","title":"An error occurred while processing your request.","status":500}\n500' ;;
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

# A fresh environment as provision.sh leaves it, an empty tracker, and one seeded
# work ticket, imported and set to ready-for-deploy as Review leaves it on merge.
fresh() {
  state="$work/state"
  rm -rf "$state"
  mkdir -p "$state/tickets" "$state/runs"
  state_windows=$(cygpath -m "$state" 2> /dev/null || printf '%s' "$state")
  printf '%s\n' 'latest 100 active' 'ordering-api--first 0 active' > "$state/revisions"
  export TRACKER_DIR="$state/tickets"
  next_ticket "$1"
}
# Imports the next seeded work ticket into the same tracker and environment.
next_ticket() {
  ticket=$(ws_run "$tracker" import "$seed/$1")
  ws_run "$tracker" set-labels "$ticket" ready-for-deploy
}
# Runs a command with the stand-ins. Arguments: VAR=value pairs, then -- and the
# command, which may be ws_run. Standard input passes through. Leaves the output in $output, with the
# state folder written as it would be in a participant's checkout, and the exit
# code in $code.
run() {
  settings=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
    settings+=("$1")
    shift
  done
  [ "${1:-}" = -- ] && shift
  output=$(
    [ "${#settings[@]}" -eq 0 ] || export "${settings[@]}"
    PATH="$stubs:$PATH" STUB_STATE="$state" TRACKER_DIR="$state/tickets" \
      TRACKER_NOW=2026-12-11T10:06:00Z ROLLOUT_NOW=2026-12-11T10:06:00Z "$@" 2>&1
  )
  code=$?
  # PowerShell on Windows prints the folder as a Windows path.
  output=$(printf '%s\n' "$output" | sed -e "s|$state/runs|workshop/tracker/runs|g" -e "s|$state_windows/runs|workshop/tracker/runs|g")
}
expect_code() {
  [ "$code" = "$1" ] || fail "$2: exit code $code, expected $1. Output: $output"
}
expect_last() {
  printf '%s\n' "$output" | tail -n 1 | grep -q -E "$1" || fail "$2: the last line does not match '$1'. Output: $output"
}
expect_traffic() {
  local want=$1 name=$2 got
  got=$(sort "$state/revisions" | tr '\n' ';')
  [ "$got" = "$want" ] || fail "$name: revisions are '$got', expected '$want'"
}
ticket_file() { cat "$TRACKER_DIR"/"$ticket"-*.md; }
expect_ticket() {
  local want_state=$1 want_labels=$2 name=$3
  [ "$(ws_run "$tracker" state "$ticket")" = "$want_state" ] || fail "$name: the ticket is $(ws_run "$tracker" state "$ticket"), expected $want_state"
  [ "$(ws_run "$tracker" labels "$ticket" | paste -s -d , -)" = "$want_labels" ] ||
    fail "$name: the ticket's labels are '$(ws_run "$tracker" labels "$ticket" | paste -s -d , -)', expected '$want_labels'"
}
expect_comment() {
  ticket_file | grep -q -E "$1" || fail "$2: no line matching '$1' on the ticket. Ticket: $(ticket_file)"
}
# Appends a command and what it printed to a transcript of a walkthrough run.
transcript() {
  {
    echo "\$ $1"
    printf '%s\n' "$output"
    echo
  } >> "$work/$2"
}
check_recording() {
  local name=$1
  if [ -n "${RECORD:-}" ]; then
    cp "$work/$name" "$recorded/$name"
    return
  fi
  diff <(tr -d '\r' < "$recorded/$name") "$work/$name" > "$work/diff" ||
    fail "$recorded/$name no longer matches what the samples print. Run RECORD=1 bash $0 and read the difference: $(cat "$work/diff")"
}
rollout_args=(--evidence-dir "$work/state/runs" --settle 0)

# --- The healthy run: the free delivery note advances the canary to 100%. ---
fresh 1-free-delivery-note.md
run -- ws_run "$deploy" deploy --suffix note --change "$seed/free-delivery-note.patch"
expect_code 0 "healthy run: deploy"
transcript "bash $deploy deploy --suffix note --change $seed/free-delivery-note.patch" healthy-run.txt
run -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--note "${rollout_args[@]}" < <(printf 'y\ny\ny\n')
transcript "bash $rollout --ticket $ticket --revision ordering-api--note --settle 0" healthy-run.txt
expect_code 0 "healthy run"
expect_last '^ROLLED OUT: ordering-api--note has 100% of the traffic\. Ticket 1 is closed\.$' "healthy run"
expect_traffic 'ordering-api--first 0 active;ordering-api--note 100 active;' "healthy run"
expect_ticket closed "" "healthy run"
expect_comment '^Rolled out\. ordering-api--note has 100% of the traffic\.' "healthy run: final exposure"
expect_comment '"revision": "ordering-api--note"' "healthy run: health evidence"
expect_comment '^\| 100% \| WIDEN: ordering-api--note: 10 of 10 probes passed, 0 of 48 requests 5xx \|' "healthy run: decision at 100%"
for weight in 10 50 100; do
  [ -f "$state/runs/1-ordering-api--note-$weight.json" ] || fail "healthy run: no evidence file for $weight%"
done
run -- ws_run "$tracker" show "$ticket"
transcript "bash $tracker show $ticket" healthy-run.txt
check_recording healthy-run.txt

# --- The failing run: the delivery estimate fails at 10% and is rolled back. ---
# It follows the healthy run in the same environment and tracker, as in the
# walkthrough, so ordering-api--note is the revision that serves.
next_ticket 2-delivery-estimate.md
failing=(STUB_FAILING_REVISIONS=ordering-api--estimate)
run "${failing[@]}" -- ws_run "$deploy" deploy --suffix estimate --change "$seed/delivery-estimate.patch"
expect_code 0 "failing run: deploy"
transcript "bash $deploy deploy --suffix estimate --change $seed/delivery-estimate.patch" failing-run.txt
run "${failing[@]}" -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--estimate "${rollout_args[@]}" < <(printf 'y\ny\n')
transcript "bash $rollout --ticket $ticket --revision ordering-api--estimate --settle 0" failing-run.txt
expect_code 2 "failing run"
expect_last '^ROLLED BACK: ordering-api--estimate has no traffic and is deactivated\. Ticket 2 stays with Deploy\.$' "failing run"
expect_traffic 'ordering-api--estimate 0 inactive;ordering-api--first 0 active;ordering-api--note 100 active;' "failing run"
expect_ticket open ready-for-deploy "failing run"
expect_comment '^Rolled back\.' "failing run: outcome"
expect_comment '^ROLL BACK: ordering-api--estimate: 0 of 10 probes passed, 48 of 48 requests 5xx' "failing run: the decision"
expect_comment 'approved at the terminal' "failing run: who authorized the rollback"
expect_comment '"revision": "ordering-api--estimate"' "failing run: health evidence"
run -- ws_run "$tracker" show "$ticket"
transcript "bash $tracker show $ticket" failing-run.txt
check_recording failing-run.txt

# --- Standing grants: --auto applies a decision without asking. ---
fresh 1-free-delivery-note.md
run -- ws_run "$deploy" deploy --suffix note
run -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--note --auto widen,rollback "${rollout_args[@]}" < /dev/null
expect_code 0 "automatic widening"
printf '%s\n' "$output" | grep -q 'Approve?' && fail "automatic widening: the rollout command asked for approval. Output: $output"
expect_ticket closed "" "automatic widening"

fresh 2-delivery-estimate.md
run "${failing[@]}" -- ws_run "$deploy" deploy --suffix estimate
run "${failing[@]}" -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--estimate --auto rollback "${rollout_args[@]}" < <(printf 'y\n')
expect_code 2 "automatic rollback"
expect_comment 'standing grant --auto rollback' "automatic rollback"
expect_traffic 'ordering-api--estimate 0 inactive;ordering-api--first 100 active;' "automatic rollback"

# --- Declined changes hold the current exposure. ---
fresh 1-free-delivery-note.md
run -- ws_run "$deploy" deploy --suffix note
run -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--note --auto rollback "${rollout_args[@]}" < /dev/null
expect_code 1 "widening declined"
expect_last '^HELD: ordering-api--note stays at 0%' "widening declined"
expect_traffic 'ordering-api--first 100 active;ordering-api--note 0 active;' "widening declined"
expect_ticket open ready-for-deploy "widening declined"

fresh 2-delivery-estimate.md
run "${failing[@]}" -- ws_run "$deploy" deploy --suffix estimate
run "${failing[@]}" -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--estimate "${rollout_args[@]}" < <(printf 'y\nn\n')
expect_code 1 "rollback declined"
expect_last '^HELD: ordering-api--estimate stays at 10%' "rollback declined"
expect_traffic 'ordering-api--estimate 10 active;ordering-api--first 90 active;' "rollback declined"
expect_ticket open ready-for-deploy "rollback declined"
expect_comment '^Held at 10%' "rollback declined"

# --- Inconclusive evidence holds the current exposure. ---
fresh 1-free-delivery-note.md
run -- ws_run "$deploy" deploy --suffix note
run STUB_NO_METRICS=1 -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--note "${rollout_args[@]}" < <(printf 'y\ny\ny\n')
expect_code 1 "no metrics"
expect_last '^HELD: ordering-api--note stays at 10%' "no metrics"
expect_traffic 'ordering-api--first 90 active;ordering-api--note 10 active;' "no metrics"
expect_ticket open ready-for-deploy "no metrics"
expect_comment 'The release policy said: HOLD: ordering-api--note: .*no request count' "no metrics"

# A second run picks up where the held one stopped: it never lowers the exposure.
run -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--note "${rollout_args[@]}" < <(printf 'y\ny\ny\n')
expect_code 0 "a second run after a hold"
printf '%s\n' "$output" | grep -q 'give ordering-api--note 10%' && fail "a second run after a hold: it proposed 10% again. Output: $output"
expect_ticket closed "" "a second run after a hold"

# --- A traffic change that fails escalates. ---
fresh 1-free-delivery-note.md
run -- ws_run "$deploy" deploy --suffix note
run STUB_TRAFFIC_FAILS=1 -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--note "${rollout_args[@]}" < <(printf 'y\n')
expect_code 3 "traffic change fails"
expect_last '^ESCALATED: ' "traffic change fails"
expect_ticket open "escalate to human" "traffic change fails"
expect_comment '^What happened: ' "traffic change fails"
expect_comment '^What was tried: .*2 times' "traffic change fails: one try and the retry Deploy's limit allows"
# The deployment pinned the traffic once; the rollout tried the change twice.
[ "$(grep -c 'ingress traffic set' "$state/calls")" = 3 ] || fail "traffic change fails: $(grep -c 'ingress traffic set' "$state/calls") traffic commands, expected 1 pin and 2 tries"
expect_comment '^Decision needed: .*replace `escalate to human` with `ready-for-deploy`' "traffic change fails"

# --- The rollout command starts only on ready-for-deploy. ---
fresh 1-free-delivery-note.md
ws_run "$tracker" set-labels "$ticket" ready-for-review
run -- ws_run "$deploy" deploy --suffix note
run -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--note "${rollout_args[@]}" < <(printf 'y\ny\ny\n')
expect_code 5 "ticket not on ready-for-deploy"
expect_traffic 'ordering-api--first 100 active;ordering-api--note 0 active;' "ticket not on ready-for-deploy"

run -- ws_run "$rollout" --revision ordering-api--note
expect_code 64 "no --ticket"
run -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--note --steps 50,10
expect_code 64 "steps that go down"
run -- ws_run "$rollout" --ticket "$ticket" --revision ordering-api--note --auto everything
expect_code 64 "an unknown grant"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "rollout tests passed"
