#!/usr/bin/env bash
# Tests workshop setup through its command line.
# Run from anywhere: bash workshop/setup/tests/setup-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# Each run of setup writes into its own empty folder, set with SETUP_ROOT, and runs a
# stand-in for preflight, set with SETUP_PREFLIGHT. No test runs the real preflight.

set -u
cd "$(dirname "$0")/../../.." || exit 1

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# A preflight stand-in that passes. It records whether the configuration existed when it ran.
cat > "$work/preflight-pass.sh" <<'STUB'
[ -f "$SETUP_ROOT/workshop/config.yml" ] && echo "config present" > "$SETUP_ROOT/preflight-saw"
echo "PASS dotnet: .NET SDK 11.0.101"
exit 0
STUB
cat > "$work/preflight-fail.sh" <<'STUB'
echo "FAIL docker: the Docker daemon does not answer"
exit 1
STUB

# Runs setup into a new folder named after its first argument. The rest are setup's arguments.
# Leaves the folder in $root, the output in $out and the exit code in $status.
run_setup() {
  root="$work/$1"
  shift
  mkdir -p "$root"
  out=$(SETUP_ROOT="$root" SETUP_PREFLIGHT="${preflight:-$work/preflight-pass.sh}" bash workshop/setup/setup.sh "$@" 2>&1)
  status=$?
}
config_value() { grep -E "^$1:" "$root/workshop/config.yml" | sed -E "s/^$1:[[:space:]]*//"; }

# With every default accepted: local Markdown, no remote, no optional lanes.
run_setup defaults
[ "$status" = 0 ] || fail "setup with defaults exited $status: $out"
[ -f "$root/workshop/config.yml" ] || fail "setup with defaults wrote no workshop/config.yml"
[ "$(config_value tracker)" = markdown ] || fail "the default tracker is '$(config_value tracker)', expected markdown"
[ "$(config_value remote)" = none ] || fail "the default remote is '$(config_value remote)', expected none"
for lane in azure playwright-mcp hosted-review; do
  grep -q -x -F "  $lane: false" "$root/workshop/config.yml" || fail "the default configuration does not record $lane: false"
done
[ "$(cat "$root/.github/mcp.json")" = '{ "mcpServers": {} }' ] ||
  fail "the default MCP configuration is not empty: $(cat "$root/.github/mcp.json")"

# The Markdown tracker's label mapping holds every state label, each stored as itself in the labels field.
grep -q -x -F "  field: labels" "$root/workshop/config.yml" || fail "the default configuration does not map labels onto the labels field"
for label in needs-triage needs-info ready-for-classification size:small size:medium size:large \
  ready-for-spec ready-for-build ready-for-review ready-for-deploy "escalate to human"; do
  grep -q -x -F "    \"$label\": \"$label\"" "$root/workshop/config.yml" || fail "the default label mapping has no line for $label"
done

# The checkpoint ships the configuration that setup writes with every default.
diff -q "$root/workshop/config.yml" workshop/config.yml > /dev/null ||
  fail "workshop/config.yml in the checkpoint differs from what setup writes with every default"
diff -q "$root/.github/mcp.json" .github/mcp.json > /dev/null ||
  fail ".github/mcp.json in the checkpoint differs from what setup writes with every default"

# Preflight runs last, after the configuration is written, and setup reports its result.
[ -f "$root/preflight-saw" ] || fail "preflight ran before workshop/config.yml was written"
case "$out" in
  *"PASS dotnet: .NET SDK 11.0.101"*) ;;
  *) fail "setup did not show preflight's lines: $out" ;;
esac
[ "$(printf '%s\n' "$out" | tail -n 1)" = "Preflight passed. Setup is done." ] ||
  fail "the last line of setup is '$(printf '%s\n' "$out" | tail -n 1)', expected the preflight result"

preflight="$work/preflight-fail.sh" run_setup preflight-fails
[ "$status" = 1 ] || fail "setup exited $status when preflight failed, expected 1"
case "$(printf '%s\n' "$out" | tail -n 1)" in
  "Preflight failed."*) ;;
  *) fail "the last line of setup does not say that preflight failed: $out" ;;
esac
[ -f "$root/workshop/config.yml" ] || fail "a failed preflight left no workshop/config.yml"

