# When the ticket grows

Read the [stock request](spec-writing/seed/out-of-stock-item.md). A product can sell out after it enters the basket. Who should decide what happens at checkout?

```text
medium draft → resize to large → pause approval → map decisions → split work
```

Compare the [map](spec-writing/tests/recorded/out-of-stock-map.md) and [one person's resolution](spec-writing/tests/recorded/out-of-stock-resolution.md). The [Wayfinder test](spec-writing/tests/wayfinder-test.sh) runs the handoff and checks that approval stops.

1. Open the recorded stock draft.

   The room sees a catalog change.

2. Compare the basket and checkout requirements with the draft.

   The room sees why `resize.sh` changes the estimate to large.

3. Inspect the refusal from `approve.sh` in the test.

   The room sees that Build cannot start.

4. Compare `samples/wayfinder` output with the map passed to `write-map.sh`.

   The room sees three decision tickets.

5. Read the recorded answer from `samples/grilling`.

   The room sees which choice the person changed.
