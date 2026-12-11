# Greenfield introduction

You ask Copilot to add product reviews to the shop, and you watch the check go from failing to passing. It takes about fifteen minutes. Everyone starts the workshop with the same ticket, and nothing later depends on finishing it: the labs after this one start from the checkpoint, with the greenfield work set aside.

## What you build

The ticket is in [seed/reviews-api.md](seed/reviews-api.md). It asks for `app/js/reviews.js`, a module that stores product reviews in memory. Its acceptance criteria are checked by [checks/reviews-api-check.sh](checks/reviews-api-check.sh), or [checks/reviews-api-check.ps1](checks/reviews-api-check.ps1), which imports the module. There is no build.

## What the checkpoint provides

| Path | What it is |
| --- | --- |
| [seed/reviews-api.md](seed/reviews-api.md) | The ticket. |
| [checks/reviews-api-check.sh](checks/reviews-api-check.sh), [checks/reviews-api-check.ps1](checks/reviews-api-check.ps1) | The check. It imports `app/js/reviews.js`. |

The shop is the files in `app/`. Open `app/index.html` in a browser, or run `node app/serve.mjs` and open `http://localhost:5045/`.

## Steps

Run every command from the repository root. Each step says what you should see.

1. Run the check before the module exists.

   ```bash
   bash workshop/greenfield/checks/reviews-api-check.sh
   ```

   ```powershell
   pwsh workshop/greenfield/checks/reviews-api-check.ps1
   ```

   You should see one line that starts `FAIL the reviews module is present` and names `app/js/reviews.js`, and the command exits 1.

2. Import the ticket.

   ```bash
   bash workshop/tracker/tracker.sh import workshop/greenfield/seed/reviews-api.md
   bash workshop/tracker/tracker.sh list
   ```

   ```powershell
   pwsh workshop/tracker/tracker.ps1 import workshop/greenfield/seed/reviews-api.md
   pwsh workshop/tracker/tracker.ps1 list
   ```

   You should see the ticket's number and a line with `needs-triage` and `Add product reviews to the shop`.

3. Ask Copilot to do the ticket. Paste the ticket, or point Copilot at `workshop/greenfield/seed/reviews-api.md` and at `app/js/catalog.js` so it can see how the shop's modules are written.

   You should see Copilot add `app/js/reviews.js` and nothing under a server project. Approve its edits as it asks.

4. Read the diff.

   ```bash
   git diff -- app/js/reviews.js
   ```

   You should see `addReview` and `listReviews`, and a rating check that rejects a number outside 1 to 5.

5. Run the check again.

   ```bash
   bash workshop/greenfield/checks/reviews-api-check.sh
   ```

   ```powershell
   pwsh workshop/greenfield/checks/reviews-api-check.ps1
   ```

   You should see four lines that start with `PASS`, and the command exits 0. A `FAIL` line names the criterion. Give that line to Copilot and run the check again.

6. Open the shop and confirm the catalog is still there. The reviews module is not on the page yet. That is outside the ticket.

   ```bash
   node app/serve.mjs
   ```

   You should see `shop http://127.0.0.1:5045/`. The catalog lists Alpine Fusion Goggles. Stop the server with Ctrl-C when you have looked.

## Setting the work aside

The later labs start from the checkpoint, the repository as it was before this ticket. An unfinished reviews module must not stay in the working tree.

1. Stop the server if you started one, with Ctrl-C.
2. Put the new files aside and return to the checkpoint.

   ```bash
   git stash push --include-untracked -m "greenfield reviews"
   git status
   ```

   You should see a clean working tree. `app/js/reviews.js` is in the stash, not in the tree. The checkpoint is what the later labs run against.

## Extra work

- Ask Copilot to show a product's reviews on the page, reading them from `app/js/reviews.js`.
- Ask Copilot to keep reviews in `localStorage` so they survive a reload.
- Run step 3 again with a prompt that says only `Add product reviews.`, without the ticket. Compare what Copilot builds with what the ticket asked for.
