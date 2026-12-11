#!/usr/bin/env bash
# Runs one Intake activity on one GitHub issue for the instructor demonstration.
# The demonstration's workflows call it in three steps. See workshop/demo/README.md.
#
#   bash workshop/demo/run-activity.sh mirror <triage|classification> <issue number>
#   bash workshop/demo/run-activity.sh agent  <triage|classification> <issue number>
#   bash workshop/demo/run-activity.sh apply  <triage|classification> <issue number>
#
# mirror  reads the issue with `gh issue view` and writes it as a ticket of the Markdown
#         tracker, with the same number and labels. It records whether the ticket is
#         eligible for the activity (workshop/escalation/eligible.sh). When it is not,
#         agent and apply do nothing.
# agent   runs the activity's custom agent with headless Copilot CLI. The prompt holds
#         the issue number and nothing else: the agent reads the title and body from
#         the ticket file. Shell, URL and the built-in GitHub MCP server are denied.
#         A failed agent run is not an error here: the gate finds no output and escalates.
# apply   puts the mirrored ticket back as it was before the agent ran, runs the
#         activity's schema gate on the agent's output, posts the comments the gate
#         wrote as one issue comment, and then moves the issue's labels to match the
#         ticket's. Labels move last, because a label starts the next workflow.
#
# Exit 0 when the step did its work or had nothing to do, 1 when GitHub or the gate
# failed in a way that left nothing changed, 2 for a usage error.
#
# Needs jq, gh and, for agent, copilot. GH_TOKEN and GH_REPO pass through to gh, and
# COPILOT_GITHUB_TOKEN to copilot. TRACKER_DIR passes through to the tracker.
# DEMO_RUNS_DIR is where the agent writes its output (default workshop/tracker/runs).
# DEMO_WORK_DIR holds the state between the steps (default $RUNNER_TEMP/demo-<activity>-<issue>).

set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
tracker="$root/workshop/tracker/tracker.sh"

usage() {
  echo "usage: run-activity.sh <mirror|agent|apply> <triage|classification> <issue number>" >&2
  exit 2
}

[ $# -eq 3 ] || usage
step=$1
activity=$2
issue=$3
case "$step" in mirror | agent | apply) ;; *) usage ;; esac
case "$issue" in '' | *[!0-9]*) echo "run-activity: not an issue number: $issue" >&2; usage ;; esac
case "$activity" in
  triage)
    gate="$root/workshop/intake/triage/checks/triage-gate.sh"
    prompt="Triage ticket $issue."
    ;;
  classification)
    gate="$root/workshop/intake/classification/checks/classification-gate.sh"
    prompt="Classify ticket $issue."
    ;;
  *)
    echo "run-activity: the demonstration runs triage and classification, not $activity" >&2
    usage
    ;;
esac

tickets="${TRACKER_DIR:-$root/workshop/tracker/tickets}"
runs="${DEMO_RUNS_DIR:-$root/workshop/tracker/runs}"
work="${DEMO_WORK_DIR:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/demo-$activity-$issue}"
output_file="$runs/$issue-$activity.json"

ticket_file() {
  local match
  for match in "$tickets/$issue"-*.md; do
    [ -f "$match" ] && { echo "$match"; return 0; }
  done
  return 1
}

eligible() {
  [ "$(cat "$work/eligible" 2> /dev/null)" = yes ]
}

