#!/usr/bin/env bash
# Sample rollout command for the Azure walkthrough (workshop/deploy/README.md).
#
# Takes a deployed revision of ordering-api through the canary steps for one work
# ticket on ready-for-deploy. At each step it proposes the traffic change, applies
# it once approved, collects health evidence for the revision
# (rollout-verification/samples/collect-evidence.sh) and asks the release policy
# (release-control/samples/release-policy.sh) what to do:
#   WIDEN      go on to the next step. After the last step the ticket is closed
#              with the final exposure and the health evidence.
#   HOLD       keep the current exposure and record why. Run the command again later.
#   ROLL BACK  propose the rollback, apply it once approved, and record the
#              outcome. The ticket stays with Deploy on ready-for-deploy.
# A traffic change or rollback that still fails after Deploy's retry limit in
# workshop/escalation/limits.yml escalates (workshop/escalation/README.md): escalate to human replaces
# ready-for-deploy, with a record of what happened, what was tried and the
# decision needed.
#
# Every traffic change waits for a person to type y, unless a standing grant
# covers it: --auto rollback applies rollbacks, --auto widen applies widening.
# The two are separate grants.
#
# Usage:
#   bash workshop/deploy/release-control/samples/rollout.sh --ticket <number> --revision <name>
#        [--steps <weights>] [--auto <grants>] [--evidence-dir <dir>]
#        [--probes <n>] [--settle <seconds>] [--resource-group <name>] [--subscription <id>]
#
#   --steps <weights>     the traffic weights in percent, rising (default 10,50,100)
#   --auto <grants>       widen, rollback or widen,rollback (default none)
#   --evidence-dir <dir>  where the evidence files go (default workshop/tracker/runs)
#   --probes, --settle, --resource-group, --subscription
#                         passed to the evidence collector and the deployment script
#
# Prints one result line:
#   ROLLED OUT   the revision has the last step's traffic and the ticket is closed. Exit code 0.
#   HELD         the exposure stays where it is. Exit code 1.
#   ROLLED BACK  the revision has no traffic and is deactivated. Exit code 2.
#   ESCALATED    a traffic change failed; the ticket waits for a person. Exit code 3.
#   NOT STARTED  the ticket is not on ready-for-deploy. Exit code 5.
# A usage error exits 64.
#
# TRACKER_DIR and TRACKER_NOW pass through to the tracker. DEPLOY_APP and DEPLOY_PROBE
# pass through to the deployment script and the evidence collector. Needs jq.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
deploy=workshop/deploy/deployment/samples/deploy-revision.sh
collect=workshop/deploy/rollout-verification/samples/collect-evidence.sh
policy=workshop/deploy/release-control/samples/release-policy.sh
tracker=workshop/tracker/tracker.sh
limit=workshop/escalation/limit.sh
author=rollout
app=${DEPLOY_APP:-ordering-api}

ticket=""
revision=""
steps=10,50,100
grants=""
evidence_dir=workshop/tracker/runs
collect_options=()
azure_options=()

usage() {
  echo "usage: $0 --ticket <number> --revision <name> [--steps <weights>] [--auto <grants>] [--evidence-dir <dir>] [--probes <n>] [--settle <seconds>] [--resource-group <name>] [--subscription <id>]" >&2
  exit 64
}

while [ "$#" -gt 0 ]; do
  case "$1" in
    --ticket) [ "$#" -ge 2 ] || usage; ticket=$2; shift 2 ;;
    --revision) [ "$#" -ge 2 ] || usage; revision=$2; shift 2 ;;
    --steps) [ "$#" -ge 2 ] || usage; steps=$2; shift 2 ;;
    --auto) [ "$#" -ge 2 ] || usage; grants=$2; shift 2 ;;
    --evidence-dir) [ "$#" -ge 2 ] || usage; evidence_dir=$2; shift 2 ;;
    --probes | --settle) [ "$#" -ge 2 ] || usage; collect_options+=("$1" "$2"); shift 2 ;;
    --resource-group | --subscription) [ "$#" -ge 2 ] || usage; azure_options+=("$1" "$2"); shift 2 ;;
    *) usage ;;
  esac
