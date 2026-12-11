#!/usr/bin/env bash
# Tests the Deploy part of the instructor demonstration: the runner,
# workshop/demo/run-activity.sh, on the deployment activity, the catalog probe and the
# demonstration's deploy policy.
# Run from anywhere: bash workshop/demo/tests/deploy-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell versions of the scripts (workshop/test-helpers.sh).
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls GitHub, Azure or dotnet. A stand-in `gh` answers `gh issue view` with a
# recorded issue and logs every other call. A stand-in `az` keeps a model of one
# container app's revisions and traffic, and answers Azure Monitor with STUB_REQUESTS
# requests (default 48) per revision, all 2xx, or none with STUB_NO_METRICS. A stand-in
# `curl` is the Catalog API of each revision: it lists items by ascending price, unless
# the revision is named in STUB_UNSORTED_REVISIONS. The accepted revision is a commit in
# a throwaway git repository.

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
export TRACKER_NOW=2026-12-11T11:00:00Z
export DEMO_ROLLOUT_SETTLE=0

mkdir -p "$work/bin"
cat > "$work/bin/gh" <<'EOF'
#!/usr/bin/env bash
# Stand-in for the GitHub CLI.
log() {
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
}
case "$1 $2" in
  "issue view") cat "$FAKE_ISSUE"; exit 0 ;;
esac
log "$@"
EOF

cat > "$work/bin/az" <<'EOF'
#!/usr/bin/env bash
# Stand-in for the Azure CLI. $STUB_STATE/revisions has one line per revision:
# <name> <weight> <active|inactive>, and a line "latest <weight>" while traffic follows
# the latest revision.
echo "az $*" >> "$STUB_STATE/calls"
value_of() {
  previous=""
  for argument in "$@"; do
    [ "$previous" = "$FLAG" ] && { printf '%s' "$argument"; return; }
    previous=$argument
  done
}
revisions="$STUB_STATE/revisions"
effective() {
  awk '$1 == "latest" { latest = $2; next }
       { name[++n] = $1; weight[n] = $2; state[n] = $3 }
       END { weight[n] += latest; for (i = 1; i <= n; i++) print name[i], weight[i], state[i] }' "$revisions"
}
app=$(FLAG=--name value_of "$@")
case "$1 ${2:-} ${3:-}" in
  "account show "*) ;;
  "acr list "*)
    case " $* " in *loginServer*) echo workshopacr.azurecr.io ;; *) echo workshopacr ;; esac
    ;;
  "acr login "*) ;;
  "containerapp show "*) echo "/subscriptions/0001/resourceGroups/rg-software-factory-workshop/providers/Microsoft.App/containerApps/$app" ;;
  "containerapp revision list")
    effective | awk '$3 == "active" { print $1 "\t" $2 }'
    ;;
  "containerapp revision show")
    revision=$(FLAG=--revision value_of "$@")
    grep -q "^$revision " "$revisions" || { echo "ERROR: revision $revision not found" >&2; exit 3; }
    case " $* " in
      *properties.fqdn*) echo "$revision.example.swedencentral.azurecontainerapps.io" ;;
      *properties.trafficWeight*) effective | awk -v r="$revision" '$1 == r { print $2 }' ;;
      *properties.runningState*) echo Running ;;
      *properties.active*) effective | awk -v r="$revision" '$1 == r { print ($3 == "active") ? "True" : "False" }' ;;
      *) echo "$revision" ;;
    esac
    ;;
  "containerapp revision deactivate")
    revision=$(FLAG=--revision value_of "$@")
    awk -v r="$revision" '$1 == r { $3 = "inactive" } { print }' "$revisions" > "$revisions.new" && mv "$revisions.new" "$revisions"
    ;;
  "containerapp update "*)
    [ -z "${STUB_UPDATE_FAILS:-}" ] || { echo "ERROR: could not create the revision" >&2; exit 1; }
    suffix=$(FLAG=--revision-suffix value_of "$@")
    echo "$app--$suffix 0 active" >> "$revisions"
    ;;
  "containerapp ingress traffic")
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
    if [ -n "${STUB_NO_METRICS:-}" ]; then
      echo '{"value":[{"name":{"value":"Requests"},"timeseries":[]}]}'
    else
      printf '{"value":[{"name":{"value":"Requests"},"timeseries":[{"metadatavalues":[{"name":{"value":"revisionName"},"value":"%s"},{"name":{"value":"statusCodeCategory"},"value":"2xx"}],"data":[{"timeStamp":"2026-12-11T10:04:00Z","total":%s.0}]}]}]}\n' \
        "$revision" "${STUB_REQUESTS:-48}"
    fi
    ;;
  *) echo "az stand-in: unexpected command: $*" >&2; exit 99 ;;
