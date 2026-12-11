# Instructor script: a resize to large hands off to a Wayfinder map

The instructor runs this demonstration in the Specification lane, after the to-spec lab. It takes about ten minutes. The room watches a medium ticket turn out to be large, sees approval refuse its short spec, and sees the work handed to a Wayfinder map: decision tickets that a person answers before anyone builds.

The demonstration uses the seeded ticket of the to-spec lab, [out-of-stock-item.md](spec-writing/seed/out-of-stock-item.md), and the two skills for large work in [spec-writing/samples/](spec-writing/samples/): `wayfinder` and `grilling`. The [lab guide](spec-writing/README.md#wayfinder-maps) describes the map and the command that writes it.

## Before the session

Open the repository in the dev container, with Copilot CLI or the Copilot chat in VS Code. Run the steps once beforehand: the agents' wording differs between runs, and the recorded map and resolution in [spec-writing/tests/recorded/](spec-writing/tests/recorded/) are the fallback for a step that runs long.

## Script

Run every command from the repository root. Each step shows the bash command first and then the PowerShell 7 command. Run the demonstration in one shell from start to end: both keep the ticket's number in `$r`.

1. Import the seeded ticket and give it the labels Classification would have left on it.

   ```bash
   r=$(bash workshop/tracker/tracker.sh import workshop/specification/spec-writing/seed/out-of-stock-item.md)
   bash workshop/tracker/tracker.sh set-labels "$r" ready-for-spec size:medium type:feature
   bash workshop/tracker/tracker.sh list
   ```

   ```powershell
   $r = pwsh workshop/tracker/tracker.ps1 import workshop/specification/spec-writing/seed/out-of-stock-item.md
   pwsh workshop/tracker/tracker.ps1 set-labels $r ready-for-spec size:medium type:feature
   pwsh workshop/tracker/tracker.ps1 list
   ```

   The room sees the ticket on `ready-for-spec, size:medium, type:feature`, titled `Show customers when an item is out of stock`. Say that medium work gets a short spec in the ticket.

2. Draft its short spec. If `to-spec` is active, ask Copilot: `Use the to-spec skill to draft the spec for ticket <number>.` Otherwise write the recorded draft, after you change its `#1` to the ticket's number:

   ```bash
   sed "s/^#1$/#$r/" workshop/specification/spec-writing/tests/recorded/out-of-stock-draft.md |
     bash workshop/specification/spec-writing/checks/write-spec.sh "$r"
   ```

   ```powershell
   (Get-Content -Raw workshop/specification/spec-writing/tests/recorded/out-of-stock-draft.md) -replace '(?m)^#1(?=\r?$)', "#$r" |
     pwsh workshop/specification/spec-writing/checks/write-spec.ps1 $r
   ```

   The room sees `ticket <number>: spec written` and a `## Spec` section in `bash workshop/tracker/tracker.sh show "$r"` (`pwsh workshop/tracker/tracker.ps1 show $r` in PowerShell). The draft changes the web app only.

3. Read the ticket's problem aloud: the order is rejected after the customer has paid. Point out that the draft does not fix that. A customer who already has the item in the shopping bag must be told at checkout, which changes the Basket API and Ordering as well as the web app. Resize the ticket.

   ```bash
   bash workshop/specification/spec-writing/checks/resize.sh "$r" large --by "$USER"
   tail -n 1 workshop/intake/classification/predicted-vs-actual.tsv
   ```

   ```powershell
   pwsh workshop/specification/spec-writing/checks/resize.ps1 $r large --by ([Environment]::UserName)
   Get-Content workshop/intake/classification/predicted-vs-actual.tsv -Tail 1
   ```

   The room sees `ticket <number>: size:medium -> size:large (spec resize, predicted medium)`, the line `It stays on ready-for-spec and gets a Wayfinder map in place of a short spec.`, and a new last line in the log with `medium`, `large` and `spec-resize`. The ticket did not go back to Intake, and Classification's calibration now counts the miss.

4. Try to approve the short spec, then try graduation.

   ```bash
   bash workshop/specification/spec-writing/checks/approve.sh "$r" --by "$USER"
   bash workshop/specification/spec-writing/checks/graduate.sh "$r"
   ```

   ```powershell
   pwsh workshop/specification/spec-writing/checks/approve.ps1 $r --by ([Environment]::UserName)
   pwsh workshop/specification/spec-writing/checks/graduate.ps1 $r
   ```

   The room sees both refuse: `- the ticket is size:large: it gets a Wayfinder map, not a short spec` from approval, and `- the ticket is size:large: it gets a Wayfinder map, and Wayfinder maps never graduate` from graduation. No policy can grant large work.

5. Activate the two skills for large work.

   ```bash
   mkdir -p .github/skills
   cp -r workshop/specification/spec-writing/samples/wayfinder .github/skills/wayfinder
   cp -r workshop/specification/spec-writing/samples/grilling .github/skills/grilling
   ```

   ```powershell
   New-Item -ItemType Directory -Force .github/skills
   Copy-Item -Recurse workshop/specification/spec-writing/samples/wayfinder .github/skills/wayfinder
   Copy-Item -Recurse workshop/specification/spec-writing/samples/grilling .github/skills/grilling
   ```

   The room sees `.github/skills/wayfinder/` and `.github/skills/grilling/` next to `workshop-setup`. Restart Copilot CLI if it was running.

6. Map the ticket. Ask Copilot: `Use the wayfinder skill to map ticket <number>.` Copilot asks before it runs `write-map.sh`. Allow it. As the fallback, write the recorded map:

   ```bash
   bash workshop/specification/spec-writing/checks/write-map.sh "$r" < workshop/specification/spec-writing/tests/recorded/out-of-stock-map.md
   ```

   ```powershell
   Get-Content -Raw workshop/specification/spec-writing/tests/recorded/out-of-stock-map.md | pwsh workshop/specification/spec-writing/checks/write-map.ps1 $r
   ```

   The room sees `ticket <number>: Wayfinder map written, decisions #<a>, #<b>, #<c>`. The recorded map has three decisions: where checkout learns the stock, what happens to an item in the shopping bag that runs out, and whether the Catalog API's contract changes.

7. Show what the map did.

   ```bash
   bash workshop/tracker/tracker.sh show "$r"
   bash workshop/tracker/tracker.sh list
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 show $r
   pwsh workshop/tracker/tracker.ps1 list
   ```

   The room sees a `## Wayfinder map` section where the short spec was, with a destination, one `- [ ] #<number>` line per decision and an out-of-scope list. The ticket is still on `ready-for-spec, size:large, type:feature`. Each decision ticket is on `wayfinder:decision` and no state label, so no activity starts on it.

8. Answer the first decision with the room. Ask Copilot: `Use the grilling skill on ticket <number of the first decision>.` Take the room's answers. As the fallback, post the recorded resolution:

   ```bash
   bash workshop/tracker/tracker.sh comment <number of the first decision> grilling < workshop/specification/spec-writing/tests/recorded/out-of-stock-resolution.md
   ```

   ```powershell
   Get-Content -Raw workshop/specification/spec-writing/tests/recorded/out-of-stock-resolution.md | pwsh workshop/tracker/tracker.ps1 comment <number of the first decision> grilling
   ```

   The room sees one question at a time, each with a recommended answer, and then a comment that starts `Resolution of #<number>` and names who decided. The resolution says the stock check that checkout calls needs an ADR. The decision ticket is still open and on `wayfinder:decision`.

9. Close the decision as the person who made it.

   ```bash
   bash workshop/tracker/tracker.sh close <number of the first decision>
   bash workshop/tracker/tracker.sh state <number of the first decision>
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 close <number of the first decision>
   pwsh workshop/tracker/tracker.ps1 state <number of the first decision>
   ```

   The room sees `closed`. Say what happens next without doing it: when every decision is closed, a person splits the work into tickets small enough for a short spec, and those go through the lane as the to-spec lab showed. A Wayfinder map never graduates. A person answers its decisions at every maturity step.

## Afterwards

Delete `.github/skills/wayfinder/` and `.github/skills/grilling/` if the participants should activate the skills themselves. The tickets stay in `workshop/tracker/tickets/` until you delete them.
