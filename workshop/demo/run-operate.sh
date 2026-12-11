#!/usr/bin/env bash
# Runs Operate on one checkout alert for the instructor demonstration. The Operate
# workflow, workflows/operate-incident.yml, calls it in steps. See workshop/demo/README.md.
#
#   bash workshop/demo/run-operate.sh open
#   bash workshop/demo/run-operate.sh agent <investigate|mitigate|hand-off>
#   bash workshop/demo/run-operate.sh apply <investigate|mitigate|hand-off>
#
# open   reads the latest firing of the checkout-5xx alert and the live telemetry into
#        a telemetry folder, with the Operate lab's live telemetry reader. An alert that
#        has resolved, or already has an incident issue on GitHub, is left alone. Otherwise it opens the
#        incident record with workshop/operate/incident.sh and an incident issue on
#        GitHub, labelled incident and ready-for-investigation.
# agent  runs the Operate lab's incident-response agent with headless Copilot CLI on the
#        phase, when the incident carries the phase's label: investigate on
#        ready-for-investigation, mitigate on rollback-approved, hand-off on recovered.
#        The prompt holds the incident number and nothing else.
# apply  lets the lab's commands decide on what the agent left:
#        investigate  puts the incident record back as it was, reads the live telemetry
#                     again so the diagnosis is checked against Azure's data, runs the
#                     diagnosis check, and approves the proposed rollback when
#                     policy/rollback-policy.yml grants it for the incident's class and
#                     service.
#        mitigate     the agent ran the rollback tool and the recovery check, which moved
#                     the labels. If it stopped between them, the incident escalates.
#        hand-off     puts the record back, files the agent's draft with the tracker
#                     write action, and opens the prevention issue on GitHub with
#                     needs-triage, linked to the incident issue. That label starts
#                     Intake on it.
#        Then it posts the record's new comments to the incident issue and moves its
#        labels. After the hand-off the incident issue closes.
#
# Exit 0 when the step did its work or had nothing to do, 1 when GitHub or a command
# failed, 2 for a usage error.
#
# Needs jq, gh, az (signed in) and, for agent, copilot. GH_TOKEN and GH_REPO pass through
# to gh, COPILOT_GITHUB_TOKEN to copilot, AZURE_RESOURCE_GROUP and AZURE_SUBSCRIPTION_ID
# to the Operate commands. INCIDENTS_DIR and TRACKER_DIR pass through to the incident
# record and the tracker. DEMO_OPERATE_RUNS_DIR is where the telemetry, the diagnosis and
# the draft go (default workshop/operate/runs). DEMO_WORK_DIR holds the state between
# the steps (default $RUNNER_TEMP/demo-operate). DEMO_ROLLBACK_POLICY replaces
# policy/rollback-policy.yml. GITHUB_SERVER_URL, GITHUB_REPOSITORY and GITHUB_RUN_ID,
# which Actions sets, name the workflow run whose artifact holds the evidence.

set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
# Paths in the comments are relative to the repository, as the run's artifact holds them.
cd "$root" || exit 2
operate=workshop/operate
tracker=workshop/tracker/tracker.sh
runs="${DEMO_OPERATE_RUNS_DIR:-$operate/runs}"
work="${DEMO_WORK_DIR:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/demo-operate}"
policy="${DEMO_ROLLBACK_POLICY:-$here/policy/rollback-policy.yml}"
folder="$runs/azure-checkout-5xx"
# The alert rule the Operate lab's live telemetry reader reads: the incident class.
incident_class=checkout-5xx

usage() {
  echo "usage: run-operate.sh open | agent <investigate|mitigate|hand-off> | apply <investigate|mitigate|hand-off>" >&2
  exit 2
}

step=${1:-}
phase=${2:-}
case "$step" in
  open) [ $# -eq 1 ] || usage ;;
  agent | apply)
    [ $# -eq 2 ] || usage
    case "$phase" in investigate | mitigate | hand-off) ;; *) usage ;; esac
    ;;
  *) usage ;;
esac

incident() { bash "$operate/incident.sh" "$@"; }

eligible() {
  [ "$(cat "$work/eligible" 2> /dev/null)" = yes ]
}

not_eligible() {
  echo no > "$work/eligible"
  echo "$1"
  exit 0
}

on_label() {
  incident labels "$number" | grep -q -x -F "$1"
}

run_url() {
  if [ -n "${GITHUB_RUN_ID:-}" ] && [ -n "${GITHUB_REPOSITORY:-}" ]; then
    echo "${GITHUB_SERVER_URL:-https://github.com}/$GITHUB_REPOSITORY/actions/runs/$GITHUB_RUN_ID"
  fi
}

