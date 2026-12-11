#!/usr/bin/env bash
# Tests the optional Foundry classifier: the sample tool that asks a Foundry decision
# model for a size and writes the classification output the schema check checks.
# Run from anywhere: bash workshop/intake/classification/tests/foundry-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# No test calls a model or Azure. The tool reads a recorded Foundry response with
# --recorded, and the test asserts that the same labels come out as on the agent path.

set -u
cd "$(dirname "$0")/../../../.." || exit 1
. workshop/test-helpers.sh

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
export TRACKER_NOW=2026-12-11T09:00:00Z
unset FOUNDRY_ENDPOINT FOUNDRY_API_KEY FOUNDRY_DEPLOYMENT
triage=workshop/intake/triage
classification=workshop/intake/classification
recorded=$classification/tests/recorded
tool=$classification/samples/foundry-classify.sh
definition=$classification/samples/foundry-classify.tool.json
gate=$classification/checks/classification-gate.sh
tracker() { ws_run workshop/tracker/tracker.sh "$@"; }
labels_of() { tracker labels 1 | paste -s -d '|' -; }

# A fresh tracker with one seed imported and triaged with the triage lab's recording.
triaged() {
  export TRACKER_DIR="$work/$1/tickets"
  export SIZE_LOG="$work/$1/predicted-vs-actual.tsv"
  mkdir -p "$work/$1"
  tracker import "$triage/seed/$2" > /dev/null
  ws_run "$triage/checks/triage-gate.sh" 1 "$triage/tests/recorded/$3" > /dev/null
}

# The tool definition parses, takes a ticket number, and its output schema is the
# decision the model returns: size, examples and rationale, and no route.
if jq -e . "$definition" > /dev/null 2>&1; then
  [ "$(jq -r .name "$definition")" = foundry_classify ] || fail "$definition is not named foundry_classify"
  jq -e '.inputSchema.required == ["ticket"]' "$definition" > /dev/null || fail "$definition does not take a ticket"
  jq -e '.outputSchema.required == ["size", "examples", "rationale"] and .outputSchema.additionalProperties == false
    and (.outputSchema.properties | has("route") | not)' "$definition" > /dev/null ||
    fail "$definition does not return size, examples and rationale"
else
  fail "missing or unparsable file: $definition"
fi

# The Foundry agent sample replaces the classification agent, calls the tool and
# has the execute tool to do it.
agent=$classification/samples/classification-foundry.agent.md
if [ -f "$agent" ]; then
  sed -n '2p' "$agent" | grep -q -x -F 'name: classification' || fail "$agent is not named classification"
  grep -q -F 'tools: ["read", "execute"]' "$agent" || fail "$agent does not have the read and execute tools"
  grep -q -F 'bash workshop/intake/classification/samples/foundry-classify.sh <number>' "$agent" || fail "$agent does not call the tool"
else
  fail "missing file: $agent"
fi

# The same labels come out: the agent path and the Foundry path end on the same labels.
for case_ in "1-clear-bug.md|clear-bug.json|clear-bug.json|foundry-response-clear-bug.json|ready-for-build|type:bug|size:small" \
  "3-cross-cutting-change.md|cross-cutting-change.json|cross-cutting-change.json|foundry-response-cross-cutting.json|ready-for-spec|type:chore|cross-cutting|size:large"; do
  IFS='|' read -r seed triage_recording agent_recording response expected <<< "$case_"
  triaged "agent-$seed" "$seed" "$triage_recording"
  ws_run "$gate" 1 "$recorded/$agent_recording" > /dev/null
  agent_labels=$(labels_of)
  triaged "foundry-$seed" "$seed" "$triage_recording"
  out="$work/foundry-$seed/output.json"
  output=$(ws_run "$tool" 1 --recorded "$recorded/$response" --out "$out" 2>&1)
  code=$?
  [ "$code" = 0 ] || fail "$seed: the tool exited $code: $output"
  ws_run "$gate" 1 "$out" --agent classification-foundry > /dev/null 2>&1 || fail "$seed: the schema check refused the tool's output"
  [ "$(labels_of)" = "$expected" ] || fail "$seed: the Foundry path ends on '$(labels_of)', expected '$expected'"
  [ "$(labels_of)" = "$agent_labels" ] || fail "$seed: the Foundry path ends on '$(labels_of)', the agent path on '$agent_labels'"
  tracker show 1 | grep -q -x -F 'agent: classification-foundry' || fail "$seed: the provenance does not name classification-foundry"