done
[ -n "$ticket" ] && [ -n "$revision" ] || usage

weights=()
previous=0
for weight in ${steps//,/ }; do
  case "$weight" in '' | *[!0-9]*) usage ;; esac
  [ "$weight" -gt "$previous" ] && [ "$weight" -le 100 ] || usage
  weights+=("$weight")
  previous=$weight
done
[ "${#weights[@]}" -gt 0 ] || usage

auto_widen=""
auto_rollback=""
for grant in ${grants//,/ }; do
  case "$grant" in
    widen) auto_widen=1 ;;
    rollback) auto_rollback=1 ;;
    *) usage ;;
  esac
done

bash "$tracker" path "$ticket" > /dev/null || exit 64
if ! bash "$tracker" labels "$ticket" | grep -q -x ready-for-deploy; then
  echo "NOT STARTED: ticket $ticket is not on ready-for-deploy. Its labels: $(bash "$tracker" labels "$ticket" | paste -s -d , -)"
  exit 5
fi
mkdir -p "$evidence_dir"

decisions=""
last_evidence=""
record_decision() {
  decisions="$decisions| $1% | $2 | \`$3\` |"$'\n'
}

# Asks the person at the terminal, unless the standing grant $1 covers the change.
# Sets $authorized to how the change was authorized. Returns 1 when it was declined.
approve() {
  local granted=$1 grant_name=$2 question=$3 answer=""
  if [ -n "$granted" ]; then
    echo "PROPOSED: $question Applied under the standing grant --auto $grant_name."
    authorized="under the standing grant --auto $grant_name"
    return 0
  fi
  printf 'PROPOSED: %s Approve? [y/N] ' "$question"
  read -r answer || answer=""
  [ -t 0 ] || echo "$answer"
  case "$answer" in
    y | Y | yes)
      authorized="approved at the terminal"
      return 0
      ;;
  esac
  return 1
}

evidence_block() {
  echo '```json'
  cat "$1"
  echo '```'
}

decision_table() {
  echo "| Step | Decision | Evidence |"
  echo "| --- | --- | --- |"
  printf '%s' "$decisions"
}

hold() {
  local weight=$1 reason=$2
  {
    echo "Held at $weight%. $revision keeps $weight% of the traffic."
    echo
    echo "$reason"
    echo
    [ -z "$decisions" ] || { decision_table; echo; }
    [ -z "$last_evidence" ] || evidence_block "$last_evidence"
    echo
    echo "The ticket stays on \`ready-for-deploy\`. Run the rollout command again to collect new evidence."
  } | bash "$tracker" comment "$ticket" "$author"
  echo "HELD: $revision stays at $weight%. Ticket $ticket stays on ready-for-deploy."
  exit 1
}

escalate() {
  local happened=$1 tried=$2
  local kept=()
  while IFS= read -r label; do
    [ "$label" = ready-for-deploy ] || kept+=("$label")
  done < <(bash "$tracker" labels "$ticket")
  bash "$tracker" set-labels "$ticket" "escalate to human" "${kept[@]}"
  {
    echo "Escalated to a human by the rollout command."
    echo
    echo "What happened: $happened"
    echo
    echo "What was tried: $tried"
    echo
    echo "Decision needed: check the traffic of $app with \`az containerapp ingress traffic show --name $app\` and set it by hand, or fix the cause. To run the rollout command again, replace \`escalate to human\` with \`ready-for-deploy\`."
  } | bash "$tracker" comment "$ticket" "$author"
  echo "ESCALATED: $happened Ticket $ticket is on escalate to human."
  exit 3
}

# Runs the deployment script, and again up to Deploy's retry limit in
# workshop/escalation/limits.yml while it fails. Leaves its output in $output and
# the number of tries in $tries.
deploy_with_retries() {
  local retries
  retries=$(bash "$limit" deploy 2> /dev/null) || retries=0
  tries=0
  while :; do
    tries=$((tries + 1))
    output=$(bash "$deploy" "$@" "${azure_options[@]}" 2>&1) && return 0
    [ "$tries" -le "$retries" ] || return 1
  done
}