esac
EOF

cat > "$work/bin/dotnet" <<'EOF'
#!/usr/bin/env bash
echo "dotnet $*" >> "$STUB_STATE/calls"
exit 0
EOF

cat > "$work/bin/curl" <<'EOF'
#!/usr/bin/env bash
# Stand-in for curl: the Catalog API of each revision.
format="" url=""
while [ $# -gt 0 ]; do
  case "$1" in
    --write-out) format=$2; shift 2 ;;
    --max-time | -X | -H | --output) shift 2 ;;
    -*) shift ;;
    *) url=$1; shift ;;
  esac
done
echo "curl $url" >> "$STUB_STATE/calls"
host=${url#https://}
revision=${host%%.*}
case "$url" in
  */api/catalog/items*)
    case " ${STUB_UNSORTED_REVISIONS:-} " in
      *" $revision "*) prices='19.5 8.5 12' ;;
      *) prices='8.5 12 19.5' ;;
    esac
    case "$url" in *sort=price-desc*) prices=$(printf '%s\n' $prices | sort -g -r | paste -s -d ' ') ;; esac
    body=$(printf '%s\n' $prices | jq -s -c '{pageIndex: 0, pageSize: 10, count: 3, data: [to_entries[] | {id: (.key + 1), name: "Item \(.key + 1)", price: .value}]}')
    code=200
    ;;
  *) exit 2 ;;
