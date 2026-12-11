#!/usr/bin/env bash
# Runs one activity on one GitHub issue for the instructor demonstration.
# The demonstration's workflows call it in steps. See workshop/demo/README.md.
#
#   bash workshop/demo/run-activity.sh <step> <activity> <number>
#
# The activities are triage, classification, spec-writing, implementation and
# deployment, which start on the issue's state label and take the issue's number, and
# review, which starts on a pull request event and takes the pull request's number.
#
# mirror  reads the issue with `gh issue view` and writes it as a ticket of the Markdown
#         tracker, with the same number, labels and comments. For review it first reads
#         the pull request: only an open pull request from candidate/<n> into main is
#         reviewed, for issue <n>, and its approving reviews become approvals on the
#         ticket. For implementation and review it fetches candidate/<n> from origin.
#         It records whether the ticket is eligible for the activity
#         (workshop/escalation/eligible.sh, and for implementation and deployment the
#         category in policy/build-policy.yml or policy/deploy-policy.yml). When it is
#         not, the later steps do nothing.
# agent   runs the activity's agents with headless Copilot CLI. A prompt holds the issue
#         number and nothing else: the agents read the title and body from the ticket
#         file. A failed agent run is not an error here: what the agent left decides.
# checks  review only: runs the checks runner on the candidate. It runs the candidate's
#         code, so its workflow step gets no secret.
# apply   puts the mirrored ticket back as it was before the agents ran and lets the
#         lab's own commands decide on what the agents left: the schema check, the
#         build-ready check and graduation, the handoff command, the findings check,
#         the risk assessment and the merge check. For deployment it runs no agent: it
#         builds the accepted revision that the merge check named, deploys it as a new
#         revision of the Catalog API and runs the Deploy lab's rollout command under the
#         grants in policy/deploy-policy.yml. Then it brings GitHub in line, in this
#         order: the commit status of each check, the merge of the pull request, the
#         spec in the issue body, one issue
#         comment with what the commands wrote, the labels, and for implementation the
#         push of candidate/<n> and its pull request. A label or a pull request starts
#         the next workflow, so those come last. A verified rollout closes the issue,
#         after its labels.
#
# Exit 0 when the step did its work or had nothing to do, 1 when GitHub or a command
# failed in a way that left the issue's labels as they were, 2 for a usage error.
#
# Needs jq, git, gh and, for agent, copilot. GH_TOKEN and GH_REPO pass through to gh,
# and COPILOT_GITHUB_TOKEN to copilot. TRACKER_DIR passes through to the tracker.
# REVIEW_REPO is the git repository (default: the one this file is in).
# DEMO_RUNS_DIR is where agents write their output (default workshop/tracker/runs).
# DEMO_WORK_DIR holds the state between the steps (default $RUNNER_TEMP/demo-<activity>-<number>).
# DEMO_GRADUATION_POLICY, DEMO_MERGE_POLICY, DEMO_BUILD_POLICY and DEMO_DEPLOY_POLICY
# replace the files in policy/. For deployment, az must be signed in; AZURE_RESOURCE_GROUP
# and AZURE_SUBSCRIPTION_ID choose the environment, and DEMO_ROLLOUT_SETTLE replaces the
# two minutes the evidence collector waits for Azure Monitor at each step.

set -u
here=$(cd "$(dirname "$0")" && pwd)
root=$(cd "$here/../.." && pwd)
tracker="$root/workshop/tracker/tracker.sh"
spec_checks="$root/workshop/specification/spec-writing/checks"
review_checks="$root/workshop/review/review/checks"

usage() {
  echo "usage: run-activity.sh <mirror|agent|checks|apply> <triage|classification|spec-writing|implementation|review|deployment> <number>" >&2
  exit 2
}

