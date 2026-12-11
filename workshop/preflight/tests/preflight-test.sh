#!/usr/bin/env bash
# Tests preflight through its command line: the lines it prints and its exit code.
# Run from anywhere: bash workshop/preflight/tests/preflight-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The tests need no .NET, Aspire or Docker. They put stand-ins for dotnet, aspire,
# docker, curl and copilot first on the PATH, and each test sets the environment
# the stand-ins report: the SDK version, the images in the daemon, whether the
# AppHost comes up.

set -u
cd "$(dirname "$0")/../../.." || exit 1

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
stubs="$work/bin"
mkdir -p "$stubs"

cat > "$stubs/dotnet" <<'STUB'
#!/usr/bin/env bash
echo "${STUB_DOTNET_VERSION:-11.0.101}"
STUB

cat > "$stubs/aspire" <<'STUB'
#!/usr/bin/env bash
case "$1" in
  --version) echo "${STUB_ASPIRE_VERSION:-17.0.0}" ;;
  start)
    [ -z "${STUB_ASPIRE_START_FAILS:-}" ] || exit 1
    [ -n "${STUB_APPHOST_BROKEN:-}" ] || touch "$STUB_STATE/apphost-running"
    ;;
  wait) [ -e "$STUB_STATE/apphost-running" ] ;;
  stop) rm -f "$STUB_STATE/apphost-running" ;;
esac
STUB

cat > "$stubs/docker" <<'STUB'
#!/usr/bin/env bash
case "$1 ${2:-}" in
  "info "*) [ -z "${STUB_DOCKER_DOWN:-}" ] ;;
  "image inspect")
    case " $STUB_DOCKER_IMAGES " in *" $3 "*) exit 0 ;; esac
    exit 1 ;;
esac
STUB

cat > "$stubs/curl" <<'STUB'
#!/usr/bin/env bash
for argument in "$@"; do
  case "$argument" in http*) echo "$argument" >> "$STUB_STATE/curl-urls" ;; esac
done
if [ -e "$STUB_STATE/apphost-running" ]; then printf 200; else printf 000; exit 7; fi
STUB

