#Requires -Version 7
# The checks runner. It stands in for a hosted CI run: it starts on ready-for-review,
# runs every check in checks/required/ on the candidate's revision and writes each
# check's result to the ticket. It changes no label: the merge check reads the results.
# See workshop/review/review/README.md. The PowerShell version of run-checks.sh.
#
#   pwsh workshop/review/review/checks/run-checks.ps1 <ticket number>
#
# A check is a PowerShell script, checks/required/<name>.ps1, beside its bash version
# <name>.sh. It runs in a temporary checkout of the candidate's revision, with
# CANDIDATE_BRANCH, CANDIDATE_REVISION and CANDIDATE_BASE set, and passes when it
# exits 0. Every check in the folder is required.
#
# Exit 0 when every check passed and 1 when any failed. Exit 2 is a usage error, a
# ticket that is not eligible for review (see workshop/escalation/eligible.sh) or a
# ticket with no candidate, and changes nothing.
# REVIEW_REPO and REVIEW_TARGET pass through to workshop/review/candidate.ps1.
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

. (Join-Path $PSScriptRoot ../../common.ps1)
$tracker = Join-Path $PSScriptRoot ../../../tracker/tracker.ps1
$repo = if ($env:REVIEW_REPO) { $env:REVIEW_REPO } else { (Get-Trimmed (Invoke-Git -Arguments @('-C', $PSScriptRoot, 'rev-parse', '--show-toplevel')).Output) }
$env:REVIEW_REPO = $repo

if ($args.Count -ne 1) { Write-ErrorLine 'usage: run-checks.sh <ticket number>'; exit 2 }
$ticket = [string]$args[0]
if ((Invoke-Workshop $tracker @('path', $ticket) -Silent).Code -ne 0) { exit 2 }
$eligible = Invoke-Workshop (Join-Path $PSScriptRoot ../../../escalation/eligible.ps1) @($ticket, 'review') -Capture
if ($eligible.Code -ne 0) { Write-ErrorLine "run-checks: $(Get-Trimmed $eligible.Output)"; exit 2 }
$shown = Invoke-Workshop (Join-Path $PSScriptRoot ../../candidate.ps1) @('show', $ticket) -Capture
if ($shown.Code -ne 0) { exit 2 }
$lines = @(Get-Lines $shown.Output)
$branch = Get-Field $lines branch
$revision = Get-Field $lines revision
$base = Get-Field $lines base
$short = Get-Short $revision

$required = Join-Path $PSScriptRoot required
$checks = @(Get-ChildItem -LiteralPath $required -Filter '*.ps1' -File | Sort-Object -Property Name -Culture '' | ForEach-Object FullName)
if ($checks.Count -eq 0) { Write-ErrorLine "run-checks: there is no check in $required"; exit 2 }

$tree = New-TemporaryPath
if ((Invoke-Git -Arguments @('-C', $repo, 'worktree', 'add', '-q', '--detach', $tree, $revision)).Code -ne 0) { exit 2 }
$pwsh = (Get-Process -Id $PID).Path

try {
  $results = [Collections.Generic.List[object]]::new()
  $failed = 0
  foreach ($check in $checks) {
    $name = [IO.Path]::GetFileNameWithoutExtension($check)
    $env:CANDIDATE_BRANCH = $branch
    $env:CANDIDATE_REVISION = $revision
    $env:CANDIDATE_BASE = $base
    Push-Location -LiteralPath $tree
    $global:LASTEXITCODE = 0
    $log = @(& $pwsh -NoLogo -NoProfile -File $check 2>&1 | ForEach-Object { "$_" })
    $code = $LASTEXITCODE
    Pop-Location
    Remove-Item Env:CANDIDATE_BRANCH, Env:CANDIDATE_REVISION, Env:CANDIDATE_BASE
    $status = if ($code -eq 0) { 'passed' } else { 'failed'; $failed = 1 }
    $results.Add([pscustomobject]@{ Name = $name; Status = $status; Log = $log })
    Write-Line "ticket $ticket, $branch at ${short}: ${name}: $status"
  }

  $text = [Text.StringBuilder]::new()
  $add = { param([string]$Line = '') [void]$text.Append($Line + "`n") }
  & $add "Checks for ``$branch`` at ``$short``."
  & $add
  & $add '```checks'
  & $add "candidate: $branch"
  & $add "revision: $revision"
  & $add "base: $base"
  foreach ($result in $results) { & $add "check $($result.Name): $($result.Status)" }
  & $add "at: $(Get-Now)"
  & $add '```'
  foreach ($result in $results) {
    if ($result.Status -ne 'failed') { continue }
    & $add
    & $add "Output of ``$($result.Name)``, last 40 lines:"
    & $add
    & $add '````text'
    foreach ($line in @($result.Log | Select-Object -Last 40)) { & $add $line.Replace("`r", '') }
    & $add '````'
  }
  $null = Invoke-Workshop $tracker @('comment', $ticket, 'checks-runner') -InputText $text.ToString()
} finally {
  $null = Invoke-Git -Arguments @('-C', $repo, 'worktree', 'remove', '--force', $tree)
}

exit $failed