[ $# -eq 3 ] || usage
step=$1
activity=$2
number=$3
case "$step" in mirror | agent | checks | apply) ;; *) usage ;; esac
case "$number" in '' | *[!0-9]*) echo "run-activity: not a number: $number" >&2; usage ;; esac
case "$activity" in
  triage)
    gate="$root/workshop/intake/triage/checks/triage-gate.sh"
    prompt="Triage ticket $number."
    ;;
  classification)
    gate="$root/workshop/intake/classification/checks/classification-gate.sh"
    prompt="Classify ticket $number."
    ;;
  spec-writing | implementation | review | deployment) ;;
  *)
    echo "run-activity: the demonstration runs triage, classification, spec-writing, implementation, review and deployment, not $activity" >&2
    usage
    ;;
esac

repo="${REVIEW_REPO:-$root}"
export REVIEW_REPO="$repo"
tickets="${TRACKER_DIR:-$root/workshop/tracker/tickets}"
runs="${DEMO_RUNS_DIR:-$root/workshop/tracker/runs}"
work="${DEMO_WORK_DIR:-${RUNNER_TEMP:-${TMPDIR:-/tmp}}/demo-$activity-$number}"
export GRADUATION_POLICY="${DEMO_GRADUATION_POLICY:-$here/policy/graduation-policy.yml}"
merge_policy="${DEMO_MERGE_POLICY:-$here/policy/merge-policy.yml}"
build_policy="${DEMO_BUILD_POLICY:-$here/policy/build-policy.yml}"
deploy_policy="${DEMO_DEPLOY_POLICY:-$here/policy/deploy-policy.yml}"

# What the demonstration rolls out: the Catalog API, which the prepared issue changes,
# probed with the request its acceptance criteria name.
export DEPLOY_APP="${DEPLOY_APP:-catalog-api}"
export DEPLOY_PROBE="${DEPLOY_PROBE:-workshop/demo/catalog-probe.sh}"
deploy_project=src/Catalog.API/Catalog.API.csproj

# The issue the activity works on: the number given, or for review the one mirror found.
issue=$number
if [ "$activity" = review ] && [ -f "$work/issue" ]; then
  issue=$(cat "$work/issue")
fi

# git on the repository, signed in to origin with gh's token (GH_TOKEN), so that the
# checkout keeps no credentials on disk.
remote_git() {
  git -C "$repo" -c credential.helper= -c 'credential.helper=!gh auth git-credential' "$@"
}

eligible() {
  [ "$(cat "$work/eligible" 2> /dev/null)" = yes ]
}

not_eligible() {
  echo no > "$work/eligible"
  echo "$1"
  exit 0
}

# Prints the lines after "## Comments" in a ticket file.
comments_of() {
  tr -d '\r' < "$1" | awk 'found { print } $0 == "## Comments" { found = 1 }'
}

