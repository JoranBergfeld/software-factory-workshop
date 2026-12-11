#!/usr/bin/env bash
# Tests the tracker commands against the hosted trackers: GitHub Issues, Azure DevOps and Jira.
# Run from anywhere: bash workshop/tracker/tests/hosted-test.sh
# WORKSHOP_SHELL=pwsh runs the PowerShell version, tracker.ps1, instead.
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test reaches a real tracker. Stand-ins for gh and curl, in stand-ins/, go first on the
# PATH and keep each tracker's tickets in a folder the way its REST API returns them.
# The configuration comes from workshop setup, run into an empty folder for each tracker.

set -u
cd "$(dirname "$0")/../../.." || exit 1
. workshop/test-helpers.sh
command -v jq > /dev/null || { echo "FAIL: the hosted tracker tests need jq"; exit 1; }

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
mkdir -p "$work/bin"
cp workshop/tracker/tests/stand-ins/gh workshop/tracker/tests/stand-ins/curl "$work/bin/"
chmod +x "$work/bin/gh" "$work/bin/curl"
ws_shim "$work/bin"
export PATH="$work/bin:$PATH"
export STAND_IN_GITHUB_TOKEN=github-token-1 STAND_IN_ADO_TOKEN=ado-token-2 STAND_IN_JIRA_TOKEN=jira-token-3
export GITHUB_MCP_TOKEN=$STAND_IN_GITHUB_TOKEN ADO_MCP_PAT=$STAND_IN_ADO_TOKEN JIRA_MCP_AUTH=$STAND_IN_JIRA_TOKEN
printf 'exit 0\n' > "$work/preflight.sh"
printf 'exit 0\n' > "$work/preflight.ps1"

tracker() { ws_run workshop/tracker/tracker.sh "$@"; }

# Configures the tracker named by $1 through workshop setup and gives it an empty store.
use_tracker() {
  local name=$1 answers=()
  case "$name" in
    github) answers=(--repository contoso/eshop) ;;
    azure-devops) answers=(--organization contoso --project eShop) ;;
    jira) answers=(--site contoso.atlassian.net --project ESHOP) ;;
  esac
  mkdir -p "$work/setup-$name"
  SETUP_ROOT="$work/setup-$name" SETUP_PREFLIGHT="$work/preflight.sh" \
    ws_run workshop/setup/setup.sh --tracker "$name" "${answers[@]}" > /dev/null || fail "setup for $name failed"
  export WORKSHOP_CONFIG="$work/setup-$name/workshop/config.yml"
  export STAND_IN_STATE="$work/state-$name"
  rm -rf "$STAND_IN_STATE"
  mkdir -p "$STAND_IN_STATE"
}

# Puts ticket $2 into the store of tracker $1 with the stored label values that follow.
seed_ticket() {
  local name=$1 number=$2
  shift 2
  local values
  values=$(printf '%s\n' "$@" | jq -R . | jq -s -c '[.[] | select(. != "")]')
  case "$name" in
    github)
      mkdir -p "$STAND_IN_STATE/github"
      jq -n --argjson n "$number" --argjson labels "$values" \
        '{number: $n, html_url: "https://github.com/contoso/eshop/issues/\($n)", labels: [$labels[] | {name: .}]}' \
        > "$STAND_IN_STATE/github/$number.json"
      ;;
    azure-devops)
      mkdir -p "$STAND_IN_STATE/azure-devops"
      jq -n --argjson n "$number" --argjson labels "$values" \
        '{id: $n, fields: ({"System.Title": "Ticket \($n)"} + (if ($labels | length) > 0 then {"System.Tags": ($labels | join("; "))} else {} end))}' \
        > "$STAND_IN_STATE/azure-devops/$number.json"
      ;;
    jira)
      mkdir -p "$STAND_IN_STATE/jira"
      jq -n --argjson n "$number" --argjson labels "$values" '{key: "ESHOP-\($n)", fields: {labels: $labels}}' \
        > "$STAND_IN_STATE/jira/ESHOP-$number.json"
      ;;
  esac
}

# Prints the label values tracker $1 holds for ticket $2, sorted, one per line.
stored_labels() {
  case "$1" in
    github) jq -r '.labels[].name' "$STAND_IN_STATE/github/$2.json" ;;
    azure-devops) jq -r '.fields["System.Tags"] // "" | split("; ")[]' "$STAND_IN_STATE/azure-devops/$2.json" ;;
    jira) jq -r '.fields.labels[]' "$STAND_IN_STATE/jira/ESHOP-$2.json" ;;
  esac | tr -d '\r' | sort
}

stored_comments() {
  case "$1" in
    github) cat "$STAND_IN_STATE/github/$2.comments" ;;
    azure-devops) cat "$STAND_IN_STATE/azure-devops/$2.comments" ;;
    jira) cat "$STAND_IN_STATE/jira/ESHOP-$2.comments" ;;
  esac 2> /dev/null | tr -d '\r'
}

