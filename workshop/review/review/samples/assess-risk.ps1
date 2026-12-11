#Requires -Version 7
# The sample risk assessment. It reads the candidate's diff and records a risk level on
# the ticket, where the merge check reads it: low, medium or high.
# The PowerShell version of assess-risk.sh, which describes the levels in full.
#
#   high    the candidate changes a file on a path in the risk-path list
#   medium  it changes more than LOW_RISK_MAX_LINES lines, or a binary file
#   low     everything else
#
# The risk-path list is workshop/review/review/checks/risk-paths.txt. A person owns it.
# The assessment reads it from the candidate's base, so a candidate cannot take its own
# path off the list.
#
#   pwsh workshop/review/review/checks/assess-risk.ps1 <ticket number>
#
# It becomes active when you copy it to checks/. Exit 0 when the risk is recorded.
# Exit 2 is a usage error, a ticket that is not eligible for review, a ticket with no
# candidate, or a base with no risk-path list, and changes nothing.
# REVIEW_REPO and REVIEW_TARGET pass through to workshop/review/candidate.ps1.
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

. (Join-Path $PSScriptRoot ../../common.ps1)
$tracker = Join-Path $PSScriptRoot ../../../tracker/tracker.ps1
$repo = if ($env:REVIEW_REPO) { $env:REVIEW_REPO } else { (Get-Trimmed (Invoke-Git -Arguments @('-C', $PSScriptRoot, 'rev-parse', '--show-toplevel')).Output) }
$env:REVIEW_REPO = $repo
$list = 'workshop/review/review/checks/risk-paths.txt'
$LowRiskMaxLines = 100

if ($args.Count -ne 1) { Write-ErrorLine 'usage: assess-risk.sh <ticket number>'; exit 2 }
$ticket = [string]$args[0]
if ((Invoke-Workshop $tracker @('path', $ticket) -Silent).Code -ne 0) { exit 2 }
$eligible = Invoke-Workshop (Join-Path $PSScriptRoot ../../../escalation/eligible.ps1) @($ticket, 'review') -Capture
if ($eligible.Code -ne 0) { Write-ErrorLine "assess-risk: $(Get-Trimmed $eligible.Output)"; exit 2 }
$shown = Invoke-Workshop (Join-Path $PSScriptRoot ../../candidate.ps1) @('show', $ticket) -Capture
if ($shown.Code -ne 0) { exit 2 }
$shownLines = @(Get-Lines $shown.Output)
$branch = Get-Field $shownLines branch
$revision = Get-Field $shownLines revision
$base = Get-Field $shownLines base
$short = Get-Short $revision

$listed = Invoke-Git -Arguments @('-C', $repo, 'show', "${base}:$list") -NoErrors
if ($listed.Code -ne 0) {
  Write-ErrorLine "assess-risk: the base of $branch, $(Get-Short $base), has no risk-path list at $list. A person writes it on main."
  exit 2
}
$patterns = @(Get-Lines $listed.Output | ForEach-Object { ($_ -replace '#.*', '').Trim() } | Where-Object { $_ -ne '' })
$listDigest = Get-TextDigest $listed.Output

$reasons = ''
$lines = 0
$binary = ''
foreach ($entry in (Get-Lines (Invoke-Git -Arguments @('-C', $repo, 'diff', '--numstat', '--no-renames', $base, $revision)).Output)) {
  $fields = $entry.Split("`t", 3)
  if ($fields.Count -lt 3 -or $fields[2] -eq '') { continue }
  $file = $fields[2]
  if ($fields[0] -eq '-') { $binary = $file }
  else { $lines += [int]$fields[0] + [int]$fields[1] }
  foreach ($pattern in $patterns) {
    # The pattern is a glob, as in a bash case: * matches any characters, slashes included.
    if ($file -clike $pattern) {
      $reasons += "- ``$file`` is on the risk path ``$pattern``.`n"
      break
    }
  }
}

if ($reasons -ne '') {
  $risk = 'high'
} elseif ($binary -ne '') {
  $risk = 'medium'
  $reasons = "- ``$binary`` is a binary file, which the assessment cannot measure.`n"
} elseif ($lines -gt $LowRiskMaxLines) {
  $risk = 'medium'
  $reasons = "- The change has $lines changed lines, more than $LowRiskMaxLines.`n"
} else {
  $risk = 'low'
  $reasons = "- The change has $lines changed lines and touches no risk path.`n"
}

$text = @(
  "Risk assessment for ``$branch`` at ``$short``."
  ''
  '```risk'
  "candidate: $branch"
  "revision: $revision"
  "risk: $risk"
  "risk-paths: $listDigest"
  "lines-changed: $lines"
  "at: $(Get-Now)"
  '```'
  ''
) -join "`n"
if ((Invoke-Workshop $tracker @('comment', $ticket, 'risk-assessment') -InputText ($text + "`n" + $reasons)).Code -ne 0) { exit 2 }
Write-Line "ticket $ticket, $branch at ${short}: risk $risk"
foreach ($reason in (Get-Lines $reasons)) { Write-Line (($reason -replace '^- ', '  ') -replace '`', '') }