mirror() {
  command -v jq > /dev/null || { echo "run-activity: jq is not installed" >&2; exit 1; }
  rm -rf "$work"
  mkdir -p "$work" "$tickets"

  if [ "$activity" = review ]; then
    gh pr view "$number" --json number,headRefName,baseRefName,state,headRefOid,reviews > "$work/pr.json" ||
      { echo "run-activity: could not read pull request $number" >&2; exit 1; }
    local head base state
    head=$(jq -r '.headRefName' "$work/pr.json" | tr -d '\r')
    base=$(jq -r '.baseRefName' "$work/pr.json" | tr -d '\r')
    state=$(jq -r '.state' "$work/pr.json" | tr -d '\r')
    if ! printf '%s\n' "$head" | grep -q -x -E 'candidate/[0-9]+' || [ "$base" != main ] || [ "$state" != OPEN ]; then
      not_eligible "pull request $number is not an open pull request from a candidate branch into main: nothing to review"
    fi
    issue=${head#candidate/}
    echo "$issue" > "$work/issue"
  fi

  gh issue view "$issue" --json number,title,body,labels,comments > "$work/issue.json" ||
    { echo "run-activity: could not read issue $issue" >&2; exit 1; }

  local old
  for old in "$tickets/$issue"-*.md; do [ -f "$old" ] && rm -f "$old"; done
  # The title, body and comments are data. They are written to the ticket file and
  # never reach a command line. A comment the factory posted starts with the tracker's
  # own "### <author>, <time>" heading and is kept as it is; any other gets one.
  local path="$tickets/$issue-issue.md" approvals=""
  if [ "$activity" = review ]; then
    # An approving review of a commit is the approval of that revision, as approve.sh writes it.
    approvals=$(jq -r --arg branch "candidate/$issue" '
      .reviews[]? | select(.state == "APPROVED" and (.commit.oid // "") != "") |
      select((.author.login // "") | test("^[A-Za-z0-9-]+$")) |
      "", "### \(.author.login), \(.submittedAt // "")", "", "Approved `\($branch)` at `\(.commit.oid)`."' "$work/pr.json" | tr -d '\r')
  fi
  {
    echo "---"
    echo "id: $issue"
    printf 'title: %s\n' "$(jq -r '.title' "$work/issue.json" | tr -d '\r\n')"
    echo "labels: "
    echo "---"
    echo
    jq -r '.body // ""' "$work/issue.json" | tr -d '\r'
    jq -r '
      (.comments // []) as $comments |
      if ($comments | length) == 0 then empty else
        "", "## Comments",
        ($comments[] |
          (.body // "" | gsub("\r"; "")) as $body |
          "",
          (if ($body | startswith("### ")) then $body
           else "### \(.author.login // "someone"), \(.createdAt // "")\n\n\($body)" end))
      end' "$work/issue.json" | tr -d '\r'
    if [ -n "$approvals" ]; then
      [ "$(jq '.comments // [] | length' "$work/issue.json")" != 0 ] || printf '\n## Comments\n'
      printf '%s\n' "$approvals"
    fi
  } > "$path.new"
  mv "$path.new" "$path"
  local labels=()
  while IFS= read -r label; do
    case "$label" in *,*) echo "run-activity: label '$label' has a comma; the tracker cannot hold it, and it is left out" >&2 ;; *) labels+=("$label") ;; esac
  done < <(jq -r '.labels[].name' "$work/issue.json" | tr -d '\r')
  bash "$tracker" set-labels "$issue" "${labels[@]}" > /dev/null || exit 1
  printf '%s\n' "${labels[@]}" > "$work/labels-before"
  cp "$path" "$work/ticket.md"
  cp "$path" "$work/mirrored.md"

  local reason
  if ! reason=$(bash "$root/workshop/escalation/eligible.sh" "$issue" "$activity"); then
    not_eligible "issue $issue: $reason"
  fi

  if [ "$activity" = implementation ] || [ "$activity" = deployment ]; then
    # The state label starts the activity only for a category a person authorized.
    local category authorized policy=$build_policy key=auto-trigger what="triggers the implementation agent" who="A developer runs it."
    if [ "$activity" = deployment ]; then
      policy=$deploy_policy key=auto-deploy what="rolls out" who="A developer runs the rollout command."
    fi
    category="$(printf '%s\n' "${labels[@]}" | sed -n 's/^type://p' | head -1)/$(printf '%s\n' "${labels[@]}" | sed -n 's/^size://p' | head -1)"
    authorized=$(tr -d '\r' < "$policy" | sed -n -E "s/^$key:[[:space:]]*([^[:space:]#]+).*/\\1/p")
    if ! printf '%s\n' "$authorized" | grep -q -x -F "$category"; then
      not_eligible "issue $issue is $category. The demonstration $what by itself only for $(printf '%s\n' "$authorized" | paste -s -d ',' - | sed 's/,/, /g') ($policy). $who"
    fi
  fi

  if [ "$activity" = implementation ] || [ "$activity" = review ]; then
    git -C "$repo" show-ref --verify --quiet refs/heads/main ||
      { echo "run-activity: there is no branch main in $repo" >&2; exit 1; }
    if remote_git ls-remote --exit-code --heads origin "candidate/$issue" > /dev/null 2>&1; then
      remote_git fetch -q origin "+refs/heads/candidate/$issue:refs/heads/candidate/$issue" ||
        { echo "run-activity: could not fetch candidate/$issue" >&2; exit 1; }
    elif [ "$activity" = review ]; then
      echo "run-activity: origin has no branch candidate/$issue" >&2
      exit 1
    fi
  fi

  echo yes > "$work/eligible"
  echo "issue $issue: $reason"
}

# The flags every agent run gets. Shell commands are allowed one by one.
copilot_flags=(-s --no-ask-user --no-auto-update --disable-builtin-mcps --disallow-temp-dir
  --deny-tool=url --secret-env-vars=GH_TOKEN,COPILOT_GITHUB_TOKEN)

agent() {
  if ! eligible; then
    echo "issue $issue: not eligible for $activity; no agent runs"
    return 0
  fi
  mkdir -p "$runs"
  local status=0
  case "$activity" in
    triage | classification)
      rm -f "$runs/$issue-$activity.json"
      copilot -p "$prompt" --agent "$activity" -s --no-ask-user --no-auto-update \
        --disable-builtin-mcps --disallow-temp-dir \
        --allow-tool=read --allow-tool=write --deny-tool=shell --deny-tool=url \
        --secret-env-vars=GH_TOKEN,COPILOT_GITHUB_TOKEN
      status=$?
      ;;
    spec-writing)
      copilot -p "Draft the spec of ticket $issue with the to-spec skill." "${copilot_flags[@]}" \
        --allow-tool=read \
        "--allow-tool=shell(bash workshop/tracker/tracker.sh show:*)" \
        "--allow-tool=shell(bash workshop/tracker/tracker.sh labels:*)" \
        "--allow-tool=shell(bash workshop/specification/spec-writing/checks/write-spec.sh:*)"
      status=$?
      copilot -p "Critique the spec of ticket $issue." --agent spec-critic "${copilot_flags[@]}" \
        --allow-tool=read \
        "--allow-tool=shell(bash workshop/tracker/tracker.sh show:*)" \
        "--allow-tool=shell(bash workshop/tracker/tracker.sh comment:*)"
      local critic=$?
      [ "$critic" = 0 ] || status=$critic
      ;;
    implementation)
      rm -f "$runs/$issue-implementation-escalation.md"
      # The Build lab's own invocation, with its allow and deny lists. It adds --no-ask-user itself.
      IMPLEMENT_COPILOT="${IMPLEMENT_COPILOT:-copilot ${copilot_flags[*]/--no-ask-user/}}" \
        bash "$root/workshop/build/implementation/samples/implement.sh" "$issue"
      status=$?
      ;;
    deployment)
      echo "issue $issue: deployment runs no agent; the apply step deploys and rolls out"
      return 0
      ;;
    review)
      rm -f "$runs/$issue-review.json"
      copilot -p "Review the candidate of ticket $issue." --agent candidate-review "${copilot_flags[@]}" \
        --allow-tool=read --allow-tool=write \
        "--allow-tool=shell(git diff:*)" "--allow-tool=shell(git show:*)" \
        "--allow-tool=shell(bash workshop/review/candidate.sh show:*)" \
        "--allow-tool=shell(bash workshop/tracker/tracker.sh show:*)" \
        "--allow-tool=shell(bash workshop/escalation/eligible.sh:*)"
      status=$?
      ;;
  esac
  echo "$status" > "$work/agent-status"
  [ "$status" = 0 ] || echo "issue $issue: copilot exited $status; what the agent left decides what happens next"
  return 0
}

# Puts the mirrored ticket back, or the one the checks step saved, and keeps what the
# agents left in $work/agent.md.
restore() {
  local path
  rm -f "$work/agent.md"
  for path in "$tickets/$issue"-*.md; do
    [ -f "$path" ] || continue
    [ -f "$work/agent.md" ] || cp "$path" "$work/agent.md"
    rm -f "$path"
  done
  cp "$work/ticket.md" "$tickets/$issue-issue.md"
}

checks() {
  if [ "$activity" != review ]; then
    echo "run-activity: only review has a checks step" >&2
    exit 2
  fi
  if ! eligible; then
    echo "issue $issue: not eligible for review; no check runs"
    return 0
  fi
  restore
  bash "$review_checks/run-checks.sh" "$issue"
  [ $? = 2 ] && { echo "run-activity: the checks runner changed nothing" >&2; return 1; }
  # The results stay on the ticket that apply starts from.
  cp "$tickets/$issue-issue.md" "$work/ticket.md"
  return 0
}

ticket_path() {
  echo "$tickets/$issue-issue.md"
}

# Replaces the trigger label with escalate to human and writes the three-part record.
# Usage: escalate <author> <trigger label> <what happened> <what was tried> <decision needed>
escalate() {
  local author=$1 trigger=$2
  printf 'What happened: %s\n\nWhat was tried: %s\n\nDecision needed: %s\n' "$3" "$4" "$5" |
    bash "$root/workshop/escalation/escalate.sh" "$issue" "$trigger" "$author" \
      --by "the $activity workflow of the demonstration" > /dev/null
  echo "issue $issue: $trigger -> escalate to human"
}

# Specification: the draft goes into the ticket with the lab's command, the newest
# critique of this run is kept, and graduation decides.
decide_spec() {
  local tried="the workflow ran to-spec and then spec-critic, once each. The demonstration runs one round between them. No label moved before this escalation."
  local decision="edit the spec in the issue body and approve it by replacing \`escalate to human\` with \`ready-for-build\`, or replace it with \`ready-for-spec\` to have to-spec draft again."
  local spec=""
  [ -f "$work/agent.md" ] && spec=$(tr -d '\r' < "$work/agent.md" | awk '
    /^## / { inside = ($0 == "## Spec") }
    inside')
  if [ -z "$spec" ]; then
    escalate spec-writing ready-for-spec "to-spec wrote no spec into the ticket." "$tried" "$decision"
    return 0
  fi
  local written status
  written=$(printf '%s\n' "$spec" | bash "$spec_checks/write-spec.sh" "$issue" 2>&1)
  status=$?
  # Exit 1: the round limit was reached, and the command escalated the ticket itself.
  if [ "$status" = 1 ]; then
    printf '%s\n' "$written"
    return 0
  fi
  if [ "$status" != 0 ]; then
    escalate spec-writing ready-for-spec "the spec could not be written into the ticket: $written" "$tried" "$decision"
    return 0
  fi

  # The critiques in the ticket before the agents ran, and after.
  local before after
  before=$(comments_of "$work/ticket.md" | grep -c '^### spec-critic, ')
  after=$(comments_of "$work/agent.md" | grep -c '^### spec-critic, ')
  if [ "$after" -le "$before" ]; then
    escalate spec-writing ready-for-spec "spec-critic did not critique this draft." "$tried" "$decision"
    return 0
  fi
  comments_of "$work/agent.md" | awk -v want="$after" '
    /^### spec-critic, / { n++; if (n == want) { inside = 1; next } }
    inside && /^### / { inside = 0 }
    inside' | sed -e '/./,$!d' | sed -e ':a' -e '/^\n*$/{$d;N;ba' -e '}' |
    bash "$tracker" comment "$issue" spec-critic

  local graduation status
  graduation=$(bash "$spec_checks/graduate.sh" "$issue" 2>&1)
  status=$?
  printf '%s\n' "$graduation"
  case "$status" in
    0) ;;
    1)
      escalate spec-writing ready-for-spec \
        "the spec did not graduate, so a person approves it. $(printf '%s\n' "$graduation" | sed -n 's/^- //p' | paste -s -d ';' - | sed 's/;/; /g')." \
        "$tried" "$decision"
      ;;
    *) echo "run-activity: graduation changed nothing" >&2; return 1 ;;
  esac
  return 0
}