for name in github azure-devops jira; do
  use_tracker "$name"
  escalate_stored="escalate to human"
  [ "$name" = jira ] && escalate_stored="escalate-to-human"
  seed_ticket "$name" 7 needs-triage type:bug

  # Reading labels turns stored values back into state labels.
  [ "$(tracker labels 7 | sort)" = $'needs-triage\ntype:bug' ] || fail "$name: labels read '$(tracker labels 7)'"

  # Replacing labels stores each state label as the mapping says, and reads them back as state labels.
  tracker set-labels 7 ready-for-classification type:bug "escalate to human" || fail "$name: set-labels exited non-zero"
  [ "$(stored_labels "$name" 7)" = "$(printf '%s\n' "$escalate_stored" ready-for-classification type:bug | sort)" ] ||
    fail "$name: the tracker holds '$(stored_labels "$name" 7)' after set-labels"
  [ "$(tracker labels 7 | sort)" = $'escalate to human\nready-for-classification\ntype:bug' ] ||
    fail "$name: labels read back '$(tracker labels 7)' after set-labels"
  tracker set-labels 7
  [ -z "$(tracker labels 7)" ] || fail "$name: set-labels with no labels left '$(tracker labels 7)'"

  # A comment is posted with its author and the time.
  echo "Which browser were you using?" | TRACKER_NOW=2026-12-11T09:00:00Z tracker comment 7 triage || fail "$name: comment exited non-zero"
  case "$(stored_comments "$name" 7)" in
    *"triage, 2026-12-11T09:00:00Z"*"Which browser were you using?"*) ;;
    *) fail "$name: the comment was not posted with its author and time: $(stored_comments "$name" 7)" ;;
  esac

  # path prints the ticket's address and fails for a ticket the tracker does not have.
  case "$(tracker path 7)" in
    https://*7) ;;
    *) fail "$name: path printed '$(tracker path 7)'" ;;
  esac
  tracker path 99 > /dev/null 2>&1 && fail "$name: path accepted a ticket the tracker does not have"
  tracker labels 99 > /dev/null 2>&1 && fail "$name: labels accepted a ticket the tracker does not have"

  # probe lists one ticket with the token, and fails without it or with a wrong one.
  case "$(tracker probe)" in
    *7) ;;
    *) fail "$name: probe printed '$(tracker probe 2>&1)'" ;;
  esac
  variable=$(grep '^tracker-token-variable:' "$WORKSHOP_CONFIG" | sed 's/^[^:]*: //')
  (export "$variable=wrong-token"; tracker probe > /dev/null 2>&1) && fail "$name: probe passed with a wrong token"
  (unset "$variable"; tracker probe > /dev/null 2>&1) && fail "$name: probe passed with $variable not set"
  (unset "$variable"; tracker probe 2>&1 | grep -q -F "$variable") || fail "$name: probe does not name $variable when it is not set"

  # The commands that only the Markdown tracker has are refused.
  tracker create bug "Nope" > /dev/null 2>&1 && fail "$name: create was accepted"
  tracker list > /dev/null 2>&1 && fail "$name: list was accepted"
  tracker state 7 > /dev/null 2>&1 && fail "$name: state was accepted"
  tracker close 7 > /dev/null 2>&1 && fail "$name: close was accepted"
done

# A Jira label cannot contain a space, so a label outside the mapping with one is refused.
use_tracker jira
seed_ticket jira 1 needs-triage
tracker set-labels 1 "needs triage" > /dev/null 2>&1 && fail "jira: a label with a space was accepted"
[ "$(stored_labels jira 1)" = needs-triage ] || fail "jira: a refused set-labels changed the labels"

# The triage lab produces the same state labels on every tracker as on the Markdown tracker.
recorded=workshop/intake/triage/tests/recorded
outputs=(clear-bug.json vague-feature.json cross-cutting-change.json malformed-prose.txt)
unset WORKSHOP_CONFIG
export TRACKER_DIR="$work/markdown"
for index in "${!outputs[@]}"; do
  number=$(tracker create bug "Ticket $index")
  ws_run workshop/intake/triage/checks/triage-gate.sh "$number" "$recorded/${outputs[$index]}" > /dev/null 2>&1
  printf '%s\n' "$(tracker labels "$number" | sort | paste -s -d ',' -)" >> "$work/markdown-result"
done
unset TRACKER_DIR
for name in github azure-devops jira; do
  use_tracker "$name"
  for index in "${!outputs[@]}"; do
    number=$((index + 1))
    initial=needs-triage
    seed_ticket "$name" "$number" "$initial"
    ws_run workshop/intake/triage/checks/triage-gate.sh "$number" "$recorded/${outputs[$index]}" > /dev/null 2>&1
    printf '%s\n' "$(tracker labels "$number" | sort | paste -s -d ',' -)" >> "$work/$name-result"
  done
  diff -q "$work/markdown-result" "$work/$name-result" > /dev/null ||
    fail "the triage lab on $name ends with labels $(paste -s -d '|' "$work/$name-result"), on the Markdown tracker with $(paste -s -d '|' "$work/markdown-result")"
  # The triage gate's provenance comment reached the tracker.
  case "$(stored_comments "$name" 1)" in
    *"Triage provenance."*) ;;
    *) fail "the triage lab on $name left no provenance comment" ;;
  esac
done
grep -q -F 'escalate to human' "$work/markdown-result" || fail "the triage lab comparison has no escalated ticket, so it proves less than it should"
grep -q -F 'escalate-to-human' <(stored_labels jira 4) || fail "jira: the escalated ticket does not hold escalate-to-human"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "hosted tracker tests passed"
