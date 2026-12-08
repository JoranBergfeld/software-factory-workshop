# Step 2 — Augmentation

The agent acts, and a human gate still has to agree. The workflow applies the real `type:*` and `size:*` labels. You confirm them, or you change them first. Small items become `agent-ready` only after that confirmation. Large or cross-cutting items get a wayfinder: a decision-map issue and three child decision tickets.

Unexpected model output does not get a best guess. It gets `needs-human`.

## Goal

See the agent label an issue, force one allow-list failure if you can, confirm a small bug through to `agent-ready`, and follow a large or cross-cutting issue into a decision map that the model did not write.

## Concepts

- Applying a label is an action. `confirm` is the human gate that accepts the labels currently on the issue and releases the route.
- The route is recomputed at confirm time from `type:*`, `size:*`, and whether `cross-cutting` is still present. You do not edit the `wayfinder` label yourself.
- The decision map is a fixed template: scope, approach, and rollout. Each child ticket says `Requested-By` and names the agent, the model, the prompt version, and the run. A human writes the actual decision.
- The map opens when the classification is accepted, not when the model first guesses "large". A wrong size should not spawn tickets before someone looks.

## What the agent does / what the gate decides / what the human owns

| | |
|---|---|
| Agent | Chooses a type, a size, and a cross-cutting flag. The workflow applies those labels and posts the decision comment. |
| Gate | Allow-list. Keyword list in `intake.json` (substring match), which can force `cross-cutting`. Exactly one type and one size. On `confirm`: small and not cross-cutting becomes `agent-ready`; medium becomes `triaged`; large or `cross-cutting` opens the wayfinder and does not set `agent-ready`. Output outside the allow-list adds `needs-human` and copies no type or size from the model. |
| Human | Add `confirm` to accept, or change the labels and then confirm. Remove `cross-cutting` if the keyword or the model over-called it. Priority, and whether to do the work. Fill in the decision tickets. |

The agent cannot add `confirm` and have it count. Label events from `agent_logins` are ignored.

## Before you start

- You have step 1 outcomes in the ledger, or you accept that step 2 will start the log from here.
- `LLM_API_KEY` is set.
- Set `INTAKE_STEP` to `2`. The decoration workflow stops. This [augmentation workflow](../../../.github/workflows/intake-02-augmentation.yml) starts. The [human gate](../../../.github/workflows/intake-human-gate.yml) keeps recording outcomes.

## Steps

1. Open a small bug, for example: title "Save drops the draft title", body "Clicking save clears the title field. Expected: the title stays."
2. Read the decision comment. Gate should be `await-confirm`. The issue should have `type:*`, `size:*`, and `needs-triage`. It should not have `agent-ready`.
3. If the labels are right, add `confirm`. The human-gate workflow removes `needs-triage`, adds `triaged`, and for a small item adds `agent-ready`. The outcome comment records agreement.
4. Open an issue whose body says you need a `data migration` of the account table, or whose size you expect to be large. You should see `wayfinder` and, when the keyword matches, `cross-cutting`. The decision map does not exist yet.
5. Add `confirm` on that issue. A **Decision map** issue appears, plus three **Decision:** issues (scope, approach, rollout). The parent comment points at the map. Confirming again does not open a second map.
6. On a third issue, change the type or size to something else, then add `confirm`. The outcome shows the mismatch, and the route follows your labels. A small override becomes `agent-ready`. A large override opens a wayfinder. The issue gets `override` when type or size disagreed.

## Exercises

1. If your provider lets you point `LLM_MODEL` at something weak, try to provoke `needs-human` (a type outside bug, feature, and chore). You can also paste a bad reply through the local parser, which is the same function the workflow uses:

   ```bash
   python3 modules/01-intake/scripts/intake.py parse --text '{"type":"epic","size":"huge","cross_cutting":false,"rationale":"nope"}'
   ```

   On a real rejection the job stays green: the gate handled it. A missing `LLM_API_KEY` or an HTTP error fails the job, because that is a broken setup rather than a rejected reply.

2. Remove `cross-cutting`, set `size:small`, then add `confirm` on an issue the keyword list had caught. The route should become `agent-ready`, because confirm trusts the labels you left.
3. Ask a second person to be the one who adds `confirm`. Talk about what goes wrong if the issue author confirms their own request without anyone else looking.

## What you should see

- Real type and size labels from the workflow, plus a comment that tells you to add `confirm`.
- `agent-ready` only after `confirm`, and only for small items that are not cross-cutting.
- Decision tickets whose body says a human owns the decision. The model name is attribution, not authorship of the question.
- An outcome in the ledger. Run the calibration report and compare the rates with step 1.

## Discussion

- Should a medium feature ever be `agent-ready`, or is "wait for a spec" the right default?
- Who is allowed to add `confirm`? The workflow allows any human who is not in `agent_logins`. Your team may want a tighter rule. CODEOWNERS does not apply to labels.
- The keyword list is blunt (substring match on words like `migration`). Which false positives did you hit, and do you edit the list or live with them?