# Build: the agent's own escalation record wins. Without one the handoff command
# decides, and a refusal escalates with the runner's record.
decide_build() {
  local record="$runs/$issue-implementation-escalation.md" problems=""
  if [ -f "$record" ]; then
    if bash "$root/workshop/build/implementation/checks/escalate.sh" "$issue" "$record" 2> "$work/escalate.err"; then
      return 0
    fi
    problems=" It wrote an escalation record without the three parts: $(sed -n 's/^- //p' "$work/escalate.err" | paste -s -d ';' - | sed 's/;/; /g')."
  else
    local handoff
    if handoff=$(bash "$root/workshop/build/implementation/checks/handoff.sh" "$issue" 2>&1); then
      printf '%s\n' "$handoff"
      echo handed-over > "$work/decision"
      return 0
    fi
    problems=" The handoff command refused: $(printf '%s\n' "$handoff" | sed 's/^ticket [0-9]*: //' | paste -s -d ' ' -)"
  fi
  {
    echo "What happened: the implementation agent ended without a candidate that the handoff command accepts.$problems"
    echo "What was tried: the workflow ran the implementation agent once with headless Copilot CLI (exit code $(cat "$work/agent-status" 2> /dev/null || echo unknown)), then the handoff command. Nothing was pushed."
    echo "Decision needed: read the workflow run's log, then implement the ticket by hand on candidate/$issue, or replace \`escalate to human\` with \`ready-for-build\` to run the agent again."
  } > "$work/record.md"
  bash "$root/workshop/build/implementation/checks/escalate.sh" "$issue" "$work/record.md" || return 1
  return 0
}

