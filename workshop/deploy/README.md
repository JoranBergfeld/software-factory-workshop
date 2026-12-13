# Deploy

```mermaid
flowchart LR
  A[Accepted commit] --> B[Isolated preview]
  B --> C{Two products render checkout?}
  C -->|no| H[Hold]
  C -->|yes| D{Matches merged files and policy?}
  D -->|no| H
  D -->|yes| E[Publish preview]
  E --> F[Verify again and save snapshot]
```

After the [rehearsal](../MAINTAINERS.md#generate-the-exercise), compare `.factory/preview.json` with `.factory/verified.json`. The head identifies the accepted commit. The tree identifies the complete shop. A different merge commit can contain the same shop.

Inspect [release.mjs](release.mjs) and the [publication grant](../demo/policy/deploy-policy.yml). A failed production probe cannot create a verified snapshot.
