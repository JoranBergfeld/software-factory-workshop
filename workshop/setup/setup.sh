#!/usr/bin/env bash
# Workshop setup. Records the participant's answers in workshop/config.yml, writes the
# repository-level MCP configuration in .github/mcp.json, and runs preflight last.
# The workshop-setup skill asks the questions and runs this script with the answers.
# See workshop/setup/README.md.
#
#   bash workshop/setup/setup.sh [--tracker <markdown|github|azure-devops|jira>]
#                                [--repository <owner/name>]          for github
#                                [--organization <name>] [--project <name>]   for azure-devops
#                                [--site <name>.atlassian.net] [--project <key>]  for jira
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
repository=""
project=""
site=""
remote=none
lanes=none
while [ $# -gt 0 ]; do
  [ $# -ge 2 ] || die "$1 needs a value"
  case "$1" in
    --tracker) tracker=$2 ;;
    --organization) organization=$2 ;;
    --repository) repository=$2 ;;
    --project) project=$2 ;;
    --site) site=$2 ;;
    --remote) remote=$2 ;;
    --lanes) lanes=$2 ;;
    *) die "unknown option $1; the options are --tracker, --repository, --organization, --project, --site, --remote and --lanes" ;;
  esac
  shift 2
done

case "$tracker" in
  markdown | github | azure-devops | jira) ;;
  *) die "unknown tracker $tracker; the trackers are markdown, github, azure-devops and jira" ;;
esac

# Each hosted tracker needs to know where its tickets are, and takes no answer meant for another tracker.
case "$tracker" in
  markdown) needed="" ;;
  github) needed="repository" ;;
  azure-devops) needed="organization project" ;;
  jira) needed="site project" ;;
esac
for answer in repository organization project site; do
  value=${!answer}
  case " $needed " in
    *" $answer "*) [ -n "$value" ] || die "the $tracker tracker needs --$answer" ;;
    *) [ -z "$value" ] || die "--$answer is not an answer for the $tracker tracker" ;;
  esac
done
case "$tracker" in
  github)
    [[ "$repository" =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$ ]] || die "a GitHub repository is written owner/name: $repository"
    ;;
  azure-devops)
    case "$organization" in *[!A-Za-z0-9-]*) die "an Azure DevOps organization name has only letters, digits and hyphens: $organization" ;; esac
    case "$project" in *[!A-Za-z0-9._-]*) die "write the Azure DevOps project name with letters, digits, dots, underscores and hyphens: $project" ;; esac
    ;;
  jira)
    [[ "$site" =~ ^[a-z0-9-]+\.atlassian\.net$ ]] || die "a Jira Cloud site is written <name>.atlassian.net: $site"
    [[ "$project" =~ ^[A-Z][A-Z0-9_]+$ ]] || die "a Jira project key is capital letters and digits, such as ESHOP: $project"
    ;;
esac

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
  azure-devops) token_variable=ADO_MCP_PAT ;;
  jira) token_variable=JIRA_MCP_AUTH ;;
esac

# The field of a ticket that holds the state labels, and the value a state label is stored as.
# GitHub Issues and Jira have labels. Azure DevOps has tags, in the System.Tags field.
# A Jira label cannot contain a space, so a space becomes a hyphen there.
case "$tracker" in
  markdown | github | jira) label_field=labels ;;
  azure-devops) label_field=System.Tags ;;
esac
stored_value() {
  if [ "$tracker" = jira ]; then echo "${1// /-}"; else echo "$1"; fi
}

write_config() {
  echo "# Workshop configuration, written by workshop setup: bash workshop/setup/setup.sh"
  echo "# Run setup again to change it. workshop/setup/README.md describes every field."
  echo "# No secret belongs in this file."
  echo "tracker: $tracker"
  [ -n "$repository" ] && echo "repository: $repository"
  [ -n "$organization" ] && echo "organization: $organization"
  [ -n "$site" ] && echo "site: $site"
  [ -n "$project" ] && echo "project: $project"
  echo "tracker-token-variable: $token_variable"
  echo "remote: $remote"
  echo "lanes:"
  echo "  azure: $azure"
  echo "  playwright-mcp: $playwright"
  echo "  hosted-review: $hosted_review"
  echo "labels:"
  echo "  field: $label_field"
  echo "  map:"
  local label
  for label in "${state_labels[@]}"; do
    echo "    \"$label\": \"$(stored_value "$label")\""
  done
}

# One MCP server entry per line, joined with commas by write_mcp.
mcp_servers() {
  case "$tracker" in
    github)
      echo '    "github-issues": { "type": "http", "url": "https://api.githubcopilot.com/mcp/", "headers": { "Authorization": "Bearer ${GITHUB_MCP_TOKEN}" }, "tools": ["*"] }'
      ;;
    azure-devops)
      echo "    \"azure-devops\": { \"type\": \"local\", \"command\": \"npx\", \"args\": [\"-y\", \"@azure-devops/mcp\", \"$organization\", \"-a\", \"pat\", \"-d\", \"core\", \"work\", \"work-items\"], \"env\": { \"PERSONAL_ACCESS_TOKEN\": \"\${ADO_MCP_PAT}\" }, \"tools\": [\"*\"] }"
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
  echo "State labels are stored in $tracker's $label_field field. workshop/setup/$tracker.md describes the tracker."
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