# Review: the findings check, the risk assessment and the merge check with the
# demonstration's policy. A merge the merge check decides is made on GitHub.
decide_review() {
  local status
  bash "$review_checks/record-findings.sh" "$issue" "$runs/$issue-review.json"
  status=$?
  [ "$status" = 1 ] && return 0
  [ "$status" = 0 ] || { echo "run-activity: the findings check changed nothing" >&2; return 1; }
  bash "$root/workshop/review/review/samples/assess-risk.sh" "$issue" || return 1
  bash "$review_checks/merge-gate.sh" "$issue" --policy "$merge_policy"
  status=$?
  case "$status" in
    0)
      local revision
      revision=$(tr -d '\r' < "$(ticket_path)" | awk '/^```provenance$/ { inside = 1; next } inside && /^```$/ { inside = 0 } inside && /^revision: / { last = substr($0, 11) } END { print last }')
      gh pr merge "$number" --merge --match-head-commit "$revision" ||
        { echo "run-activity: GitHub did not merge pull request $number; no label moved" >&2; return 1; }
      printf 'Accepted revision `%s` of `candidate/%s`: pull request #%s merged into `main`.\n' "$revision" "$issue" "$number" |
        bash "$tracker" comment "$issue" demo-runner
      ;;
    1 | 3) ;;
    *) echo "run-activity: the merge check changed nothing" >&2; return 1 ;;
  esac
  return 0
}

