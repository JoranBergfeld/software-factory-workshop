#!/usr/bin/env bash
# Tests the starter deployment script of the Azure walkthrough through its command
# line: the lines it prints, its exit codes and the traffic it leaves behind.
# Run from anywhere: bash workshop/deploy/deployment/tests/deploy-revision-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The tests need no Azure subscription, .NET or Docker. They put stand-ins for az
# and dotnet first on the PATH. The az stand-in keeps a model of ordering-api's
# revisions in a state folder: one line per revision with its name, its traffic
# weight and whether it is active. The dotnet stand-in keeps a copy of the
# checkout code it was asked to build, so a test can see which change was built.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
. workshop/test-helpers.sh
script=workshop/deploy/deployment/samples/deploy-revision.sh
seed=workshop/deploy/deployment/seed
handler=src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs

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
case "$1 ${2:-} ${3:-}" in
  "account show "*)
    [ -z "${STUB_NOT_SIGNED_IN:-}" ] || { echo "Please run 'az login' to setup account." >&2; exit 1; }
    ;;
  "acr list "*)
    case " $* " in
      *loginServer*) echo workshopacr.azurecr.io ;;
      *) echo workshopacr ;;
    esac
    ;;
  "acr login "*) ;;
  "containerapp revision list")
    # A weight on the latest revision counts for the revision created last.
    awk '$1 == "latest" { latest = $2; next }
         { name[++n] = $1; weight[n] = $2; state[n] = $3 }
         END { weight[n] += latest; for (i = 1; i <= n; i++) if (state[i] == "active") print name[i] "\t" weight[i] }' "$revisions"
    ;;
  "containerapp revision show")
    revision=$(FLAG=--revision value_of "$@")
    grep -q "^$revision " "$revisions" || exit 3
    if [ -n "${STUB_REVISION_FAILS:-}" ]; then echo Failed; else echo Running; fi
    ;;
  "containerapp revision deactivate")
    revision=$(FLAG=--revision value_of "$@")
    awk -v r="$revision" '$1 == r { $3 = "inactive" } { print }' "$revisions" > "$revisions.new" && mv "$revisions.new" "$revisions"
    ;;
  "containerapp update "*)
    [ -z "${STUB_UPDATE_FAILS:-}" ] || exit 1
    suffix=$(FLAG=--revision-suffix value_of "$@")
    image=$(FLAG=--image value_of "$@")
    echo "$image" > "$STUB_STATE/image"
    # In multiple revision mode a new revision gets no traffic unless a weight
    # follows the latest revision. Then it takes that weight from the others.
    if grep -q '^latest ' "$revisions"; then
      awk '$1 != "latest" { $2 = 0 } { print }' "$revisions" > "$revisions.new" && mv "$revisions.new" "$revisions"
      echo "ordering-api--$suffix 100 active" >> "$revisions"
    else
      echo "ordering-api--$suffix 0 active" >> "$revisions"
    fi
    ;;
  "containerapp ingress traffic")
    [ -z "${STUB_TRAFFIC_FAILS:-}" ] || exit 1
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
        [ "$weight" = 0 ] && { grep -v '^latest ' "$revisions" > "$revisions.new"; mv "$revisions.new" "$revisions"; }
        continue
      fi
      awk -v r="$name" -v w="$weight" '$1 == r { $2 = w } { print }' "$revisions" > "$revisions.new" && mv "$revisions.new" "$revisions"
    done
    sum=$(awk '$1 != "latest" { s += $2 } END { print s + 0 }' "$revisions")
    [ "$sum" = 100 ] || { echo "the traffic weights add up to $sum, not 100" >&2; exit 1; }
    ;;
  *) echo "az stand-in: unexpected command: $*" >&2; exit 99 ;;
esac
STUB

