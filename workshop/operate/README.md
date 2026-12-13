# Operate

In the [browser exercise](../README.md), compare faulty and recovered. The [automation](../MAINTAINERS.md#generate-the-exercise) injects [checkout-3](revisions/checkout-3.js) into a disposable copy.

| Activity | Evidence in `.factory/` | Decision |
| --- | --- | --- |
| Investigate | `fault.json` and `fault.png` | Blank panel and the known two-product error |
| Mitigate | [Rollback grant](../demo/policy/rollback-policy.yml) and verified snapshot | Restore every file, then repeat the same probe |
| Verify | `recovery.json` and `recovery.png` | A visible $130 total and no browser errors |
| Prevent | Linked tickets | One follow-up per release and fault |

An uncertain diagnosis, damaged snapshot or failed recovery needs a person. See [incident.mjs](incident.mjs).