esac
printf '%s' "$body"
[ -n "$format" ] && printf '%b' "${format//%\{http_code\}/$code}"
exit 0
EOF
chmod +x "$work/bin"/*
ws_shim "$work/bin"

# A throwaway repository whose main holds the accepted revision.
repo="$work/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email deploy-test@example.com
git -C "$repo" config user.name deploy-test
git -C "$repo" config core.autocrlf false
echo catalog > "$repo/catalog.txt"
git -C "$repo" add -A
git -C "$repo" commit -q -m "Ticket 7: sort the catalog by price"
accepted=$(git -C "$repo" rev-parse HEAD)
export REVIEW_REPO="$repo"
short=${accepted:0:7}
new_revision="catalog-api--t7-$short"

# Writes the issue as Review left it: its comments hold the merge check's provenance
# with the accepted revision. Usage: issue_json <revision> <label>...
issue_json() {
  local revision=$1
  shift
  local provenance
  provenance=$(printf '### merge-gate, 2026-12-11T10:00:00Z\n\nReview provenance.\n\n```provenance\nactivity: review\ndecision: ready-for-deploy\ncandidate: candidate/7\nrevision: %s\n```\n\nAccepted revision `%s` of `candidate/7`: pull request #12 merged into `main`.' "$revision" "$revision")
  jq -n --arg title "$(tr -d '\r\n' < "$demo/issue/title.txt")" --rawfile body "$demo/issue/body.md" \
    --arg provenance "$provenance" \
    '{number: 7, title: $title, body: $body, labels: ($ARGS.positional | map({name: .})),
      comments: [{author: {login: "factory-bot"}, createdAt: "2026-12-11T10:00:00Z", body: $provenance}]}' \
    --args "$@" > "$FAKE_ISSUE"
}

# Puts catalog-api in Azure as provisioning left it: one revision with all traffic.
fresh_azure() {
  export STUB_STATE="$work/state-$1"
  rm -rf "$STUB_STATE"
  mkdir -p "$STUB_STATE"
  printf 'catalog-api--first 100 active\n' > "$STUB_STATE/revisions"
}

# Runs the deployment activity the way its workflow does: mirror, then apply.
run() {
  local name=$1 step
  local dir="$work/$name"
  rm -rf "$dir"
  mkdir -p "$dir"
  export TRACKER_DIR="$dir/tickets" DEMO_RUNS_DIR="$dir/runs" DEMO_WORK_DIR="$dir/work"
  export FAKE_GH_LOG="$dir/gh.log"
  : > "$FAKE_GH_LOG"
  output=
  code=0
  for step in mirror apply; do
    output+=$(PATH="$work/bin:$PATH" ws_run "$demo/run-activity.sh" "$step" deployment 7 2>&1)$'\n'
    local status=$?
    [ "$status" = 0 ] || code=$status
  done
  calls=$(cat "$FAKE_GH_LOG")
  azure=$(cat "$STUB_STATE/calls" 2> /dev/null)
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

export FAKE_ISSUE="$work/issue.json"

# ---------------------------------------------------------------------------
# A healthy rollout: the accepted revision is built and deployed as a new revision of
# the Catalog API, widens 10, 50, 100 under the standing grants, and the issue closes
# with the rollout evidence on it.

fresh_azure healthy
issue_json "$accepted" ready-for-deploy type:feature size:medium
run healthy
[ "$code" = 0 ] || fail "healthy: a step exited $code: $output"
has "healthy build" "$azure" "dotnet publish"
has "healthy build" "$azure" "src/Catalog.API/Catalog.API.csproj"
has "healthy build" "$azure" "-p:ContainerRepository=catalog-api"
has "healthy deploy" "$azure" "containerapp update --name catalog-api"
has "healthy deploy" "$azure" "--revision-suffix t7-$short"
has "healthy probe" "$azure" "curl https://$new_revision.example.swedencentral.azurecontainerapps.io/api/catalog/items?api-version=2.0&sort=price-asc"
has "healthy" "$calls" "Rolled out. $new_revision has 100% of the traffic."
has "healthy evidence" "$calls" "\"revision\": \"$new_revision\""
has "healthy evidence" "$calls" "\"passed\": 10"
has "healthy grant" "$calls" "under the standing grants \`widen,rollback\`"
has "healthy deployed" "$calls" "Deployed the accepted revision \`$accepted\` as \`$new_revision\`"
has "healthy deployed" "$calls" "DEPLOYED: $new_revision"
has "healthy" "$calls" "gh [issue] [edit] [7] [--remove-label] [ready-for-deploy]"
has "healthy" "$calls" "gh [issue] [close] [7]"
[ "$(line_of '[issue] [comment]')" -lt "$(line_of '[issue] [close]')" ] ||
  fail "healthy: the issue closed before the rollout evidence was posted"
[ "$(line_of '[--remove-label] [ready-for-deploy]')" -lt "$(line_of '[issue] [close]')" ] ||
  fail "healthy: the issue closed before ready-for-deploy was removed"

# Inconclusive evidence: Azure Monitor has not counted the requests yet. The release
# policy holds, the issue stays open on ready-for-deploy, and it says why.
fresh_azure hold
issue_json "$accepted" ready-for-deploy type:feature size:medium
export STUB_NO_METRICS=1
run hold
unset STUB_NO_METRICS
[ "$code" = 0 ] || fail "hold: a step exited $code: $output"
has "hold" "$calls" "Held at 10%."
has "hold" "$calls" "no request count from Azure Monitor"
lacks "hold" "$calls" "[issue] [close]"
lacks "hold" "$calls" "[--remove-label] [ready-for-deploy]"
lacks "hold" "$calls" "[--add-label]"

# Running the workflow again after the hold goes on from the exposure the revision has.
# It does not build or deploy the revision again.
: > "$STUB_STATE/calls"
issue_json "$accepted" ready-for-deploy type:feature size:medium
run hold-again
[ "$code" = 0 ] || fail "hold again: a step exited $code: $output"
lacks "hold again" "$azure" "dotnet publish"
lacks "hold again" "$azure" "containerapp update"
has "hold again" "$calls" "Rolled out. $new_revision has 100% of the traffic."
has "hold again" "$calls" "gh [issue] [close] [7]"

# The probe fails on the new revision: the release policy rolls it back under the
# standing grant. The issue stays open on ready-for-deploy, with the outcome on it.
fresh_azure rollback
issue_json "$accepted" ready-for-deploy type:feature size:medium
export STUB_UNSORTED_REVISIONS="$new_revision"
run rollback
unset STUB_UNSORTED_REVISIONS
[ "$code" = 0 ] || fail "rollback: a step exited $code: $output"
has "rollback" "$calls" "Rolled back. $new_revision had 10% of the traffic"
has "rollback" "$calls" "under the standing grant --auto rollback"
lacks "rollback" "$calls" "[issue] [close]"
lacks "rollback" "$calls" "[--remove-label] [ready-for-deploy]"
grep -q "^catalog-api--first 100 active$" "$STUB_STATE/revisions" || fail "rollback: catalog-api--first does not have all traffic: $(cat "$STUB_STATE/revisions")"
grep -q "^$new_revision 0 inactive$" "$STUB_STATE/revisions" || fail "rollback: $new_revision is still active: $(cat "$STUB_STATE/revisions")"

# The same revision is not deployed again once it was rolled back.
: > "$STUB_STATE/calls"
issue_json "$accepted" ready-for-deploy type:feature size:medium
run rollback-again
lacks "rollback again" "$azure" "containerapp update"
lacks "rollback again" "$azure" "ingress traffic"
has "rollback again" "$output" "needs a new accepted revision"
lacks "rollback again" "$calls" "[edit]"

# The deployment fails, and again after Deploy's retry: escalate to human replaces
# ready-for-deploy, with the three-part record. No traffic moves.
fresh_azure deploy-fails
issue_json "$accepted" ready-for-deploy type:feature size:medium
export STUB_UPDATE_FAILS=1
run deploy-fails
unset STUB_UPDATE_FAILS
[ "$code" = 0 ] || fail "deploy fails: a step exited $code: $output"
has "deploy fails" "$calls" "gh [issue] [edit] [7] [--add-label] [escalate to human] [--remove-label] [ready-for-deploy]"
has "deploy fails" "$calls" "What happened: the deployment of"
has "deploy fails" "$calls" "What was tried:"
has "deploy fails" "$calls" "Decision needed:"
has "deploy fails" "$calls" "2 times"
lacks "deploy fails" "$calls" "[issue] [close]"
grep -q "^catalog-api--first 100 active$" "$STUB_STATE/revisions" || fail "deploy fails: the traffic moved: $(cat "$STUB_STATE/revisions")"

# No accepted revision on the issue: escalate, deploy nothing.
fresh_azure no-revision
issue_json "not-a-revision" ready-for-deploy type:feature size:medium
run no-revision
has "no revision" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-deploy]"
has "no revision" "$calls" "names no accepted revision"
lacks "no revision" "$azure" "containerapp update"

# An accepted revision that is not on main: escalate, deploy nothing.
fresh_azure not-on-main
git -C "$repo" checkout -q -b elsewhere
echo other >> "$repo/catalog.txt"
git -C "$repo" commit -q -a -m elsewhere
elsewhere=$(git -C "$repo" rev-parse HEAD)
git -C "$repo" checkout -q main
issue_json "$elsewhere" ready-for-deploy type:feature size:medium
run not-on-main
has "not on main" "$calls" "[--add-label] [escalate to human] [--remove-label] [ready-for-deploy]"
has "not on main" "$calls" "is not on \`main\`"
lacks "not on main" "$azure" "containerapp update"

# A category the deploy policy does not name waits for a developer.
fresh_azure other-category
issue_json "$accepted" ready-for-deploy type:bug size:small
run other-category
[ -z "$calls" ] || fail "other category: GitHub was called: $calls"
[ -z "$azure" ] || fail "other category: Azure was called: $azure"
has "other category" "$output" "feature/medium"

# An escalated issue, and one that is not on ready-for-deploy, are left alone.
for labels in "ready-for-deploy|escalate to human" "ready-for-review"; do
  fresh_azure not-eligible
  IFS='|' read -r -a list <<< "$labels"
  issue_json "$accepted" "${list[@]}" type:feature size:medium
  run not-eligible
  [ -z "$calls" ] || fail "not eligible ($labels): GitHub was called: $calls"
  [ -z "$azure" ] || fail "not eligible ($labels): Azure was called: $azure"
done

# ---------------------------------------------------------------------------
# The catalog probe passes on items in ascending price and fails on any other order.

export STUB_STATE="$work/state-probe"
mkdir -p "$STUB_STATE"
probe_output=$(PATH="$work/bin:$PATH" ws_run "$demo/catalog-probe.sh" --url https://catalog-api--new.example.swedencentral.azurecontainerapps.io --timeout 0)
[ $? = 0 ] || fail "probe: did not pass on sorted items: $probe_output"
has "probe" "$probe_output" "PASS: "
has "probe" "$probe_output" "prices 8.5, 12, 19.5"
probe_output=$(STUB_UNSORTED_REVISIONS=catalog-api--old PATH="$work/bin:$PATH" ws_run "$demo/catalog-probe.sh" --url https://catalog-api--old.example.swedencentral.azurecontainerapps.io --timeout 0)
[ $? = 1 ] || fail "probe: did not fail on unsorted items: $probe_output"
has "probe" "$probe_output" "FAIL: "
printf 'catalog-api--old 100 active\n' > "$STUB_STATE/revisions"
probe_output=$(PATH="$work/bin:$PATH" ws_run "$demo/catalog-probe.sh" --revision catalog-api--old --print-url)
has "probe address" "$probe_output" "https://catalog-api--old.example.swedencentral.azurecontainerapps.io"

# ---------------------------------------------------------------------------
# The deploy policy rolls out feature/medium and nothing else, with both grants.

policy=$(tr -d '\r' < "$demo/policy/deploy-policy.yml")
[ "$(printf '%s\n' "$policy" | grep -c '^auto-deploy:')" = 1 ] || fail "deploy policy: expected one auto-deploy category"
printf '%s\n' "$policy" | grep -q -x 'auto-deploy: feature/medium' || fail "deploy policy: feature/medium is not rolled out by itself"
printf '%s\n' "$policy" | grep -q -x 'grants: widen, rollback' || fail "deploy policy: the grants are not widen and rollback"
printf '%s\n' "$policy" | grep -q -x 'steps: 10, 50, 100' || fail "deploy policy: the steps are not 10, 50 and 100"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "demo deploy tests passed"
