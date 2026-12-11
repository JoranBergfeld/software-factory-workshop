#!/usr/bin/env bash
# Tests the reader of workshop/config.yml, workshop/setup/config.sh and config.ps1, and
# that the scripts that read the configuration read it through them.
# Run from anywhere: bash workshop/setup/tests/config-test.sh
# With WORKSHOP_SHELL=pwsh it dot-sources config.ps1 instead of sourcing config.sh.
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.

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

# Runs one reader function in the shell of the test run: entries <file>,
# setting <file> <key> or lane-on <file> <lane>. Leaves the output in $out and the
# exit code in $status.
reader() {
  local name=$1
  shift
  case "$(ws_shell)" in
    bash)
      out=$(bash -c '. workshop/setup/config.sh; "$@"' reader "ws_config_${name//-/_}" "$@" 2>&1)
      ;;
    pwsh)
      local function
      case "$name" in
        entries) function=Get-WorkshopConfigEntries ;;
        setting) function=Get-WorkshopConfigSetting ;;
        lane-on) function=Test-WorkshopConfigLane ;;
      esac
      out=$(CONFIG_READER="$PWD/workshop/setup/config.ps1" pwsh -NoLogo -NoProfile -File "$work/reader.ps1" "$function" "$@" 2>&1)
      ;;
  esac
  status=$?
}

tab=$(printf '\t')
# The PowerShell runner: dot-sources the reader, calls one function and prints its lines,
# or exits 0 or 1 for a function that returns true or false.
cat > "$work/reader.ps1" <<'PS1'
. $env:CONFIG_READER
$function, $rest = $args
$rest = @($rest)
$result = & $function @rest
if ($result -is [bool]) { if ($result) { exit 0 } else { exit 1 } }
foreach ($line in $result) { [Console]::Out.Write("$line`n") }
PS1
cat > "$work/config.yml" <<'YAML'
# A comment.
tracker: jira
tracker-token-variable: JIRA_MCP_AUTH
site: example.atlassian.net
remote: none
lanes:
  azure: true
  playwright-mcp: false
labels:
  field: labels
  map:
    "needs-triage": "needs-triage"
    "escalate to human": "escalate-to-human"
YAML
printf 'remote: github\r\nlanes:\r\n  hosted-review: true\r\n' > "$work/crlf.yml"
cat > "$work/no-field.yml" <<'YAML'
tracker: markdown
labels:
  field: none
YAML

expected="setting${tab}tracker${tab}jira
setting${tab}tracker-token-variable${tab}JIRA_MCP_AUTH
setting${tab}site${tab}example.atlassian.net
setting${tab}remote${tab}none
lane${tab}azure${tab}true
lane${tab}playwright-mcp${tab}false
field${tab}labels${tab}
map${tab}needs-triage${tab}needs-triage
map${tab}escalate to human${tab}escalate-to-human"
reader entries "$work/config.yml"
[ "$status" = 0 ] || fail "entries exited $status: $out"
[ "$out" = "$expected" ] || fail "entries printed:
$out"

reader entries "$work/crlf.yml"
[ "$out" = "setting${tab}remote${tab}github
lane${tab}hosted-review${tab}true" ] || fail "entries of a file with CRLF line endings printed: $out"
reader entries "$work/no-field.yml"
[ "$out" = "setting${tab}tracker${tab}markdown" ] || fail "entries printed a field of none: $out"
reader entries "$work/no-such-file.yml"
[ "$status" = 0 ] && [ -z "$out" ] || fail "entries of a missing file printed '$out' and exited $status"

reader setting "$work/config.yml" tracker
[ "$out" = jira ] || fail "setting tracker printed '$out'"
reader setting "$work/config.yml" project
[ -z "$out" ] || fail "setting of a key the file lacks printed '$out'"
reader setting "$work/no-such-file.yml" tracker
[ -z "$out" ] || fail "setting of a missing file printed '$out'"

reader lane-on "$work/config.yml" azure
[ "$status" = 0 ] || fail "lane-on azure exited $status: $out"
reader lane-on "$work/config.yml" playwright-mcp
[ "$status" = 1 ] || fail "lane-on for a lane that is off exited $status: $out"
reader lane-on "$work/config.yml" hosted-review
[ "$status" = 1 ] || fail "lane-on for a lane the file lacks exited $status: $out"
reader lane-on "$work/crlf.yml" hosted-review
[ "$status" = 0 ] || fail "lane-on in a file with CRLF line endings exited $status: $out"
reader lane-on "$work/no-such-file.yml" azure
[ "$status" = 1 ] || fail "lane-on with a missing file exited $status: $out"

# lane-on reads the configuration through the reader.
WORKSHOP_CONFIG="$work/config.yml" ws_run workshop/preflight/lane-on.sh azure
[ "$?" = 0 ] || fail "lane-on.sh azure is off"
WORKSHOP_CONFIG="$work/config.yml" ws_run workshop/preflight/lane-on.sh playwright-mcp
[ "$?" = 1 ] || fail "lane-on.sh playwright-mcp is on"

# Every script that reads the configuration reads it through the reader, in both versions.
for script in workshop/tracker/tracker workshop/preflight/lane-on workshop/preflight/checks/60-tracker; do
  grep -q 'setup/config\.sh' "$script.sh" || fail "$script.sh does not read the configuration through setup/config.sh"
  grep -q 'setup/config\.ps1' "$script.ps1" || fail "$script.ps1 does not read the configuration through setup/config.ps1"
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "configuration reader tests passed"
