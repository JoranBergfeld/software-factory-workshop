#!/usr/bin/env bash
# The invocation of the starter implementation agent: one headless Copilot CLI run of
# the agent `implementation` on one ticket. See workshop/build/implementation/README.md.
#
#   bash workshop/build/implementation/samples/implement.sh <ticket number>
#
# It runs only on a ticket that is eligible for implementation: one that carries
# ready-for-build and not escalate to human (see workshop/escalation/eligible.sh).
# Exit 2 when the ticket is not eligible, without running Copilot. Otherwise the exit
# code is Copilot's.
#
# The allow and deny lists below are the limits on what the agent may invoke. A deny
# beats an allow. Change them here; the agent cannot change its own flags.
#
# IMPLEMENT_COPILOT replaces the copilot command (the tests use a stand-in).
# TRACKER_DIR passes through to the tracker.

set -u
here=$(cd "$(dirname "$0")" && pwd)

[ $# -eq 1 ] || { echo "usage: implement.sh <ticket number>" >&2; exit 2; }
ticket=$1
reason=$(bash "$here/../../../escalation/eligible.sh" "$ticket" implementation) ||
  { echo "implement: $reason" >&2; exit 2; }

read -r -a copilot <<< "${IMPLEMENT_COPILOT:-copilot}"

allow=(
  read
  write
  "shell(git:*)"
  "shell(dotnet:*)"
  "shell(bash:*)"
)
deny=(
  "shell(git push:*)"
  "shell(git commit --amend:*)"
  "shell(git commit --no-verify:*)"
  "shell(git rebase:*)"
  "shell(git reset --hard:*)"
  "shell(curl:*)"
  "shell(wget:*)"
)

flags=(--agent=implementation --no-ask-user)
for tool in "${allow[@]}"; do flags+=("--allow-tool=$tool"); done
for tool in "${deny[@]}"; do flags+=("--deny-tool=$tool"); done

"${copilot[@]}" -p "Implement ticket $ticket from the Markdown tracker. Follow your configuration, then hand over or escalate." "${flags[@]}"