cat > "$stubs/dotnet" <<'STUB'
#!/usr/bin/env bash
echo "dotnet $*" >> "$STUB_STATE/calls"
[ -z "${STUB_BUILD_FAILS:-}" ] || exit 1
project=$2
cp "$(dirname "$project")/Application/Commands/CreateOrderDraftCommandHandler.cs" "$STUB_STATE/built-handler.cs"
STUB
chmod +x "$stubs"/*
# pwsh on Windows does not run an extensionless stand-in: copy the PowerShell runner beside each one.
for stub in "$stubs"/*; do case $stub in *.ps1) ;; *) cp workshop/azure/tests/stubs/stand-in.ps1 "$stub.ps1" ;; esac; done

# The environment after provisioning: one revision, ordering-api--first, which
# holds all traffic through the latest-revision rule Aspire leaves behind.
fresh_state() {
  state="$work/state"
  rm -rf "$state"
  mkdir -p "$state"
  printf '%s\n' 'latest 100 active' 'ordering-api--first 0 active' > "$state/revisions"
}
run() {
  settings=()
  while [ "$#" -gt 0 ] && [ "$1" != -- ]; do
    settings+=("$1")
    shift
  done
  [ "${1:-}" = -- ] && shift
  output=$(
    [ "${#settings[@]}" -eq 0 ] || export "${settings[@]}"
    PATH="$stubs:$PATH" STUB_STATE="$state" ws_run "$script" "$@" 2>&1
  )
  code=$?
}
expect_code() {
  [ "$code" = "$1" ] || fail "$2: exit code $code, expected $1. Output: $output"
}
expect_last() {
  printf '%s\n' "$output" | tail -n 1 | grep -q -E "$1" || fail "$2: the last line does not match '$1'. Output: $output"
}
weight_of() {
  awk -v r="$1" '$1 == r { print $2 }' "$state/revisions"
}
expect_weight() {
  [ "$(weight_of "$1")" = "$2" ] || fail "$3: $1 has weight '$(weight_of "$1")', expected $2. Revisions: $(tr '\n' ';' < "$state/revisions")"
}

# The prepared revision is built with its change and deployed next to the
# revision that serves, with no traffic yet.
fresh_state
run -- deploy --suffix note --change "$seed/free-delivery-note.patch"
expect_code 0 "deploy"
expect_last '^DEPLOYED: ordering-api--note, image workshopacr\.azurecr\.io/ordering-api:note, 0% of traffic; ordering-api--first keeps 100%$' "deploy"
expect_weight ordering-api--note 0 "deploy"
expect_weight ordering-api--first 100 "deploy"
grep -q '^latest ' "$state/revisions" && fail "deploy: traffic still follows the latest revision"
grep -q -F 'public string Note { get; init; } = "Free delivery on this order";' "$state/built-handler.cs" 2> /dev/null ||
  fail "deploy: the image was not built with the change in free-delivery-note.patch"
[ "$(cat "$state/image" 2> /dev/null)" = workshopacr.azurecr.io/ordering-api:note ] || fail "deploy: the new revision does not run the new image"
git diff --quiet -- "$handler" || fail "deploy: the change was applied to the working tree"

# --source builds another commit, from DEPLOY_REPOSITORY, and --project another project.
# The instructor demonstration deploys its accepted revision this way.
source_repo="$work/source"
mkdir -p "$source_repo/src/Other.API/Application/Commands"
git -C "$source_repo" init -q
git -C "$source_repo" config core.autocrlf false
echo '// the accepted revision' > "$source_repo/src/Other.API/Application/Commands/CreateOrderDraftCommandHandler.cs"
echo '<Project />' > "$source_repo/src/Other.API/Other.API.csproj"
git -C "$source_repo" add -A
git -C "$source_repo" -c user.name=test -c user.email=test@example.com commit -q -m accepted
accepted=$(git -C "$source_repo" rev-parse HEAD)
echo '// a later commit' > "$source_repo/src/Other.API/Application/Commands/CreateOrderDraftCommandHandler.cs"
git -C "$source_repo" -c user.name=test -c user.email=test@example.com commit -q -a -m later
repo_setting=$source_repo
command -v cygpath > /dev/null 2>&1 && repo_setting=$(cygpath -m "$source_repo")
fresh_state
run DEPLOY_REPOSITORY="$repo_setting" -- deploy --suffix accepted --source "$accepted" --project src/Other.API/Other.API.csproj
expect_code 0 "deploy from another commit"
printf '%s\n' "$output" | grep -q -x -F "2/4 building src/Other.API/Other.API.csproj at $accepted" ||
  fail "deploy from another commit: no build line for the project and commit. Output: $output"
grep -q -x -F '// the accepted revision' "$state/built-handler.cs" 2> /dev/null ||
  fail "deploy from another commit: the build did not have the accepted revision's code"
grep -q -E 'src[/\\]Other\.API[/\\]Other\.API\.csproj' "$state/calls" || fail "deploy from another commit: dotnet did not build src/Other.API/Other.API.csproj"
expect_last '^DEPLOYED: ordering-api--accepted, ' "deploy from another commit"

fresh_state
run DEPLOY_REPOSITORY="$repo_setting" -- deploy --suffix missing --source 0000000000000000000000000000000000000000
expect_code 3 "deploy from a commit that does not exist"
expect_last '^NOT DEPLOYED: 0000000000000000000000000000000000000000 is not a commit of ' "deploy from a commit that does not exist"
grep -q 'containerapp update' "$state/calls" && fail "deploy from a commit that does not exist: a revision was created"

# Without --change the script builds the committed code.
fresh_state
run -- deploy --suffix again
expect_code 0 "deploy without a change"
grep -q -F 'public string Note' "$state/built-handler.cs" 2> /dev/null && fail "deploy without a change: the build had a change in it"

# Traffic moves between the two revisions in steps, and back.
run -- traffic --revision ordering-api--again --weight 10
expect_code 0 "traffic 10"
expect_last '^TRAFFIC: ordering-api--again 10%, ordering-api--first 90%$' "traffic 10"
expect_weight ordering-api--again 10 "traffic 10"
expect_weight ordering-api--first 90 "traffic 10"
run -- traffic --revision ordering-api--again --weight 100
expect_code 0 "traffic 100"
expect_last '^TRAFFIC: ordering-api--again 100%, ordering-api--first 0%$' "traffic 100"
expect_weight ordering-api--first 0 "traffic 100"
# The revision that served before stays active as a target to recover to.
grep -q '^ordering-api--first 0 active$' "$state/revisions" || fail "traffic 100: ordering-api--first was deactivated"

# Roll back: the previous revision gets all traffic and the new one is deactivated.
fresh_state
run -- deploy --suffix estimate --change "$seed/delivery-estimate.patch"
run -- traffic --revision ordering-api--estimate --weight 10
run -- rollback --revision ordering-api--estimate
expect_code 0 "rollback"
expect_last '^ROLLED BACK: ordering-api--first 100%, ordering-api--estimate 0% and deactivated$' "rollback"
expect_weight ordering-api--first 100 "rollback"
grep -q '^ordering-api--estimate 0 inactive$' "$state/revisions" || fail "rollback: ordering-api--estimate is still active"

# Rolling back with no other revision to go back to changes nothing.
printf '%s\n' 'ordering-api--estimate 100 active' 'ordering-api--first 0 inactive' > "$state/revisions"
run -- rollback --revision ordering-api--estimate
expect_code 3 "rollback with nothing to go back to"
expect_last '^NOT ROLLED BACK: ' "rollback with nothing to go back to"
expect_weight ordering-api--estimate 100 "rollback with nothing to go back to"

# Failures.
fresh_state
run STUB_NOT_SIGNED_IN=1 -- deploy --suffix note
expect_code 2 "not signed in"
expect_last '^NOT SIGNED IN' "not signed in"

fresh_state
run STUB_BUILD_FAILS=1 -- deploy --suffix note --change "$seed/free-delivery-note.patch"
expect_code 3 "failed build"
expect_last '^NOT DEPLOYED: ' "failed build"
grep -q 'containerapp update' "$state/calls" && fail "failed build: a revision was created"

fresh_state
run STUB_REVISION_FAILS=1 -- deploy --suffix note --timeout 2
expect_code 3 "revision that does not start"
expect_last '^NOT DEPLOYED: ordering-api--note ' "revision that does not start"
expect_weight ordering-api--first 100 "revision that does not start"

fresh_state
printf 'not a patch\n' > "$work/broken.patch"
run -- deploy --suffix note --change "$work/broken.patch"
expect_code 3 "change that does not apply"
expect_last '^NOT DEPLOYED: ' "change that does not apply"

fresh_state
run -- deploy --suffix note
run STUB_TRAFFIC_FAILS=1 -- traffic --revision ordering-api--note --weight 10
expect_code 3 "traffic change that fails"
expect_last '^TRAFFIC NOT CHANGED: ' "traffic change that fails"

run -- traffic --revision ordering-api--note --weight 150
expect_code 64 "weight over 100"
run -- deploy
expect_code 64 "deploy without --suffix"
run -- launch
expect_code 64 "unknown command"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "deploy revision tests passed"
