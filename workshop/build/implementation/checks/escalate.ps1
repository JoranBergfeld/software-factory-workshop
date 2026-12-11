#Requires -Version 7
# The escalation command of the implementation agent. When the agent stops, it writes
# the three-part record to a file and runs this command, which puts the record on the
# ticket and replaces ready-for-build with escalate to human.
# See workshop/build/implementation/README.md and workshop/escalation/README.md.
# The PowerShell version of escalate.sh.
#
#   pwsh workshop/build/implementation/checks/escalate.ps1 <ticket number> <record file> [--agent <name>]
#
# The record file has three lines, in this order, each with text after the colon:
#   What happened: ...
#   What was tried: ...
#   Decision needed: ...
#
# Exit 0 when the ticket is escalated. Exit 2, with nothing changed, for a usage error,
# a record without its three parts, or a ticket that is not eligible for
# implementation (see workshop/escalation/eligible.sh).
#
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

. (Join-Path $PSScriptRoot ../../../review/common.ps1)
$tracker = Join-Path $PSScriptRoot ../../../tracker/tracker.ps1

function Exit-Usage {
  Write-ErrorLine 'usage: escalate.sh <ticket number> <record file> [--agent <name>]'
  exit 2
}

if ($args.Count -lt 2) { Exit-Usage }
$ticket = [string]$args[0]
$record = [string]$args[1]
$agent = 'implementation'
for ($i = 2; $i -lt $args.Count) {
  if ($args[$i] -eq '--agent' -and $i + 1 -lt $args.Count -and [string]$args[$i + 1] -ne '') { $agent = [string]$args[$i + 1]; $i += 2 }
  else { Exit-Usage }
}
if ((Invoke-Workshop $tracker @('path', $ticket) -Silent).Code -ne 0) { exit 2 }
$eligible = Invoke-Workshop (Join-Path $PSScriptRoot ../../../escalation/eligible.ps1) @($ticket, 'implementation') -Capture
if ($eligible.Code -ne 0) { Write-ErrorLine "escalate: $(Get-Trimmed $eligible.Output)"; exit 2 }
if (-not (Test-Path -LiteralPath $record -PathType Leaf)) { Write-ErrorLine "escalate: there is no record file $record"; exit 2 }

# The shared escalation command checks the three parts, replaces ready-for-build with
# escalate to human and posts the record. Each line of the record is its own paragraph.
$text = ''
foreach ($line in (Get-Lines ([IO.File]::ReadAllText($record)))) { if ($line -match '\S') { $text += "$line`n`n" } }
$text += "To resume, replace ``escalate to human`` with ``ready-for-build``.`n"
$result = Invoke-Workshop (Join-Path $PSScriptRoot ../../../escalation/escalate.ps1) @($ticket, 'ready-for-build', $agent, '--by', 'the implementation agent') -InputText $text -Silent
if ($result.Code -ne 0) { exit 2 }

Write-Line "ticket ${ticket}: ready-for-build -> escalate to human (record from $record)"
