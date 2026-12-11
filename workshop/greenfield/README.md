# Greenfield introduction

You ask Copilot to add a small new service to eShop, the Reviews API, and watch it start under the AppHost next to the other services. It takes about fifteen minutes. Everyone starts the workshop with the same ticket, and nothing later depends on finishing it: the labs after this one start from the checkpoint, with the greenfield work set aside.

This is the one ticket you work by hand, as a developer with an agent. From Intake on you build the machinery around the agent instead.

## What you build

The ticket is in [seed/reviews-api.md](seed/reviews-api.md). It asks for a minimal API in `src/Reviews.API` that stores product reviews in memory, registered in the AppHost as `reviews-api` and listening on `http://localhost:5250`. Its acceptance criteria are checked by starting eShop and calling the service.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [seed/reviews-api.md](seed/reviews-api.md) | The greenfield ticket, in the format of the [Markdown tracker](../tracker/README.md) |
| [checks/reviews-api-check.sh](checks/reviews-api-check.sh) | Calls the running Reviews API and prints one `PASS` or `FAIL` line per acceptance criterion it can check. It exits 0 when every line passes. |
| [checks/reviews-api-check.ps1](checks/reviews-api-check.ps1) | The PowerShell 7 version of the check, with the same lines and exit codes |
| [tests/greenfield-test.sh](tests/greenfield-test.sh) | Tests that the ticket loads into the tracker and that the check passes and fails when it should. It runs the check against a stand-in for `curl`. |

## Steps

Run every command from the repository root in the dev container. A step that runs a workshop script shows the Bash command first and the PowerShell command second: run the one for the shell you work in.

1. Start eShop as the checkpoint has it, and run the check before there is anything to check.

   ```bash
   aspire start
   bash workshop/greenfield/checks/reviews-api-check.sh
   ```

   ```powershell
   aspire start
   pwsh workshop/greenfield/checks/reviews-api-check.ps1
   ```

   You should see `aspire start` print the address of the Aspire dashboard. Open it: the resources list has `catalog-api`, `ordering-api`, `webapp` and the rest of eShop, and no `reviews-api`. The check prints one line that starts `FAIL GET http://localhost:5250/health answers 200` and exits 1.

2. Stop eShop, so that the build in a later step does not compete with the running AppHost.

   ```bash
   aspire stop
   ```

   You should see the resources disappear from the dashboard, or the dashboard stop answering.

3. Load the ticket into the tracker and read it.

   ```bash
   bash workshop/tracker/tracker.sh import workshop/greenfield/seed/reviews-api.md
   bash workshop/tracker/tracker.sh list
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 import workshop/greenfield/seed/reviews-api.md
   pwsh workshop/tracker/tracker.ps1 list
   ```

   You should see the ticket's number, `1` in an empty tracker, and a line with `needs-triage` and `Add a Reviews API to eShop`. The file is in `workshop/tracker/tickets/`. This ticket does not go through Intake, so its labels stay as they are.

4. Ask Copilot to do the ticket. Use agent mode in VS Code, or Copilot CLI (`copilot`), whichever you prefer. Give it the ticket file and nothing else:

   ```
   Implement the ticket in workshop/tracker/tickets/1-add-a-reviews-api-to-eshop.md. Do what it asks and nothing more.
   ```

   Use the number your import printed if it was not 1. You should see Copilot read the ticket and the AppHost, create files under `src/Reviews.API/`, and change `src/eShop.AppHost/AppHost.cs`. It may also add the project to `eShop.slnx`. Approve its edits and commands as it asks.

5. Look at what it changed.

   ```bash
   git status --short
   git diff src/eShop.AppHost/AppHost.cs
   ```

   You should see `src/Reviews.API/` as a new folder and a new `AddDotnetProject("reviews-api", "../Reviews.API")` line in `AppHost.cs`, with `.WithHttpHealthCheck("/health")` after it. Open `src/Reviews.API/Properties/launchSettings.json` and look for `http://localhost:5250`, and open its `Program.cs` and look for `AddServiceDefaults()`, `MapDefaultEndpoints()` and the check that the rating is from 1 to 5. Anything the ticket did not ask for, such as a database or a change to the web app, is a reason to ask Copilot to take it out.

6. Build the AppHost.

   ```bash
   dotnet build src/eShop.AppHost
   ```

   You should see `Build succeeded` with 0 errors. When the build fails, paste the errors into Copilot and ask it to fix them, then build again.

7. Start eShop with the new service.

   ```bash
   aspire start
   ```

   You should see `reviews-api` in the dashboard's resources list, with the other resources. Its state reaches Running, and its health turns healthy once `/health` answers. That is the ticket's first acceptance criterion.

8. Run the check.

   ```bash
   bash workshop/greenfield/checks/reviews-api-check.sh
   ```

   ```powershell
   pwsh workshop/greenfield/checks/reviews-api-check.ps1
   ```

   You should see four lines that start with `PASS`, one per remaining acceptance criterion, and the command exits 0. A `FAIL` line names the call, the status code the service gave and the start of its answer. Give that line to Copilot, rebuild with `aspire resource reviews-api rebuild`, and run the check again.

9. Stop eShop.

   ```bash
   aspire stop
   ```

   You should see the dashboard stop answering. Then set the work aside as the next section says.

## Setting the work aside

The labs after this one start from the checkpoint, the repository as it was before step 4. Set the greenfield work aside when the time is up, whether it is finished or not. A Reviews API that does not compile stops the AppHost from starting, and every later lab needs the AppHost.

1. Stop eShop if it is running.

   ```bash
   aspire stop
   ```

   You should see the dashboard stop answering.

2. Stash every change outside `workshop/`, new files included. The tracker's tickets are under `workshop/`, so they stay.

   ```bash
   git stash push --include-untracked --message greenfield -- . ':(exclude)workshop'
   git status --short
   ```

   You should see `Saved working directory and index state On <branch>: greenfield`. `git status --short` lists nothing outside `workshop/`, and `src/Reviews.API/` is gone.

3. Start eShop to confirm you are back on the checkpoint.

   ```bash
   aspire start
   ```

   You should see the dashboard list eShop's resources without `reviews-api`. You can go on to Intake.

The stash keeps your work. `git stash list` shows it as `greenfield`, and `git stash pop` brings it back, for example to finish the ticket after the workshop. No lab reads it.

## Extra work

- Ask Copilot to add a test project for the Reviews API, `tests/Reviews.FunctionalTests`, that covers the 400 for an out-of-range rating. Run it with `dotnet test`.
- Ask Copilot to let the web app show a product's reviews on its product page. Compare how much more of eShop it has to read for that than for the new service.
- Run step 4 again with a prompt that says only `Add a reviews service to eShop.`, without the ticket. Compare what Copilot builds with what the ticket asked for.