# Deploy: the accepted revision is the one in the merge check's last provenance block
# with decision: ready-for-deploy. It is built and deployed as a new revision of the
# Catalog API with no traffic, and the rollout command takes it through the steps in
# the deploy policy, under the grants there. A revision that exists is not deployed
# again: the rollout goes on from its exposure, as the rollout command does after a hold.
decide_deploy() {
  local decision="check the accepted revision and the environment, then replace \`escalate to human\` with \`ready-for-deploy\` to run the rollout again, or roll out by hand with the Deploy lab's commands."
  local accepted
  accepted=$(comments_of "$(ticket_path)" | awk '
    /^```provenance$/ { inside = 1; revision = ""; decision = ""; next }
    inside && /^```$/ { inside = 0; if (decision == "ready-for-deploy") last = revision; next }
    inside && /^revision: / { revision = substr($0, 11) }
    inside && /^decision: / { decision = substr($0, 11) }
    END { print last }')
  if ! printf '%s\n' "$accepted" | grep -q -x -E '[0-9a-f]{40}'; then
    escalate deployment ready-for-deploy "the issue names no accepted revision: no comment holds a provenance block with \`decision: ready-for-deploy\` and a full commit id." \
      "the workflow read the issue's comments and deployed nothing." "$decision"
    return 0
  fi
  if ! git -C "$repo" merge-base --is-ancestor "$accepted" main 2> /dev/null; then
    escalate deployment ready-for-deploy "the accepted revision \`$accepted\` is not on \`main\`." \
      "the workflow looked for it in the history of \`main\` and deployed nothing." "$decision"
    return 0
  fi

  local grants steps settle
  grants=$(tr -d '\r' < "$deploy_policy" | sed -n -E 's/^grants:[[:space:]]*([^#]*).*/\1/p' | tr -d ' ' | head -1)
  steps=$(tr -d '\r' < "$deploy_policy" | sed -n -E 's/^steps:[[:space:]]*([^#]*).*/\1/p' | tr -d ' ' | head -1)
  settle=${DEMO_ROLLOUT_SETTLE:-120}
  local scope=(--resource-group "${AZURE_RESOURCE_GROUP:-rg-software-factory-workshop}")
  [ -z "${AZURE_SUBSCRIPTION_ID:-}" ] || scope+=(--subscription "$AZURE_SUBSCRIPTION_ID")

  local suffix="t$issue-${accepted:0:7}"
  local name="$DEPLOY_APP--$suffix" active
  if active=$(az containerapp revision show --name "$DEPLOY_APP" --revision "$name" "${scope[@]}" \
    --query properties.active --output tsv 2> /dev/null | tr -d '\r') && [ -n "$active" ]; then
    case "$active" in
      true | True) echo "issue $issue: $name exists; the rollout goes on from its exposure" ;;
      *)
        echo "issue $issue: $name was rolled back by an earlier run and is not deployed again. The change needs a new accepted revision."
        return 0
        ;;
    esac
  else
    local retries tries=0 output
    retries=$(bash "$root/workshop/escalation/limit.sh" deploy 2> /dev/null) || retries=0
    while :; do
      tries=$((tries + 1))
      output=$(DEPLOY_REPOSITORY="$repo" bash "$root/workshop/deploy/deployment/samples/deploy-revision.sh" deploy \
        --suffix "$suffix" --source "$accepted" --project "$deploy_project" "${scope[@]}" 2>&1) && break
      if [ "$tries" -gt "$retries" ]; then
        printf '%s\n' "$output"
        escalate deployment ready-for-deploy "the deployment of \`$accepted\` as $name failed: $(printf '%s\n' "$output" | tail -n 1)" \
          "\`deploy-revision.sh deploy --suffix $suffix --source $accepted\`, $tries times, as Deploy's limit in \`workshop/escalation/limits.yml\` allows. No traffic moved." "$decision"
        return 0
      fi
    done
    printf '%s\n' "$output"
    {
      printf 'Deployed the accepted revision `%s` as `%s`, with no traffic.\n\n' "$accepted" "$name"
      echo '```'
      printf '%s\n' "$output" | tail -n 1
      echo '```'
    } | bash "$tracker" comment "$issue" deployment
  fi
  printf 'Rollout of `%s` in steps of %s%%, under the standing grants `%s` in `workshop/demo/policy/deploy-policy.yml`. No person approves a traffic change. Missing or inconclusive evidence holds.\n' \
    "$name" "$(printf '%s' "$steps" | sed 's/,/, /g')" "$grants" | bash "$tracker" comment "$issue" deployment

  bash "$root/workshop/deploy/release-control/samples/rollout.sh" --ticket "$issue" --revision "$name" \
    --steps "$steps" --auto "$grants" --evidence-dir "$runs" --settle "$settle" "${scope[@]}" < /dev/null
  case $? in
    0 | 1 | 2 | 3) return 0 ;;
    *) echo "run-activity: the rollout command did not run" >&2; return 1 ;;
  esac
}

