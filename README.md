# Software factory workshop

In this hands-on workshop you use GitHub Copilot to build a software factory: the agent-assisted path a team runs from intake of work to operating it in production. You build it one lane at a time: the agents, skills, checks and policies that carry work through each lane. Then you play the trigger on seeded work and see what your machinery does. It works with any tracker and any git host, and the core needs only a local checkout.

## Where to start

1. Read [workshop/README.md](workshop/README.md). It says what the workshop is for, how to work through it, what to do before the first lab, and where each lab is.
2. Open this repository in the dev container, or in Codespaces.
3. Check that the container is ready for the labs with preflight. Every workshop script has a Bash and a PowerShell 7 version: run the one for your shell.

   ```bash
   bash workshop/preflight/preflight.sh
   ```

   ```powershell
   pwsh workshop/preflight/preflight.ps1
   ```

## What is in this repository

The sample application is [eShop](https://github.com/dotnet/eShop), the .NET reference application. A copy of it at one pinned commit sits at the root of this repository, next to the workshop's own files. Its own README is [README.eshop.md](README.eshop.md), and its licence is [LICENSE](LICENSE).

The workshop's materials are in [workshop/](workshop/README.md). The words they use are defined in [GLOSSARY.md](GLOSSARY.md). If you change the materials, the repository layout, the eShop snapshot and the tests are described in [workshop/MAINTAINERS.md](workshop/MAINTAINERS.md).