mirror() {
  command -v jq > /dev/null || { echo "run-activity: jq is not installed" >&2; exit 1; }
  rm -rf "$work"
  mkdir -p "$work" "$tickets"
  gh issue view "$issue" --json number,title,body,labels > "$work/issue.json" ||
    { echo "run-activity: could not read issue $issue" >&2; exit 1; }

  local old
  for old in "$tickets/$issue"-*.md; do [ -f "$old" ] && rm -f "$old"; done
  # The title and body are data. They are written to the ticket file and never
  # reach a command line.
  local path="$tickets/$issue-issue.md"
  {
    echo "---"
    echo "id: $issue"
    printf 'title: %s\n' "$(jq -r '.title' "$work/issue.json" | tr -d '\r\n')"
    echo "labels: "
    echo "---"
    echo
    jq -r '.body // ""' "$work/issue.json" | tr -d '\r'
  } > "$path"
  local labels=()
  while IFS= read -r label; do
    case "$label" in *,*) echo "run-activity: label '$label' has a comma; the tracker cannot hold it, and it is left out" >&2 ;; *) labels+=("$label") ;; esac
  done < <(jq -r '.labels[].name' "$work/issue.json" | tr -d '\r')
  bash "$tracker" set-labels "$issue" "${labels[@]}" > /dev/null || exit 1
  printf '%s\n' "${labels[@]}" > "$work/labels-before"
  cp "$path" "$work/ticket.md"

  local reason
  if reason=$(bash "$root/workshop/escalation/eligible.sh" "$issue" "$activity"); then
    echo yes > "$work/eligible"
  else
    echo no > "$work/eligible"
  fi
  echo "issue $issue: $reason"
}

agent() {
  if ! eligible; then
    echo "issue $issue: not eligible for $activity; the agent does not run"
    return 0
  fi
  rm -f "$output_file"
  mkdir -p "$runs"
  copilot -p "$prompt" --agent "$activity" -s --no-ask-user --no-auto-update \
    --disable-builtin-mcps --disallow-temp-dir \
    --allow-tool=read --allow-tool=write --deny-tool=shell --deny-tool=url \
    --secret-env-vars=GH_TOKEN,COPILOT_GITHUB_TOKEN
  local status=$?
  [ "$status" = 0 ] || echo "issue $issue: copilot exited $status; the schema gate decides what happens next"
  return 0
}

apply() {
  if ! eligible; then
    echo "issue $issue: not eligible for $activity; nothing to apply"
    return 0
  fi
  # Whatever the agent did to the mirrored ticket is undone. Only the gate changes it.
  local path
  for path in "$tickets/$issue"-*.md; do [ -f "$path" ] && rm -f "$path"; done
  path="$tickets/$issue-issue.md"
  cp "$work/ticket.md" "$path"
  local lines
  lines=$(wc -l < "$path")

  local gate_output status
  gate_output=$(bash "$gate" "$issue" "$output_file" --agent "$activity" 2>&1)
  status=$?
  printf '%s\n' "$gate_output"
  if [ "$status" = 2 ]; then
    echo "run-activity: the gate changed nothing" >&2
    return 1
  fi

  # The comments the gate added, without the heading the tracker puts above the first one.
  tail -n +"$((lines + 1))" "$path" | awk '
    !started && ($0 == "" || $0 == "## Comments") { next }
    { started = 1; print }' > "$work/comment.md"
  if [ -s "$work/comment.md" ]; then
    gh issue comment "$issue" --body-file "$work/comment.md" > /dev/null ||
      { echo "run-activity: could not comment on issue $issue; no label moved" >&2; return 1; }
  fi

  local before=() after=() edit=() label
  while IFS= read -r label; do [ -n "$label" ] && before+=("$label"); done < "$work/labels-before"
  while IFS= read -r label; do [ -n "$label" ] && after+=("$label"); done < <(bash "$tracker" labels "$issue")
  for label in "${after[@]}"; do
    printf '%s\n' "${before[@]}" | grep -q -x -F -- "$label" || edit+=(--add-label "$label")
  done
  for label in "${before[@]}"; do
    printf '%s\n' "${after[@]}" | grep -q -x -F -- "$label" || edit+=(--remove-label "$label")
  done
  if [ ${#edit[@]} -gt 0 ]; then
    gh issue edit "$issue" "${edit[@]}" > /dev/null ||
      { echo "run-activity: could not move the labels of issue $issue" >&2; return 1; }
  fi
  if [ "$status" = 1 ]; then
    echo "::warning::issue $issue was escalated to a human by the $activity schema gate"
  fi
  return 0
}

"$step"