# No secret reaches a file. A token is named by its environment variable and read from it at run time.
secrets="ghp_secret0000000000 github_pat_secret11111 ado-secret-22222 jira-secret-33333"
for tracker in github azure-devops jira; do
  organization=()
  [ "$tracker" = azure-devops ] && organization=(--organization contoso)
  GITHUB_MCP_TOKEN=ghp_secret0000000000 GH_TOKEN=github_pat_secret11111 \
    ADO_MCP_AUTH_TOKEN=ado-secret-22222 JIRA_MCP_AUTH=jira-secret-33333 \
    run_setup "secret-$tracker" --tracker "$tracker" "${organization[@]}" --remote github --lanes azure,playwright-mcp,hosted-review
  [ "$status" = 0 ] || fail "setup with the $tracker tracker exited $status: $out"
  for secret in $secrets; do
    grep -q -F "$secret" "$root/workshop/config.yml" && fail "workshop/config.yml holds a secret for the $tracker tracker"
    grep -q -F "$secret" "$root/.github/mcp.json" && fail ".github/mcp.json holds a secret for the $tracker tracker"
  done
  variable=$(config_value tracker-token-variable)
  grep -q -F "\${$variable}" "$root/.github/mcp.json" || fail ".github/mcp.json does not read the $tracker token from \${$variable}"
  case "$out" in
    *"Set the environment variable $variable"*) ;;
    *) fail "setup with the $tracker tracker does not name the variable to set: $out" ;;
  esac
  # A hosted choice is recorded, and setup says that its label mapping is not available yet.
  [ "$(config_value tracker)" = "$tracker" ] || fail "the $tracker tracker was recorded as '$(config_value tracker)'"
  grep -q -x -F "  field: none" "$root/workshop/config.yml" || fail "the $tracker tracker has a label mapping"
  case "$out" in
    *"label mapping for $tracker is not available yet"*) ;;
    *) fail "setup with the $tracker tracker does not say its mapping is not available yet" ;;
  esac
  if [ "$tracker" = azure-devops ]; then
    [ "$(config_value organization)" = contoso ] || fail "the Azure DevOps organization was not recorded"
  fi
done

# The optional lanes are recorded and their MCP servers are configured.
run_setup lanes --lanes playwright-mcp,azure
[ "$status" = 0 ] || fail "setup with two optional lanes exited $status: $out"
grep -q -x -F "  azure: true" "$root/workshop/config.yml" || fail "the azure lane is not recorded as on"
grep -q -x -F "  playwright-mcp: true" "$root/workshop/config.yml" || fail "the playwright-mcp lane is not recorded as on"
grep -q -x -F "  hosted-review: false" "$root/workshop/config.yml" || fail "the hosted-review lane is recorded as on"
grep -q -F '"playwright":' "$root/.github/mcp.json" || fail ".github/mcp.json has no playwright server"
grep -q -F '"azure":' "$root/.github/mcp.json" || fail ".github/mcp.json has no azure server"
if command -v jq > /dev/null; then
  jq -e '.mcpServers | length == 2' "$root/.github/mcp.json" > /dev/null || fail ".github/mcp.json is not valid JSON with two servers"
fi

# A remote on another host is recorded as none.
run_setup gitlab --remote gitlab
[ "$(config_value remote)" = none ] || fail "a gitlab remote was recorded as '$(config_value remote)', expected none"
run_setup azure-repos --remote azure-repos
[ "$(config_value remote)" = azure-repos ] || fail "an azure-repos remote was recorded as '$(config_value remote)'"

# Answers that cannot work are refused, and nothing is written.
for answers in "--tracker trello" "--lanes kubernetes" "--lanes hosted-review" "--tracker azure-devops" "--remote"; do
  # shellcheck disable=SC2086
  run_setup refused $answers
  [ "$status" = 2 ] || fail "setup $answers exited $status, expected 2"
  [ -e "$root/workshop/config.yml" ] && fail "setup $answers wrote workshop/config.yml"
done

# The skill's source is in workshop/setup/, and an identical copy is installed where Copilot finds it.
installed=.github/skills/workshop-setup/SKILL.md
if [ -f workshop/setup/SKILL.md ] && [ -f "$installed" ]; then
  diff -q workshop/setup/SKILL.md "$installed" > /dev/null || fail "$installed differs from workshop/setup/SKILL.md"
else
  fail "the skill is missing from workshop/setup/SKILL.md or $installed"
fi
skill_name() { tr -d '\r' < "$1" | awk 'NR == 1 && $0 == "---" { inside = 1; next } inside && $0 == "---" { exit } inside && /^name:/ { sub(/^name:[[:space:]]*/, ""); print }'; }
[ "$(skill_name "$installed" 2> /dev/null)" = workshop-setup ] || fail "$installed is not named workshop-setup"

# The name collides with no other skill, such as those eShop ships in .github/skills/.
names=$(for skill in .github/skills/*/SKILL.md; do skill_name "$skill"; done | sort)
duplicates=$(printf '%s\n' "$names" | uniq -d)
[ -z "$duplicates" ] || fail "two skills in .github/skills/ share a name: $duplicates"
for skill in .github/skills/*/SKILL.md; do
  folder=$(basename "$(dirname "$skill")")
  [ "$(skill_name "$skill")" = "$folder" ] || fail "$skill is named '$(skill_name "$skill")', not after its folder $folder"
done
[ "$(printf '%s\n' "$names" | grep -c -x workshop-setup)" = 1 ] || fail "workshop-setup is not exactly one skill in .github/skills/"

# The README documents every question and every field of the configuration.
readme=workshop/setup/README.md
for option in --tracker --organization --remote --lanes; do
  grep -q -F -- "\`$option\`" "$readme" 2> /dev/null || fail "$readme does not document the answer $option"
done
for field in tracker organization tracker-token-variable remote lanes azure playwright-mcp hosted-review labels field map; do
  grep -q -F "\`$field\`" "$readme" 2> /dev/null || fail "$readme does not document the configuration field $field"
done

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "setup tests passed"
