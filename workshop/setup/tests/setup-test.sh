#!/usr/bin/env bash
# Tests workshop setup through its command line.
# Run from anywhere: bash workshop/setup/tests/setup-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
# With WORKSHOP_SHELL=pwsh it runs setup.ps1, the PowerShell version.
#
# Each run of setup writes into its own empty folder, set with SETUP_ROOT, and runs a
# stand-in for preflight, set with SETUP_PREFLIGHT. No test runs the real preflight.
# SETUP_PREFLIGHT names the bash stand-in, and setup.ps1 runs the .ps1 beside it.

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
cat > "$work/preflight-pass.ps1" <<'STUB'
if (Test-Path "$env:SETUP_ROOT/workshop/config.yml") { Set-Content -Path "$env:SETUP_ROOT/preflight-saw" -Value "config present" }
echo "PASS dotnet: .NET SDK 11.0.101"
exit 0
STUB
cat > "$work/preflight-fail.ps1" <<'STUB'
echo "FAIL docker: the Docker daemon does not answer"
exit 1
STUB

# Runs setup into a new folder named after its first argument. The rest are setup's arguments.
# Leaves the folder in $root, the output in $out and the exit code in $status.
run_setup() {
  root="$work/$1"
  shift
  mkdir -p "$root"
  out=$(SETUP_ROOT="$root" SETUP_PREFLIGHT="${preflight:-$work/preflight-pass.sh}" ws_run workshop/setup/setup.sh "$@" 2>&1)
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


# The answers that say where a hosted tracker's tickets are.
hosted_answers() {
  case "$1" in
    github) echo "--repository contoso/eshop" ;;
    azure-devops) echo "--organization contoso --project eShop" ;;
    jira) echo "--site contoso.atlassian.net --project ESHOP" ;;
  esac
}

# No secret reaches a file. A token is named by its environment variable and read from it at run time.
secrets="ghp_secret0000000000 github_pat_secret11111 ado-secret-22222 jira-secret-33333"
for tracker in github azure-devops jira; do
  # shellcheck disable=SC2046
  GITHUB_MCP_TOKEN=ghp_secret0000000000 GH_TOKEN=github_pat_secret11111 \
    ADO_MCP_PAT=ado-secret-22222 JIRA_MCP_AUTH=jira-secret-33333 \
    run_setup "secret-$tracker" --tracker "$tracker" $(hosted_answers "$tracker") --remote github --lanes azure,playwright-mcp,hosted-review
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
  [ "$(config_value tracker)" = "$tracker" ] || fail "the $tracker tracker was recorded as '$(config_value tracker)'"
  case "$out" in
    *"not available yet"*) fail "setup with the $tracker tracker still says its mapping is not available yet" ;;
  esac
  # Every state label has a line in the mapping.
  for label in needs-triage needs-info ready-for-classification size:small size:medium size:large \
    ready-for-spec ready-for-build ready-for-review ready-for-deploy "escalate to human"; do
    grep -q -E "^    \"$label\": \"[^\" ]+( [^\" ]+)*\"$" "$root/workshop/config.yml" ||
      fail "the $tracker label mapping has no line for $label"
  done
done

# Each hosted tracker records where its tickets are, the field that holds labels and how state labels are stored.
# shellcheck disable=SC2046
run_setup map-github --tracker github $(hosted_answers github)
[ "$(config_value repository)" = contoso/eshop ] || fail "the GitHub repository was not recorded"
[ "$(config_value tracker-token-variable)" = GITHUB_MCP_TOKEN ] || fail "the github token variable is '$(config_value tracker-token-variable)'"
grep -q -x -F "  field: labels" "$root/workshop/config.yml" || fail "GitHub Issues does not store state labels in labels"
grep -q -x -F '    "escalate to human": "escalate to human"' "$root/workshop/config.yml" || fail "GitHub Issues does not store escalate to human as itself"

