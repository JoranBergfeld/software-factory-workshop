#!/usr/bin/env bash
# The invocation of the starter implementation agent: one headless Copilot CLI run of
# the agent `implementation` on one ticket. See workshop/build/implementation/README.md.
#
#   bash workshop/build/implementation/samples/implement.sh <ticket number>
#
# It runs only on a ticket that is eligible for implementation: one that carries
# ready-for-build and not escalate to human (see workshop/escalation/eligible.sh).
# Exit 2 when the ticket is not eligible, without running Copilot. Exit 127 when the
# copilot command is not installed. Otherwise the exit code is Copilot's.
#
# The allow and deny lists below are the limits on what the agent may invoke. A deny
# beats an allow. Change them here and in implement.ps1; the agent cannot change its own flags.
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
command -v "${copilot[0]}" > /dev/null || {
  echo "implement: ${copilot[0]} is not installed or not on the PATH. Install the Copilot CLI: see workshop/build/implementation/README.md." >&2
  exit 127
}

allow=(
  read
  write
  "shell(git:*)"
  "shell(npm test:*)"
  "shell(npm run test:e2e:*)"
  "shell(node --test:*)"
  "shell(bash:*)"
  "shell(pwsh:*)"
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