# Prints the body of a ticket or incident record: no front matter and no comments.
# Lines that name files on the workflow's runner name the run's artifact instead, and
# the incident record is the incident issue.
body_of() {
  local url artifact
  url=$(run_url)
  artifact="the \`incident-evidence\` artifact of ${url:+[}the workflow run${url:+]($url)}"
  tr -d '\r' < "$1" | awk '
    NR == 1 && $0 == "---" { front = 1; next }
    front { if ($0 == "---") front = 0; next }
    $0 == "## Comments" { exit }
    { print }' | sed -e '/./,$!d' |
    sed -E \
      -e "s|^- Incident record: .*|- Incident record: #$(cat "$work/github-issue" 2> /dev/null)|" \
      -e "s|^- Telemetry: .*|- Telemetry: in $artifact|" \
      -e "s|^- Diagnosis: .*|- Diagnosis: in $artifact|"
}

# Prints the lines after "## Comments" in a record.
comments_of() {
  tr -d '\r' < "$1" | awk 'found { print } $0 == "## Comments" { found = 1 }'
}

# Posts the record's comments since the last sync to the incident issue, then moves the
# issue's labels to the record's.
sync_issue() {
  local issue path skip
  issue=$(cat "$work/github-issue")
  path=$(incident path "$number")
  skip=$(cat "$work/synced")
  comments_of "$path" | tail -n +"$((skip + 1))" | sed -e '/./,$!d' > "$work/comment.md"
  if [ -s "$work/comment.md" ]; then
    gh issue comment "$issue" --body-file "$work/comment.md" > /dev/null ||
      { echo "run-operate: could not comment on incident issue $issue" >&2; return 1; }
  fi
  comments_of "$path" | wc -l | tr -d ' ' > "$work/synced"

  local before=() after=() edit=() label
  while IFS= read -r label; do [ -n "$label" ] && before+=("$label"); done < "$work/labels"
  while IFS= read -r label; do [ -n "$label" ] && after+=("$label"); done < <(incident labels "$number")
  for label in "${after[@]}"; do
    printf '%s\n' "${before[@]}" | grep -q -x -F -- "$label" || edit+=(--add-label "$label")
  done
  for label in "${before[@]}"; do
    printf '%s\n' "${after[@]}" | grep -q -x -F -- "$label" || edit+=(--remove-label "$label")
  done
  if [ ${#edit[@]} -gt 0 ]; then
    gh issue edit "$issue" "${edit[@]}" > /dev/null ||
      { echo "run-operate: could not move the labels of incident issue $issue" >&2; return 1; }
  fi
  printf '%s\n' "${after[@]}" > "$work/labels"
}

# Keeps the record and the alert as the commands left them, for apply to put back.
save() {
  cp "$(incident path "$number")" "$work/record.md"
  cp "$folder/alert.json" "$work/alert.json"
}

restore() {
  cp "$work/record.md" "$(incident path "$number")"
  cp "$work/alert.json" "$folder/alert.json"
}

open() {
  command -v jq > /dev/null || { echo "run-operate: jq is not installed" >&2; exit 1; }
  rm -rf "$work" "$folder"
  mkdir -p "$work" "$runs"

  local alert
  if ! alert=$(bash "$operate/investigation/checks/read-live-telemetry.sh" "$folder" alert 2>&1); then
    printf '%s\n' "$alert"
    not_eligible "no checkout alert to respond to"
  fi
  printf '%s\n' "$alert"
  local id existing condition
  id=$(jq -r '.id' "$folder/alert.json" | tr -d '\r')
  # The relay sends a dispatch when an alert resolves too. Only a firing alert is an incident.
  condition=$(jq -r '.monitorCondition // "Fired"' "$folder/alert.json" | tr -d '\r')
  [ "$condition" = Fired ] || not_eligible "alert $id has resolved; nothing to do"
  existing=$(gh issue list --label incident --state all --limit 200 --json number,body |
    jq -r --arg id "$id" '[.[] | select((.body // "") | contains($id))][0].number // empty' 2> /dev/null)
  [ -z "$existing" ] || not_eligible "alert $id already has incident issue #$existing; nothing to do"

  bash "$operate/investigation/checks/read-live-telemetry.sh" "$folder" revisions > /dev/null ||
    { echo "run-operate: could not read the telemetry of alert $id" >&2; exit 1; }
  number=$(incident open "$folder") || exit 1
  echo "$number" > "$work/incident"
  bash "$root/workshop/azure/checkout-probe.sh" --print-url > "$work/ordering-url" ||
    { echo "run-operate: ordering-api has no address" >&2; exit 1; }

  {
    echo "The \`$incident_class\` alert fired in Azure Monitor, and the Operate workflow of the instructor demonstration opened this incident with no one asked. Its comments follow the incident record: the diagnosis, the rollback, the recovery check and the prevention handoff."
    echo
    body_of "$(incident path "$number")"
    local url
    url=$(run_url)
    [ -z "$url" ] || { echo; echo "Workflow run: $url"; }
  } > "$work/issue-body.md"
  local created issue
  created=$(gh issue create --title "Incident: $(incident field "$number" title)" --body-file "$work/issue-body.md" \
    --label incident --label ready-for-investigation) || { echo "run-operate: could not open the incident issue" >&2; exit 1; }
  issue=${created##*/}
  case "$issue" in '' | *[!0-9]*) echo "run-operate: gh did not print the incident issue's address: $created" >&2; exit 1 ;; esac
  echo "$issue" > "$work/github-issue"
  incident set-field "$number" github-issue "$issue"
  incident labels "$number" > "$work/labels"
  echo 0 > "$work/synced"
  save
  echo yes > "$work/eligible"
  echo "incident $number: opened from alert $id as issue #$issue"
}

# The flags every agent run gets. Shell commands are allowed one by one.
copilot_flags=(--agent incident-response -s --no-ask-user --no-auto-update --disable-builtin-mcps
  --disallow-temp-dir --deny-tool=url --secret-env-vars=GH_TOKEN,COPILOT_GITHUB_TOKEN
  --allow-tool=read
  "--allow-tool=shell(bash workshop/operate/incident.sh show:*)"
  "--allow-tool=shell(bash workshop/operate/incident.sh labels:*)"
  "--allow-tool=shell(bash workshop/operate/incident.sh field:*)")

agent() {
  if ! eligible; then
    echo "no incident; no agent runs"
    return 0
  fi
  number=$(cat "$work/incident")
  local trigger status
  case "$phase" in
    investigate) trigger=ready-for-investigation ;;
    mitigate) trigger=rollback-approved ;;
    hand-off) trigger=recovered ;;
  esac
  if ! on_label "$trigger" || on_label 'escalate to human'; then
    echo "incident $number is not on $trigger; the agent does not $phase"
    return 0
  fi
  case "$phase" in
    investigate)
      copilot -p "Investigate incident $number. The workflow runs the diagnosis check after you." "${copilot_flags[@]}" \
        --allow-tool=write \
        "--allow-tool=shell(bash workshop/operate/investigation/checks/read-telemetry.sh:*)" \
        "--allow-tool=shell(bash workshop/operate/investigation/checks/read-live-telemetry.sh:*)"
      status=$?
      ;;
    mitigate)
      # No write tool: the incident record changes only through the two commands.
      ORDERING_API_URL=$(cat "$work/ordering-url") \
        copilot -p "Mitigate incident $number. ORDERING_API_URL is set to the Azure address." "${copilot_flags[@]}" \
        "--allow-tool=shell(bash workshop/operate/mitigation/checks/rollback-azure.sh:*)" \
        "--allow-tool=shell(bash workshop/operate/mitigation/checks/recovery-check.sh:*)"
      status=$?
      ;;
    hand-off)
      copilot -p "Hand off prevention for incident $number. Write the draft; the workflow files it." "${copilot_flags[@]}" \
        --allow-tool=write
      status=$?
      ;;
  esac
  [ "$status" = 0 ] || echo "incident $number: copilot exited $status; what the agent left decides what happens next"
  return 0
}

