---
name: implementation-config
description: Human-owned scope and checks for catalog work.
---

## Service context

Classic scripts share `globalThis.Shop`. Keep `app/index.html` usable from disk.
Catalog logic lives in `catalog.js`, rendering in `main.js`.

## Limits

Only edit `app/index.html`, `app/styles.css`, `app/js/{catalog,main}.js`, catalog unit tests and `e2e/*.spec.ts`.
No dependencies, network, secrets, policy edits, pushes, history rewrites or skipped hooks.

## Checks

Run `npm test` and `npm run test:e2e`. Cover changed logic and test file opening.
Keep unrelated filter behavior intact.

## Handoff

Commit code and tests on `candidate/<n>`. Start messages with `Ticket <n>:`.