# shellcheck disable=SC2046
run_setup map-azure-devops --tracker azure-devops $(hosted_answers azure-devops)
[ "$(config_value organization)" = contoso ] || fail "the Azure DevOps organization was not recorded"
[ "$(config_value project)" = eShop ] || fail "the Azure DevOps project was not recorded"
[ "$(config_value tracker-token-variable)" = ADO_MCP_PAT ] || fail "the azure-devops token variable is '$(config_value tracker-token-variable)'"
grep -q -x -F "  field: System.Tags" "$root/workshop/config.yml" || fail "Azure DevOps does not store state labels as tags in System.Tags"
grep -q -x -F '    "ready-for-classification": "ready-for-classification"' "$root/workshop/config.yml" || fail "Azure DevOps does not store ready-for-classification as itself"
grep -q -F '"PERSONAL_ACCESS_TOKEN": "${ADO_MCP_PAT}"' "$root/.github/mcp.json" || fail "the azure-devops server does not read its PAT from \${ADO_MCP_PAT}"
grep -q -F '"pat"' "$root/.github/mcp.json" || fail "the azure-devops server does not run in PAT mode"

# shellcheck disable=SC2046
run_setup map-jira --tracker jira $(hosted_answers jira)
[ "$(config_value site)" = contoso.atlassian.net ] || fail "the Jira site was not recorded"
[ "$(config_value project)" = ESHOP ] || fail "the Jira project was not recorded"
grep -q -x -F "  field: labels" "$root/workshop/config.yml" || fail "Jira does not store state labels in labels"
# A Jira label cannot contain a space.
grep -q -x -F '    "escalate to human": "escalate-to-human"' "$root/workshop/config.yml" || fail "Jira does not store escalate to human as escalate-to-human"

# A hosted tracker needs to know where its tickets are.
for answers in "--tracker github" "--tracker jira --site contoso.atlassian.net" "--tracker jira --project ESHOP" \
  "--tracker azure-devops --organization contoso" "--tracker github --repository not-a-repository" \
  "--repository contoso/eshop" "--tracker github --repository contoso/eshop --site x.atlassian.net"; do
  # shellcheck disable=SC2086
  run_setup refused-hosted $answers
  [ "$status" = 2 ] || fail "setup $answers exited $status, expected 2"
  [ -e "$root/workshop/config.yml" ] && fail "setup $answers wrote workshop/config.yml"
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

# A local MCP server starts from a command that the dev container image installs, at the
# version the image pins, so it needs no download when Copilot starts it. The image's
# tools are listed in .devcontainer/tools.txt.
# shellcheck disable=SC2046
run_setup local-servers --tracker azure-devops $(hosted_answers azure-devops) --lanes azure,playwright-mcp
grep -q -F '"npx"' "$root/.github/mcp.json" && fail "a local MCP server starts with npx, which downloads the server when Copilot starts it"
for command in $(sed -n 's/.*"command": "\([^"]*\)".*/\1/p' "$root/.github/mcp.json"); do
  grep -q "^$command " .devcontainer/tools.txt || fail "the MCP server command $command is not in .devcontainer/tools.txt"
done
[ "$(grep -c '"command": ' "$root/.github/mcp.json")" -eq 3 ] || fail "expected three local MCP servers, got: $(cat "$root/.github/mcp.json")"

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
for field in tracker organization repository project site tracker-token-variable remote lanes azure playwright-mcp hosted-review labels field map; do
  grep -q -F "\`$field\`" "$readme" 2> /dev/null || fail "$readme does not document the configuration field $field"
done

# Each hosted tracker has a page with what to have before the day and the variable that holds its token.
for page in github:GITHUB_MCP_TOKEN azure-devops:ADO_MCP_PAT jira:JIRA_MCP_AUTH; do
  file="workshop/setup/${page%%:*}.md"
  [ -f "$file" ] || { fail "missing tracker page $file"; continue; }
  grep -q -x -F '## Before the day' "$file" || fail "$file does not say what a participant needs before the day"
  grep -q -F "\`${page#*:}\`" "$file" || fail "$file does not name the token variable ${page#*:}"
  grep -q -x -F '## How labels appear' "$file" || fail "$file does not say how labels appear"
  grep -q -F "](${page%%:*}.md)" "$readme" || fail "$readme does not link to ${page%%:*}.md"
done
grep -q -x -F '## Which tracker paths ran against a real account' "$readme" || fail "$readme does not say which tracker paths ran against a real account"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "setup tests passed"