# Approves the proposed rollback when the policy grants it for the incident's class and service.
approve_by_policy() {
  local service good grant
  service=$(incident field "$number" service)
  good=$(incident field "$number" known-good-revision)
  grant="auto-rollback: $incident_class on $service"
  if ! tr -d '\r' < "$policy" | grep -q -x -F "$grant"; then
    printf 'The rollback to %s on %s waits for a person. `workshop/demo/policy/rollback-policy.yml` grants no automatic rollback for %s on %s. A person approves it by replacing `rollback-proposed` with `rollback-approved` and runs the Operate lab'"'"'s mitigation by hand.\n' \
      "$good" "$service" "$incident_class" "$service" | incident comment "$number" rollback-policy
    echo "incident $number: rollback-proposed, waiting for a person (no grant for $incident_class on $service)"
    return 0
  fi
  local kept=() label
  while IFS= read -r label; do
    [ "$label" = rollback-proposed ] || kept+=("$label")
  done < <(incident labels "$number")
  incident set-labels "$number" rollback-approved "${kept[@]}"
  printf 'Rollback to %s on %s approved under the standing grant `%s` in `workshop/demo/policy/rollback-policy.yml`. No person approved this rollback.\n' \
    "$good" "$service" "$grant" | incident comment "$number" rollback-policy
  echo "incident $number: rollback-proposed -> rollback-approved (standing grant for $incident_class on $service)"
}

