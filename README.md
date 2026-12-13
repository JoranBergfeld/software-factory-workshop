# Software factory workshop

What happens after an agent writes code? Follow one shopper's request through the software development life cycle (SDLC). Then break checkout and watch the failure become the next ticket.

```mermaid
flowchart LR
  I[Intake] -->|medium feature| S[Specification]
  S -->|testable criteria| B[Build]
  B -->|candidate| T[Test]
  T -->|evidence| R{Review}
  R -->|findings| B
  R -->|accepted commit| D[Deploy]
  D -->|verified shop| O[Operate]
  O -->|prevention ticket| I
```

[Start the local workshop](workshop/README.md) on macOS or Windows. No account or cloud deployment required.

To see the starting shop, open [app/index.html](app/index.html) from disk. Try `Alpine` and `alpine`. The search mismatch and ignored minimum price are exercises.

[Instructor runbook](workshop/demo/README.md) · [Glossary](GLOSSARY.md) · [Maintainer checks](workshop/MAINTAINERS.md)
