#Requires -Version 7
# The invocation of the starter implementation agent: one headless Copilot CLI run of
# the agent `implementation` on one ticket. See workshop/build/implementation/README.md.
# The PowerShell version of implement.sh.
#
#   pwsh workshop/build/implementation/samples/implement.ps1 <ticket number>
#
# It runs only on a ticket that is eligible for implementation: one that carries
# ready-for-build and not escalate to human (see workshop/escalation/eligible.sh).
# Exit 2 when the ticket is not eligible, without running Copilot. Exit 127 when the
# copilot command is not installed. Otherwise the exit code is Copilot's.
#
# The allow and deny lists below are the limits on what the agent may invoke. A deny
# beats an allow. Change them here and in implement.sh; the agent cannot change its own flags.
#
# IMPLEMENT_COPILOT replaces the copilot command (the tests use a stand-in). It is split
# into words at spaces, as implement.sh splits it.
# TRACKER_DIR passes through to the tracker.

. (Join-Path $PSScriptRoot ../../../review/common.ps1)

if ($args.Count -ne 1) { Write-ErrorLine 'usage: implement.sh <ticket number>'; exit 2 }
$ticket = [string]$args[0]
$eligible = Invoke-Workshop (Join-Path $PSScriptRoot ../../../escalation/eligible.ps1) @($ticket, 'implementation') -Capture
if ($eligible.Code -ne 0) { Write-ErrorLine "implement: $(Get-Trimmed $eligible.Output)"; exit 2 }

$copilot = @($(if ($env:IMPLEMENT_COPILOT) { $env:IMPLEMENT_COPILOT } else { 'copilot' }) -split '\s+' | Where-Object { $_ -ne '' })
if (-not (Get-Command -Name $copilot[0] -ErrorAction Ignore)) {
  Write-ErrorLine "implement: $($copilot[0]) is not installed or not on the PATH. Install the Copilot CLI: see workshop/build/implementation/README.md."
  exit 127
}

$allow = @(
  'read'
  'write'
  'shell(git:*)'
  'shell(npm test:*)'
  'shell(npm run test:e2e:*)'
  'shell(node --test:*)'
  'shell(bash:*)'
  'shell(pwsh:*)'
)
$deny = @(
  'shell(git push:*)'
  'shell(git commit --amend:*)'
  'shell(git commit --no-verify:*)'
  'shell(git rebase:*)'
  'shell(git reset --hard:*)'
  'shell(curl:*)'
  'shell(wget:*)'
)

$flags = @('--agent=implementation', '--no-ask-user')
foreach ($tool in $allow) { $flags += "--allow-tool=$tool" }
foreach ($tool in $deny) { $flags += "--deny-tool=$tool" }

$arguments = @($copilot | Select-Object -Skip 1) + @('-p', "Implement ticket $ticket from the Markdown tracker. Follow your configuration, then hand over or escalate.") + $flags
exit (Invoke-Program -Program $copilot[0] -Arguments $arguments).Code