# A second run picks up where the last one stopped and never lowers the exposure.
current=$(az containerapp revision show --name "$app" --revision "$revision" "${azure_options[@]}" \
  --query properties.trafficWeight --output tsv 2> /dev/null | tr -d '\r')
case "$current" in '' | *[!0-9]*) current=0 ;; esac

echo "rollout of $revision for ticket $ticket, in steps of ${steps//,/, }%"
for weight in "${weights[@]}"; do
  [ "$weight" -ge "$current" ] || continue

  if [ "$weight" -gt "$current" ]; then
    if ! approve "$auto_widen" widen "give $revision $weight% of the traffic."; then
      hold "$current" "The change to $weight% was proposed and declined."
    fi
    if ! deploy_with_retries traffic --revision "$revision" --weight "$weight"; then
      printf '%s\n' "$output"
      escalate "the traffic change to $weight% for $revision failed: $(printf '%s\n' "$output" | tail -n 1)" \
        "\`$deploy traffic --revision $revision --weight $weight\`, $tries times, as Deploy's limit in \`workshop/escalation/limits.yml\` allows. $revision kept the exposure it had."
    fi
    printf '%s\n' "$output"
    current=$weight
  fi

  evidence="$evidence_dir/$ticket-$revision-$weight.json"
  bash "$collect" --revision "$revision" --output "$evidence" "${collect_options[@]}" "${azure_options[@]}"
  last_evidence=$evidence
  decision=$(bash "$policy" --revision "$revision" "$evidence" 2>&1)
  policy_code=$?
  echo "$decision"
  record_decision "$weight" "$decision" "$evidence"

  case "$policy_code" in
    0) ;;
    2)
      if ! approve "$auto_rollback" rollback "roll back $revision: give the revision that served before it all the traffic and deactivate $revision."; then
        hold "$weight" "The release policy said: $decision. The rollback was proposed and declined."
      fi
      if ! deploy_with_retries rollback --revision "$revision"; then
        printf '%s\n' "$output"
        escalate "the rollback of $revision at $weight% failed: $(printf '%s\n' "$output" | tail -n 1)" \
          "\`$deploy rollback --revision $revision\`, $tries times, as Deploy's limit allows, after the release policy said: $decision"
      fi
      printf '%s\n' "$output"
      {
        echo "Rolled back. $revision had $weight% of the traffic when the release policy decided."
        echo
        echo "$decision"
        echo
        echo "The rollback was $authorized. Outcome: $(printf '%s\n' "$output" | tail -n 1)"
        echo
        decision_table
        echo
        evidence_block "$evidence"
        echo
        echo "The ticket stays with Deploy on \`ready-for-deploy\`. $revision is not deployed again; the change needs a new accepted revision."
      } | bash "$tracker" comment "$ticket" "$author"
      echo "ROLLED BACK: $revision has no traffic and is deactivated. Ticket $ticket stays with Deploy."
      exit 2
      ;;
    *) hold "$weight" "The release policy said: $decision" ;;
  esac
done

# Every step widened: close the ticket with the final exposure and its evidence.
final=${weights[${#weights[@]} - 1]}
others=$(az containerapp revision list --name "$app" "${azure_options[@]}" \
  --query '[?properties.active].[name, properties.trafficWeight]' --output tsv 2> /dev/null | tr -d '\r' |
  awk -F '\t' -v skip="$revision" '$1 != skip && $1 != "" { printf "%s%s has %s%%", sep, $1, $2; sep = ", " }')
kept=()
while IFS= read -r label; do
  [ "$label" = ready-for-deploy ] || kept+=("$label")
done < <(bash "$tracker" labels "$ticket")
{
  echo "Rolled out. $revision has $final% of the traffic.${others:+ $others and stays active as the revision to recover to.}"
  echo
  decision_table
  echo
  echo "Health evidence at $final%:"
  echo
  evidence_block "$last_evidence"
} | bash "$tracker" comment "$ticket" "$author"
bash "$tracker" set-labels "$ticket" "${kept[@]}"
bash "$tracker" close "$ticket"
echo "ROLLED OUT: $revision has $final% of the traffic. Ticket $ticket is closed."
