# Issue tracker: GitHub

Issues and specs live in GitHub Issues for `JoranBergfeld/software-factory-workshop`. Use the `gh` CLI from this repository.

## Conventions

- Before the first issue creation in a session, verify the target with `gh repo view --json nameWithOwner`. File workshop issues in this repository; confirm any different target with the user.
- Create: `gh issue create --title "..." --body "..."`. For multiline bodies, use a body file or shell-appropriate multiline string.
- Read: `gh issue view <number> --json number,title,body,labels,comments`.
- List: `gh issue list --state open --json number,title,body,labels,assignees`, adding label and state filters as needed.
- Comment: `gh issue comment <number> --body "..."`.
- Labels: `gh issue edit <number> --add-label "..."` or `--remove-label "..."`.
- Close: post the explanation with `gh issue comment`, then `gh issue close <number>`. Comment separately even if the issue is already closed.
- Parent/child work: use native GitHub sub-issues. With a supporting CLI, use `gh issue create --parent <parent> ...` or `gh issue edit <parent> --add-sub-issue <child>`. Otherwise use the REST sub-issues endpoint with the child's database ID. If unavailable, put `Part of #<parent>` at the top of the child and add it to the parent's task list.
- Blocking: use native issue dependencies. With a supporting CLI, use `gh issue edit <child> --add-blocked-by <blocker>`. Otherwise use `gh api --method POST repos/JoranBergfeld/software-factory-workshop/issues/<child>/dependencies/blocked_by -F issue_id=<blocker-db-id>`. Obtain database IDs with `gh api repos/JoranBergfeld/software-factory-workshop/issues/<number> --jq .id`. If dependencies are unavailable, put `Blocked by: #<number>` at the top of the child body. Work is startable when every blocker is closed.
- Count open blockers: `gh api repos/JoranBergfeld/software-factory-workshop/issues/<number> --jq .issue_dependencies_summary.blocked_by`. If unavailable, inspect the fallback blocker references.

## Pull requests as a triage surface

**PRs as a request surface: no.**

## Skill operations

- Publish to the issue tracker: create a GitHub issue.
- Fetch the relevant ticket: read the GitHub issue and its comments.

## Wayfinding operations

- Map: one issue labeled `wayfinder:map`, containing Notes, Decisions-so-far, and Fog.
- Child tickets: native sub-issues of the map, or the parent/task-list fallback above. Use `wayfinder:<type>` labels (`research`, `prototype`, `grilling`, `task`).
- Frontier: consider open children in map order, excluding assigned tickets and those with open blockers.
- Claim: `gh issue edit <number> --add-assignee @me` before writing to the ticket.
- Resolve: comment with the outcome, close the ticket, and append an outcome summary and link to the map's Decisions-so-far.
