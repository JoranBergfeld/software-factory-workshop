#Requires -Version 7
# Says whether a ticket is eligible for an activity: it carries the activity's
# trigger label and does not carry `escalate to human`. The PowerShell version of eligible.sh.
# See workshop/escalation/README.md.
#
#   pwsh workshop/escalation/eligible.ps1 <ticket number> <activity>
#
# Exit 0 when the ticket is eligible, 1 when it is not, with the reason on stdout.
# Exit 2 for an unknown activity or ticket. TRACKER_DIR passes through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$OutputEncoding = $utf8

function Write-Line([string]$Text) { [Console]::Out.Write("$Text`n") }

$tracker = Join-Path $PSScriptRoot '../tracker/tracker.ps1'

if ($args.Count -ne 2) {
  [Console]::Error.Write("usage: eligible.ps1 <ticket number> <activity>`n")
  exit 2
}
$ticket = [string]$args[0]
$activity = [string]$args[1]

# The trigger label each activity starts on.
$trigger = switch -CaseSensitive ($activity) {
  'triage' { 'needs-triage' }
  'classification' { 'ready-for-classification' }
  'spec-writing' { 'ready-for-spec' }
  'implementation' { 'ready-for-build' }
  'review' { 'ready-for-review' }
  'deployment' { 'ready-for-deploy' }
  default {
    [Console]::Error.Write("eligible.ps1: no activity named $activity; the activities are triage, classification, spec-writing, implementation, review and deployment`n")
    exit 2
  }
}

# The tracker runs in its own pwsh process, as tracker.sh runs in its own bash process.
$labels = @(& ([Environment]::ProcessPath) -NoLogo -NoProfile -ExecutionPolicy Bypass -File $tracker labels $ticket)
if ($LASTEXITCODE -ne 0) { exit 2 }

if ($labels -ccontains 'escalate to human') {
  Write-Line "ticket $ticket is not eligible for ${activity}: it carries escalate to human. A person resumes it by replacing that label with $trigger."
  exit 1
}
if ($labels -cnotcontains $trigger) {
  Write-Line "ticket $ticket is not eligible for ${activity}: it does not carry $trigger."
  exit 1
}
Write-Line "ticket $ticket is eligible for ${activity}: it carries $trigger."
