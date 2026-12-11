#!/usr/bin/env bash
# The Azure rollback tool: the Azure variant of rollback.sh, for the Azure walkthrough
# in workshop/operate/README.md (section Optional). It restores the known-good revision
# that the diagnosis check recorded on an incident, and only when a person has approved it.
#
#   bash workshop/operate/mitigation/checks/rollback-azure.sh <incident number> [--timeout <seconds>]
#
# On Azure Container Apps the known-good revision still exists after the faulty one
# took its traffic. The rollback sends all traffic of ordering-api back to it, with
# workshop/azure/checkout-revision.sh deploy, and builds or creates nothing.
#
# Needs rollback-approved on the incident. The approval is the relabel from
# rollback-proposed to rollback-approved, done by a person.
#   Exit 0  the revision takes all traffic. rollback-approved becomes rolled-back.
#   Exit 1  the revision does not exist in Azure, the service is not ordering-api, or the
#           traffic change failed. rollback-approved becomes escalate to human, with the record.
#   Exit 2  no approval, or a usage error. Nothing changes.
#
# AZURE_RESOURCE_GROUP and AZURE_SUBSCRIPTION_ID choose the environment.
# INCIDENTS_DIR and TRACKER_NOW pass through to the incident record.

set -u
here=$(cd "$(dirname "$0")" && pwd)
operate="$here/../.."
deploy="$operate/../azure/checkout-revision.sh"
incident() { bash "$operate/incident.sh" "$@"; }
resource_group=${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}
subscription=${AZURE_SUBSCRIPTION_ID:-}

number=${1:-}
[ $# -gt 0 ] && shift
[ -n "$number" ] || { echo "usage: rollback-azure.sh <incident number> [--timeout <seconds>]" >&2; exit 2; }
incident path "$number" > /dev/null || exit 2

if ! incident labels "$number" | grep -q -x -F rollback-approved; then
  echo "REFUSED: incident $number has no rollback-approved label. A person approves the proposed rollback by replacing rollback-proposed with rollback-approved."
  exit 2
fi

revision=$(incident field "$number" known-good-revision)
service=$(incident field "$number" service)
service=${service:-ordering-api}
name="$service--$revision"
scope=(--resource-group "$resource_group")
[ -z "$subscription" ] || scope+=(--subscription "$subscription")

if [ "$service" != ordering-api ]; then
  incident escalate "$number" rollback rollback-approved \
    "the rollback was approved for the service '$service', and the Azure rollback tool restores revisions of ordering-api only." \
    "the Azure rollback tool read the incident and moved no traffic." \
    "choose the recovery action for $service. To try the rollback again, replace \`escalate to human\` with \`rollback-approved\`."
  echo "incident $number: rollback-approved -> escalate to human (service $service)"
  exit 1
fi

if [ -z "$revision" ] || ! az containerapp revision show --name "$service" --revision "$name" "${scope[@]}" --query name --output none > /dev/null 2>&1; then
  incident escalate "$number" rollback rollback-approved \
    "the rollback was approved, but the known-good revision recorded on the incident, '$revision', is not a revision of $service in $resource_group: Azure has no $name." \
    "the Azure rollback tool looked up \`$name\` with \`az containerapp revision show\` and moved no traffic." \
    "choose the revision to restore. Set the known-good-revision field of the incident and replace \`escalate to human\` with \`rollback-approved\`, or with \`ready-for-investigation\` to investigate again."
  echo "incident $number: rollback-approved -> escalate to human (no revision $name)"
  exit 1
fi

echo "restoring $revision on $service in $resource_group"
output=$(bash "$deploy" deploy "$revision" --resource-group "$resource_group" ${subscription:+--subscription "$subscription"} "$@" 2>&1)
code=$?
printf '%s\n' "$output"
result=$(printf '%s\n' "$output" | tail -n 1)

if [ "$code" != 0 ]; then
  incident escalate "$number" rollback rollback-approved \
    "the approved rollback to $revision on $service did not go live. The traffic change exited $code: $result" \
    "the Azure rollback tool ran \`bash workshop/azure/checkout-revision.sh deploy $revision\` once." \
    "find out why the traffic did not move and decide how to recover. To try the rollback again, replace \`escalate to human\` with \`rollback-approved\`."
  echo "incident $number: rollback-approved -> escalate to human (traffic change exited $code)"
  exit 1
fi

kept=()
while IFS= read -r label; do
  [ "$label" = rollback-approved ] || kept+=("$label")
done < <(incident labels "$number")
incident set-labels "$number" rolled-back "${kept[@]}"
incident set-field "$number" active-revision "$revision"
{
  echo "Restored $revision on $service in Azure Container Apps: $name takes all traffic again."
  echo
  echo '```'
  echo "$result"
  echo '```'
  echo
  echo "Next: the recovery check against the Azure address, \`ORDERING_API_URL=\$(bash workshop/azure/checkout-probe.sh --print-url) bash workshop/operate/mitigation/checks/recovery-check.sh $number\`."
} | incident comment "$number" rollback
echo "incident $number: rollback-approved -> rolled-back ($revision on $service)"