# Sets a commit status on the pull request's head for each check the runner ran.
post_statuses() {
  local block revision name result state
  block=$(comments_of "$(ticket_path)" | awk '/^```checks$/ { inside = 1; block = ""; next } inside && /^```$/ { inside = 0; last = block; next } inside { block = block $0 "\n" } END { printf "%s", last }')
  revision=$(printf '%s' "$block" | sed -n 's/^revision: //p')
  [ -n "$revision" ] || return 0
  while IFS= read -r line; do
    name=$(printf '%s\n' "$line" | sed -n 's/^check \([^:]*\): .*/\1/p')
    result=${line##*: }
    [ -n "$name" ] || continue
    state=failure
    [ "$result" = passed ] && state=success
    gh api --method POST "repos/{owner}/{repo}/statuses/$revision" \
      -f "state=$state" -f "context=factory/$name" -f "description=The $name check $result on ${revision:0:7}" > /dev/null ||
      echo "run-activity: could not set the status of $name" >&2
  done <<< "$block"
}

apply() {
  if ! eligible; then
    echo "issue $issue: not eligible for $activity; nothing to apply"
    return 0
  fi
  # Whatever the agents did to the mirrored ticket is undone. Only the lab's commands change it.
  restore
  local path
  path=$(ticket_path)

  local status=0 gate_output
  case "$activity" in
    triage | classification)
      gate_output=$(bash "$gate" "$issue" "$runs/$issue-$activity.json" --agent "$activity" 2>&1)
      status=$?
      printf '%s\n' "$gate_output"
      if [ "$status" = 2 ]; then
        echo "run-activity: the schema check changed nothing" >&2
        return 1
      fi
      ;;
    spec-writing) decide_spec || return 1 ;;
    implementation) decide_build || return 1 ;;
    deployment) decide_deploy || return 1 ;;
    review)
      # The statuses go first: a ruleset that requires them would refuse the merge otherwise.
      post_statuses
      decide_review || return 1
      ;;
  esac

  # The spec goes into the issue body: the ticket's body without its comments.
  if [ "$activity" = spec-writing ] && tr -d '\r' < "$path" | grep -q -x '## Spec'; then
    tr -d '\r' < "$path" | awk '
      NR == 1 && $0 == "---" { front = 1; next }
      front { if ($0 == "---") { front = 0; body = 1 } next }
      $0 == "## Comments" { exit }
      body { print }' | sed -e '/./,$!d' | sed -e ':a' -e '/^\n*$/{$d;N;ba' -e '}' > "$work/body.md"
    gh issue edit "$issue" --body-file "$work/body.md" > /dev/null ||
      { echo "run-activity: could not write the spec into issue $issue; no label moved" >&2; return 1; }
  fi

  # The comments the commands added, without the heading the tracker puts above the first one.
  local skip
  skip=$(comments_of "$work/mirrored.md" | wc -l)
  comments_of "$path" | tail -n +"$((skip + 1))" | sed -e '/./,$!d' > "$work/comment.md"
  if [ -s "$work/comment.md" ]; then
    gh issue comment "$issue" --body-file "$work/comment.md" > /dev/null ||
      { echo "run-activity: could not comment on issue $issue; no label moved" >&2; return 1; }
    if [ "$activity" = review ]; then
      gh pr comment "$number" --body-file "$work/comment.md" > /dev/null ||
        echo "run-activity: could not comment on pull request $number" >&2
    fi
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

  # Build hands over a pull request. Its event starts Review, so it comes after the labels.
  if [ "$activity" = implementation ] && [ "$(cat "$work/decision" 2> /dev/null)" = handed-over ]; then
    remote_git push -q origin "+refs/heads/candidate/$issue:refs/heads/candidate/$issue" ||
      { echo "run-activity: could not push candidate/$issue" >&2; return 1; }
    local open title
    open=$(gh pr list --head "candidate/$issue" --base main --state open --json number | jq -r '.[0].number // empty' 2> /dev/null)
    if [ -z "$open" ]; then
      title=$(jq -r '.title' "$work/issue.json" | tr -d '\r\n')
      printf 'Implements #%s. The implementation agent made this change, and the handoff command handed it to Review.\n' "$issue" > "$work/pr-body.md"
      gh pr create --base main --head "candidate/$issue" --title "Ticket $issue: $title" --body-file "$work/pr-body.md" ||
        { echo "run-activity: could not open the pull request of candidate/$issue" >&2; return 1; }
    else
      echo "issue $issue: pull request #$open has the new commits"
    fi
  fi

  # A verified rollout closed the ticket: the issue closes last, with the evidence on it.
  if [ "$activity" = deployment ] && [ "$(bash "$tracker" state "$issue")" = closed ]; then
    gh issue close "$issue" --reason completed > /dev/null ||
      { echo "run-activity: could not close issue $issue" >&2; return 1; }
  fi

  if [ "$(bash "$tracker" labels "$issue" | grep -c -x -F 'escalate to human')" != 0 ] &&
    ! printf '%s\n' "${before[@]}" | grep -q -x -F 'escalate to human'; then
    echo "::warning::issue $issue was escalated to a human by $activity"
  fi
  return 0
}

"$step"