done

# The route comes from the routing rule, not from the model: a cross-cutting ticket
# goes to spec even when the model predicts small.
triaged small-cross 3-cross-cutting-change.md cross-cutting-change.json
ws_run "$tool" 1 --recorded "$recorded/foundry-response-clear-bug.json" --out "$work/small-cross.json" > /dev/null 2>&1
[ "$(jq -r .route "$work/small-cross.json" 2> /dev/null)" = spec ] || fail "small cross-cutting: the route is not spec"
ws_run "$gate" 1 "$work/small-cross.json" > /dev/null 2>&1
[ "$(labels_of)" = "ready-for-spec|type:chore|cross-cutting|size:small" ] || fail "small cross-cutting: labels are '$(labels_of)'"

# A response whose content is not the decision is written as it is, and the schema
# gate escalates it like any malformed output.
triaged prose 1-clear-bug.md clear-bug.json
ws_run "$tool" 1 --recorded "$recorded/foundry-response-prose.json" --out "$work/prose.json" > /dev/null 2>&1
[ "$?" = 1 ] || fail "prose: the tool did not exit 1"
ws_run "$gate" 1 "$work/prose.json" > /dev/null 2>&1
[ "$(labels_of)" = "escalate to human|type:bug" ] || fail "prose: labels are '$(labels_of)'"

# --request prints the request it would send: the deployment as the model, the
# ticket and the planning-poker examples in the messages, and the tool's output
# schema as the response format. The key is not in it.
triaged request 1-clear-bug.md clear-bug.json
body=$(FOUNDRY_DEPLOYMENT=my-deployment FOUNDRY_API_KEY=secret-key ws_run "$tool" 1 --request 2>&1)
printf '%s' "$body" | jq -e '.model == "my-deployment"' > /dev/null 2>&1 || fail "request: the model is not the deployment"
printf '%s' "$body" | jq -e '[.messages[].content] | join(" ") | contains("Catalog API returns 500 for a negative page index") and contains("PP-03")' > /dev/null 2>&1 ||
  fail "request: the messages do not hold the ticket and the planning-poker examples"
[ "$(printf '%s' "$body" | jq -c .response_format.json_schema.schema 2> /dev/null)" = "$(jq -c .outputSchema "$definition")" ] ||
  fail "request: the response format is not the tool's output schema"
case "$body" in *secret-key*) fail "request: the key is in the request body" ;; esac

# Without the three variables and without --recorded, the tool names what is missing,
# writes nothing and exits 2.
output=$(ws_run "$tool" 1 --out "$work/none.json" 2>&1)
code=$?
[ "$code" = 2 ] || fail "no variables: the tool exited $code, expected 2"
case "$output" in *FOUNDRY_ENDPOINT*FOUNDRY_API_KEY*FOUNDRY_DEPLOYMENT*) ;; *) fail "no variables: the tool printed '$output'" ;; esac
[ -e "$work/none.json" ] && fail "no variables: the tool wrote an output"

# A ticket that is not ready for classification is refused before any call.
export TRACKER_DIR="$work/untriaged/tickets"
tracker import "$triage/seed/1-clear-bug.md" > /dev/null
ws_run "$tool" 1 --recorded "$recorded/foundry-response-clear-bug.json" --out "$work/untriaged.json" > /dev/null 2>&1
[ "$?" = 2 ] || fail "untriaged: the tool did not exit 2"
[ -e "$work/untriaged.json" ] && fail "untriaged: the tool wrote an output"

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "foundry classifier tests passed"
