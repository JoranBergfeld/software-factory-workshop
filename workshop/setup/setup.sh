#!/usr/bin/env bash
# Workshop setup. Records the participant's answers in workshop/config.yml, writes the
# repository-level MCP configuration in .github/mcp.json, and runs preflight last.
# The workshop-setup skill asks the questions and runs this script with the answers.
# See workshop/setup/README.md.
#
#   bash workshop/setup/setup.sh [--tracker <markdown|github|azure-devops|jira>]
#                                [--organization <Azure DevOps organization>]
#                                [--remote <none|github|azure-repos|any other host>]
#                                [--lanes <none|azure,playwright-mcp,hosted-review>]
#
# Every option has a default: markdown, none, none. A remote other than github or
# azure-repos is recorded as none. Writes no secret: a token is named by the
# environment variable that holds it.
#
# Exits with preflight's exit code: 0 when preflight passes, 1 when it fails.
# Exit 2 is a usage error and writes nothing.
#
# SETUP_ROOT overrides the folder the files are written into (the repository root).
# SETUP_PREFLIGHT overrides the preflight script. The tests use both.

set -u
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../.." && pwd)
root=${SETUP_ROOT:-$repo}
preflight=${SETUP_PREFLIGHT:-$repo/workshop/preflight/preflight.sh}

# The state labels, in the order of the spec's table.
state_labels=(
  needs-triage
  needs-info
  ready-for-classification
  size:small
  size:medium
  size:large
  ready-for-spec
  ready-for-build
  ready-for-review
  ready-for-deploy
  "escalate to human"
)

die() {
  echo "setup: $1" >&2
  exit 2
}

tracker=markdown
organization=""
remote=none
lanes=none
while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || die "$1 needs a value"
  case "$1" in
    --tracker) tracker=$2 ;;
    --organization) organization=$2 ;;
    --remote) remote=$2 ;;
    --lanes) lanes=$2 ;;
    *) die "unknown option $1; the options are --tracker, --organization, --remote and --lanes" ;;
  esac
  shift 2
done

case "$tracker" in
  markdown | github | azure-devops | jira) ;;
  *) die "unknown tracker $tracker; the trackers are markdown, github, azure-devops and jira" ;;
esac
if [ "$tracker" = azure-devops ]; then
  [ -n "$organization" ] || die "the azure-devops tracker needs --organization <name>"
  case "$organization" in *[!A-Za-z0-9-]*) die "an Azure DevOps organization name has only letters, digits and hyphens: $organization" ;; esac
elif [ -n "$organization" ]; then
  die "--organization is only for the azure-devops tracker"
fi

remote_note=""
case "$remote" in
  none | github | azure-repos) ;;
  *)
    remote_note="The remote $remote is not github or azure-repos, so it is recorded as none."
    remote=none
    ;;
esac

azure=false
playwright=false
hosted_review=false
if [ "$lanes" != none ]; then
  IFS=, read -r -a chosen <<< "$lanes"
  for lane in "${chosen[@]}"; do
    case "$lane" in
      azure) azure=true ;;
      playwright-mcp) playwright=true ;;
      hosted-review) hosted_review=true ;;
      *) die "unknown optional lane $lane; the lanes are azure, playwright-mcp and hosted-review" ;;
    esac
  done
fi
if [ "$hosted_review" = true ] && [ "$remote" != github ]; then
  die "hosted review runs on a GitHub repository; choose --remote github or leave hosted-review out"
fi

# The environment variable that holds the tracker's token. The name is written, never the value.
case "$tracker" in
  markdown) token_variable=none ;;
  github) token_variable=GITHUB_MCP_TOKEN ;;
  azure-devops) token_variable=ADO_MCP_AUTH_TOKEN ;;
  jira) token_variable=JIRA_MCP_AUTH ;;
esac

write_config() {
  echo "# Workshop configuration, written by workshop setup: bash workshop/setup/setup.sh"
  echo "# Run setup again to change it. workshop/setup/README.md describes every field."
  echo "# No secret belongs in this file."
  echo "tracker: $tracker"
  [ -n "$organization" ] && echo "organization: $organization"
  echo "tracker-token-variable: $token_variable"
  echo "remote: $remote"
  echo "lanes:"
  echo "  azure: $azure"
  echo "  playwright-mcp: $playwright"
  echo "  hosted-review: $hosted_review"
  echo "labels:"
  if [ "$tracker" = markdown ]; then
    echo "  field: labels"
    echo "  map:"
    local label
    for label in "${state_labels[@]}"; do
      echo "    \"$label\": \"$label\""
    done
  else
    echo "  # The label mapping for $tracker is not available yet."
    echo "  field: none"
  fi
}

# One MCP server entry per line, joined with commas by write_mcp.
mcp_servers() {
  case "$tracker" in
    github)
      echo '    "github-issues": { "type": "http", "url": "https://api.githubcopilot.com/mcp/", "headers": { "Authorization": "Bearer ${GITHUB_MCP_TOKEN}" }, "tools": ["*"] }'
      ;;
    azure-devops)
      echo "    \"azure-devops\": { \"type\": \"local\", \"command\": \"npx\", \"args\": [\"-y\", \"@azure-devops/mcp\", \"$organization\", \"-a\", \"envvar\", \"-d\", \"core\", \"work\", \"work-items\"], \"env\": { \"ADO_MCP_AUTH_TOKEN\": \"\${ADO_MCP_AUTH_TOKEN}\" }, \"tools\": [\"*\"] }"
      ;;
    jira)
      echo '    "jira": { "type": "http", "url": "https://mcp.atlassian.com/v2/mcp", "headers": { "Authorization": "Basic ${JIRA_MCP_AUTH}" }, "tools": ["*"] }'
      ;;
  esac
  [ "$azure" = true ] &&
    echo '    "azure": { "type": "local", "command": "npx", "args": ["-y", "@azure/mcp@latest", "server", "start"], "env": { "AZURE_TOKEN_CREDENTIALS": "AzureCliCredential" }, "tools": ["*"] }'
  [ "$playwright" = true ] &&
    echo '    "playwright": { "type": "local", "command": "npx", "args": ["-y", "@playwright/mcp@latest", "--headless", "--isolated"], "tools": ["*"] }'
  return 0
}

write_mcp() {
  local servers
  servers=$(mcp_servers)
  if [ -z "$servers" ]; then
    echo '{ "mcpServers": {} }'
  else
    echo '{'
    echo '  "mcpServers": {'
    printf '%s\n' "$servers" | sed '$!s/$/,/'
    echo '  }'
    echo '}'
  fi
}

mkdir -p "$root/workshop" "$root/.github"
write_config > "$root/workshop/config.yml"
write_mcp > "$root/.github/mcp.json"

echo "Wrote workshop/config.yml: tracker $tracker, remote $remote, optional lanes $lanes."
echo "Wrote .github/mcp.json."
[ -n "$remote_note" ] && echo "$remote_note"
if [ "$tracker" != markdown ]; then
  echo "The label mapping for $tracker is not available yet. The labs run on the Markdown tracker until it is."
  echo "Set the environment variable $token_variable to the tracker's token before you start Copilot. workshop/setup/README.md says what it holds."
fi

echo "Running preflight: bash workshop/preflight/preflight.sh"
bash "$preflight"
result=$?
if [ "$result" = 0 ]; then
  echo "Preflight passed. Setup is done."
else
  echo "Preflight failed. Setup wrote the configuration; fix the FAIL lines above and run preflight again."
fi
exit "$result"