decide_investigate() {
  restore
  bash "$operate/investigation/checks/read-live-telemetry.sh" "$folder" revisions > /dev/null ||
    echo "run-operate: could not read the telemetry again; the diagnosis check uses what open read" >&2
  bash "$operate/investigation/checks/diagnosis-check.sh" "$number" "$runs/$number-diagnosis.json"
  [ $? = 2 ] && { echo "run-operate: the diagnosis check changed nothing" >&2; return 1; }
  if on_label rollback-proposed; then approve_by_policy; fi
  return 0
}

decide_mitigate() {
  local label
  for label in rollback-approved rolled-back; do
    on_label "$label" || continue
    incident escalate "$number" incident-response "$label" \
      "the incident-response agent ended its mitigation with the incident on \`$label\`: it did not run $([ "$label" = rollback-approved ] && echo 'the rollback tool' || echo 'the recovery check')." \
      "the workflow ran the agent once with \`Mitigate incident $number.\`, with the rollback tool and the recovery check as its only commands." \
      "restore the known-good revision with the Operate lab's commands and run the recovery check by hand."
    echo "incident $number: $label -> escalate to human (the agent stopped)"
  done
  return 0
}

decide_hand_off() {
  restore
  bash "$operate/prevention-handoff/checks/file-follow-up.sh" "$number" "$runs/$number-follow-up.json"
  [ $? = 2 ] && { echo "run-operate: the tracker write action changed nothing" >&2; return 1; }
  local ticket
  ticket=$(incident field "$number" follow-up)
  [ -n "$ticket" ] || return 0
  local path title created prevention
  path=$(bash "$tracker" path "$ticket") || return 1
  title=$(tr -d '\r' < "$path" | sed -n 's/^title: //p' | head -1)
  # The approval came from the standing grant, not from a person relabelling.
  local grant
  grant=$(comments_of "$(incident path "$number")" | sed -n 's/^Rollback to .* approved under the standing grant `\(.*\)` in .*/\1/p' | tail -n 1)
  body_of "$path" | if [ -n "$grant" ]; then
    sed "s|The rollback was approved by relabelling the incident to \`rollback-approved\`.|The rollback was approved under the standing grant \`$grant\` in \`workshop/demo/policy/rollback-policy.yml\`, with no person asked.|"
  else
    cat
  fi > "$work/prevention.md"
  created=$(gh issue create --title "$title" --body-file "$work/prevention.md" --label needs-triage) ||
    { echo "run-operate: could not open the prevention issue" >&2; return 1; }
  prevention=${created##*/}
  printf 'Prevention issue: #%s, on `needs-triage`. Intake starts on it.\n' "$prevention" | incident comment "$number" prevention-handoff
  echo "incident $number: prevention issue #$prevention on needs-triage"
}

apply() {
  if ! eligible; then
    echo "no incident; nothing to apply"
    return 0
  fi
  number=$(cat "$work/incident")
  local trigger
  case "$phase" in
    investigate) trigger=ready-for-investigation ;;
    mitigate) trigger=rollback-approved ;;
    hand-off) trigger=recovered ;;
  esac
  case "$phase" in
    investigate | hand-off)
      if ! grep -q -x -F "$trigger" "$work/labels" || grep -q -x -F 'escalate to human' "$work/labels"; then
        echo "incident $number was not on $trigger; nothing to apply"
        return 0
      fi
      ;;
  esac
  case "$phase" in
    investigate) decide_investigate || return 1 ;;
    mitigate) decide_mitigate || return 1 ;;
    hand-off) decide_hand_off || return 1 ;;
  esac
  save
  sync_issue || return 1
  if on_label follow-up-filed; then
    gh issue close "$(cat "$work/github-issue")" --reason completed > /dev/null ||
      { echo "run-operate: could not close the incident issue" >&2; return 1; }
  fi
  if on_label 'escalate to human'; then
    echo "::warning::incident $number was escalated to a human in $phase"
  fi
  return 0
}

case "$step" in
  open) open ;;
  agent) agent ;;
  apply) apply ;;
esac