cat > "$stubs/copilot" <<'STUB'
#!/usr/bin/env bash
echo "$*" >> "$STUB_STATE/copilot-calls"
STUB
chmod +x "$stubs"/*

all_images="ankane/pgvector:latest rabbitmq:4.4 redis:8.10 mcr.microsoft.com/dotnet/nightly/yarp:2.3-preview mcr.microsoft.com/azurelinux/base/core:3.0"

# Runs preflight in a fresh, healthy stand-in container. Arguments are VAR=value
# pairs that change it. Leaves the output in $output and the exit code in $code.
run_preflight() {
  state="$work/state"
  rm -rf "$state"
  mkdir -p "$state"
  [ -n "${apphost_already_running:-}" ] && touch "$state/apphost-running"
  output=$(env PATH="$stubs:$PATH" STUB_STATE="$state" STUB_DOCKER_IMAGES="$all_images" \
    PREFLIGHT_DETAILS_DIR="$work/details" "$@" bash workshop/preflight/preflight.sh 2> /dev/null)
  code=$?
}

# A healthy container passes: one PASS line per check, exit code 0.
run_preflight
[ "$code" -eq 0 ] || fail "healthy container: exit code $code, expected 0"
for check in dotnet aspire docker eshop-images web-app; do
  echo "$output" | grep -q "^PASS $check: " || fail "healthy container: no PASS line for $check"
done
[ "$(echo "$output" | wc -l)" -eq 5 ] || fail "healthy container: expected 5 lines, one per check, got: $output"

# An image missing from the daemon fails the run. The line names the check and the image.
run_preflight STUB_DOCKER_IMAGES="ankane/pgvector:latest rabbitmq:4.4 mcr.microsoft.com/dotnet/nightly/yarp:2.3-preview mcr.microsoft.com/azurelinux/base/core:3.0"
[ "$code" -ne 0 ] || fail "missing image: exit code 0, expected non-zero"
echo "$output" | grep "^FAIL eshop-images: " | grep -q -F "redis:8.10" ||
  fail "missing image: no FAIL line for eshop-images that names redis:8.10, got: $output"
[ "$(echo "$output" | grep -c "^PASS ")" -eq 4 ] || fail "missing image: the other four checks should pass, got: $output"

# A web app that does not answer fails the run. The line names the check.
run_preflight STUB_APPHOST_BROKEN=1
[ "$code" -ne 0 ] || fail "web app down: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL web-app: " || fail "web app down: no FAIL line for web-app, got: $output"
[ "$(echo "$output" | grep -c "^PASS ")" -eq 4 ] || fail "web app down: the other four checks should pass, got: $output"

# An AppHost that does not start fails the run. The line names the check.
run_preflight STUB_ASPIRE_START_FAILS=1
[ "$code" -ne 0 ] || fail "AppHost does not start: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL web-app: the AppHost did not start" ||
  fail "AppHost does not start: no FAIL line for web-app that says so, got: $output"

# Preflight leaves the AppHost as it found it: stopped if preflight started it,
# running if the participant had it running.
run_preflight
[ ! -e "$state/apphost-running" ] || fail "AppHost was stopped before preflight and is running after it"
apphost_already_running=1 run_preflight
[ "$code" -eq 0 ] || fail "AppHost already running: exit code $code, expected 0"
[ -e "$state/apphost-running" ] || fail "AppHost was running before preflight and is stopped after it"

# A container without the .NET 11 SDK fails the dotnet check.
run_preflight STUB_DOTNET_VERSION=10.0.115
[ "$code" -ne 0 ] || fail ".NET 10 only: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL dotnet: " || fail ".NET 10 only: no FAIL line for dotnet, got: $output"

# A Docker daemon that does not answer fails the docker check.
run_preflight STUB_DOCKER_DOWN=1 STUB_DOCKER_IMAGES=
[ "$code" -ne 0 ] || fail "Docker down: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL docker: " || fail "Docker down: no FAIL line for docker, got: $output"

# Preflight calls no model: it never runs copilot, and every HTTP request goes to localhost.
run_preflight
[ ! -e "$state/copilot-calls" ] || fail "preflight ran copilot: $(cat "$state/copilot-calls")"
[ -s "$state/curl-urls" ] || fail "the stand-in curl recorded no request, so the next test proves nothing"
if grep -v -q '^http://localhost[:/]' "$state/curl-urls"; then
  fail "preflight sent a request outside localhost: $(grep -v '^http://localhost[:/]' "$state/curl-urls")"
fi

# A later ticket adds a check by adding a script to checks/. The script's last line
# of output is its message. Exit code 0 is PASS, 77 is SKIP, anything else is FAIL.
# A skipped check does not fail the run.
copy="$work/copy"
mkdir -p "$copy/workshop" "$copy/.devcontainer"
cp -r workshop/preflight "$copy/workshop/preflight"
cp .devcontainer/eshop-images.txt "$copy/.devcontainer/"
cp global.json "$copy/"
printf '%s\n' 'echo "the Azure lane is off in workshop/config.yml"' 'exit 77' \
  > "$copy/workshop/preflight/checks/60-azure.sh"
cd "$copy" && run_preflight
cd "$OLDPWD" || exit 1
[ "$code" -eq 0 ] || fail "skipped check: exit code $code, expected 0"
echo "$output" | grep -q -x "SKIP azure: the Azure lane is off in workshop/config.yml" ||
  fail "skipped check: no SKIP line for azure, got: $output"
printf '%s\n' 'echo "the tracker did not answer"' 'exit 1' > "$copy/workshop/preflight/checks/70-tracker.sh"
cd "$copy" && run_preflight
cd "$OLDPWD" || exit 1
[ "$code" -ne 0 ] || fail "added failing check: exit code 0, expected non-zero"
echo "$output" | grep -q -x "FAIL tracker: the tracker did not answer" ||
  fail "added failing check: no FAIL line for tracker, got: $output"

# What a failing check writes to standard error is kept in a file, and the FAIL line says where.
printf '%s\n' 'echo "connection refused on port 443" >&2' 'echo "the tracker did not answer"' 'exit 1' \
  > "$copy/workshop/preflight/checks/70-tracker.sh"
cd "$copy" && run_preflight
cd "$OLDPWD" || exit 1
echo "$output" | grep -q -x -F "FAIL tracker: the tracker did not answer. Details: $work/details/tracker.txt" ||
  fail "details: the FAIL line does not name the details file, got: $output"
grep -q -F "connection refused on port 443" "$work/details/tracker.txt" 2> /dev/null ||
  fail "details: $work/details/tracker.txt does not hold what the check wrote to standard error"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "preflight tests passed"
