#Requires -Version 7
# Records a person's approval of the candidate's current revision on the ticket.
# An approval names the revision, so a new commit on the candidate needs a new approval.
# See workshop/review/review/README.md. The PowerShell version of approve.sh.
#
#   pwsh workshop/review/review/checks/approve.ps1 <ticket number> <your name>
#
# Exit 0 when the approval is recorded. Exit 2 for a usage error or a ticket with no
# candidate. REVIEW_REPO, REVIEW_TARGET, TRACKER_DIR and TRACKER_NOW pass through.

. (Join-Path $PSScriptRoot ../../common.ps1)
$tracker = Join-Path $PSScriptRoot ../../../tracker/tracker.ps1

if ($args.Count -ne 2 -or [string]$args[1] -eq '') { Write-ErrorLine 'usage: approve.sh <ticket number> <your name>'; exit 2 }
$ticket = [string]$args[0]
$name = [string]$args[1]
if ($name.Contains(',')) { Write-ErrorLine 'approve.sh: a name cannot contain a comma'; exit 2 }
$shown = Invoke-Workshop (Join-Path $PSScriptRoot ../../candidate.ps1) @('show', $ticket) -Capture
if ($shown.Code -ne 0) { exit 2 }
$lines = @(Get-Lines $shown.Output)
$branch = Get-Field $lines branch
$revision = Get-Field $lines revision

$comment = Invoke-Workshop $tracker @('comment', $ticket, $name) -InputText "Approved ``$branch`` at ``$revision``.`n"
if ($comment.Code -ne 0) { exit 2 }
Write-Line "ticket ${ticket}: $name approved $branch at $(Get-Short $revision)"
