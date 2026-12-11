#Requires -Version 7
# Escalates a ticket to a human: the one command every activity escalates with.
# The PowerShell version of escalate.sh. See workshop/escalation/README.md.
#
#   pwsh workshop/escalation/escalate.ps1 <ticket number> <trigger label> <author> [--by <who>] < record
#
# Reads the three-part record from stdin. It has the lines "What happened:",
# "What was tried:" and "Decision needed:", in that order, each at the start of a line
# and with text after the colon. Other lines, such as a list of findings, may come
# between and after them.
#
# Replaces the trigger label with escalate to human and keeps the ticket's other
# labels. Then it adds the record to the ticket as a comment from <author>, under the
# line "Escalated to a human by <who>.", or "Escalated to a human by `<author>`."
# without --by. Prints "ticket <number>: <trigger label> -> escalate to human".
#
# Exit 0 when the ticket is escalated. Exit 2, with nothing changed, for a usage error,
# a ticket that does not exist or a record without its three parts in order.
#
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

. (Join-Path $PSScriptRoot ../review/common.ps1)
$tracker = Join-Path $PSScriptRoot ../tracker/tracker.ps1

function Exit-Usage {
  Write-ErrorLine 'usage: escalate.sh <ticket number> <trigger label> <author> [--by <who>] < record'
  exit 2
}

if ($args.Count -lt 3 -or [string]$args[1] -eq '' -or [string]$args[2] -eq '') { Exit-Usage }
$ticket = [string]$args[0]
$trigger = [string]$args[1]
$author = [string]$args[2]
$by = "``$author``"
for ($i = 3; $i -lt $args.Count) {
  if ($args[$i] -ceq '--by' -and $i + 1 -lt $args.Count -and [string]$args[$i + 1] -ne '') { $by = [string]$args[$i + 1]; $i += 2 }
  else { Exit-Usage }
}
# All of stdin, without its trailing newlines, as $(...) gives it in bash.
$reader = [IO.StreamReader]::new([Console]::OpenStandardInput(), [Text.UTF8Encoding]::new($false))
$record = $reader.ReadToEnd().Replace("`r", '').TrimEnd("`n")

# The parts the record lacks, or nothing when it has all three in order.
$recordLines = @(Get-Lines $record)
$names = 'What happened', 'What was tried', 'Decision needed'
$at = @(0, 0, 0)
for ($n = 0; $n -lt $recordLines.Count; $n++) {
  for ($i = 0; $i -lt 3; $i++) {
    $prefix = $names[$i] + ':'
    if (-not $at[$i] -and $recordLines[$n].StartsWith($prefix, [StringComparison]::Ordinal) -and
      ($recordLines[$n].Substring($prefix.Length) -replace '\s', '') -ne '') { $at[$i] = $n + 1 }
  }
}
$problems = for ($i = 0; $i -lt 3; $i++) {
  if (-not $at[$i]) { "the line `"$($names[$i]):`" is missing or has no text" }
  elseif ($i -gt 0 -and $at[$i - 1] -and $at[$i] -lt $at[$i - 1]) { "`"$($names[$i]):`" comes before `"$($names[$i - 1]):`"" }
}
if (@($problems).Count -gt 0) {
  Write-ErrorLine 'escalate: the record does not have the three parts; nothing changed'
  foreach ($problem in $problems) { Write-ErrorLine "- $problem" }
  exit 2
}

$labels = Invoke-Workshop $tracker @('labels', $ticket) -Capture
if ($labels.Code -ne 0) { exit 2 }
$kept = @(Get-Lines $labels.Output | Where-Object { $_ -ne '' -and $_ -cne $trigger -and $_ -cne 'escalate to human' })
if ((Invoke-Workshop $tracker (@('set-labels', $ticket, 'escalate to human') + $kept)).Code -ne 0) { exit 2 }
$null = Invoke-Workshop $tracker @('comment', $ticket, $author) -InputText "Escalated to a human by $by.`n`n$record`n"
Write-Line "ticket ${ticket}: $trigger -> escalate to human"
