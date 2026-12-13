# Inspect the candidate

After the rehearsal, run this from the repository root in either terminal.

```bash
git -C .factory/repo diff --stat main^1 candidate/1
```

Look for markup, catalog logic, rendering, a unit test and a Playwright spec. Compare the [agent's scope](samples/implementation-config/SKILL.md) with the [handoff check](checks/validate.mjs).

Would editing the coverage threshold fix a failing candidate? The handoff refuses that change. Inspect a [retry escalation](tests/recorded/retries-used-up.md).
