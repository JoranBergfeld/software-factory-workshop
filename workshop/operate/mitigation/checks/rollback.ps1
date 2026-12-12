#Requires -Version 7
# The rollback tool. It restores the known-good revision that the diagnosis check
# recorded on an incident, and only when a person has approved it.
# See workshop/operate/README.md.
#
#   pwsh workshop/operate/mitigation/checks/rollback.ps1 <incident number> [--timeout <seconds>]
#
# Needs rollback-approved on the incident. The approval is the relabel from
# rollback-proposed to rollback-approved, done by a person.
#   Exit 0  the revision is live. rollback-approved becomes rolled-back.
#   Exit 1  the revision is not one the checkpoint has, or its deploy failed.
#           rollback-approved becomes escalate to human, with the record.
#   Exit 2  no approval, or a usage error. Nothing changes.
#
# INCIDENTS_DIR and TRACKER_NOW pass through to the incident record.
#
# The PowerShell version of rollback.sh: same arguments, output, exit codes and incident changes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

# Runs another workshop PowerShell script in its own pwsh, as the bash version runs `bash x.sh`.
# Without -Capture its output passes through. With -Capture it returns the output without the
# trailing newlines, as $(...) does. -Stdin gives the script that text on its standard input.
# $LASTEXITCODE is the script's exit code.
function Invoke-Workshop {
  param([string]$Path, [string[]]$Arguments = @(), [string]$Stdin, [switch]$Capture)
  $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-File', $Path) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.RedirectStandardOutput = $Capture.IsPresent
  $start.RedirectStandardInput = $PSBoundParameters.ContainsKey('Stdin')
  if ($Capture) { $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false) }
  if ($start.RedirectStandardInput) { $start.StandardInputEncoding = [Text.UTF8Encoding]::new($false) }
  $process = [Diagnostics.Process]::Start($start)
  if ($start.RedirectStandardInput) { $process.StandardInput.Write($Stdin); $process.StandardInput.Close() }
  $output = if ($Capture) { $process.StandardOutput.ReadToEnd() }
  $process.WaitForExit()
  $global:LASTEXITCODE = $process.ExitCode
  if ($Capture) { $output.TrimEnd("`n") }
}

$operate = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$incident = Join-Path $operate incident.ps1

$number = if ($args.Count -gt 0) { [string]$args[0] } else { '' }
$rest = @($args | Select-Object -Skip 1 | ForEach-Object { [string]$_ })
if (-not $number) { Write-ErrorLine 'usage: rollback.ps1 <incident number> [--timeout <seconds>]'; exit 2 }
$null = Invoke-Workshop $incident path, $number -Capture
if ($LASTEXITCODE -ne 0) { exit 2 }

$labels = @((Invoke-Workshop $incident labels, $number -Capture) -split "`n" | Where-Object { $_ })
if ($labels -cnotcontains 'rollback-approved') {
  Write-Line "REFUSED: incident $number has no rollback-approved label. A person approves the proposed rollback by replacing rollback-proposed with rollback-approved."
  exit 2
}

$revision = Invoke-Workshop $incident field, $number, known-good-revision -Capture
$service = Invoke-Workshop $incident field, $number, service -Capture
if (-not $service) { $service = 'ordering-api' }

if (-not $revision -or -not (Test-Path -PathType Leaf (Join-Path $operate "revisions/$revision.js"))) {
  Invoke-Workshop $incident escalate, $number, rollback, rollback-approved,
  "the rollback was approved, but the known-good revision recorded on the incident, '$revision', is not a revision the checkpoint has.",
  "the rollback tool looked for ``workshop/operate/revisions/$revision.js`` and deployed nothing.",
  "choose the revision to restore. Set the known-good-revision field of the incident and replace ``escalate to human`` with ``rollback-approved``, or with ``ready-for-investigation`` to investigate again."
  Write-Line "incident ${number}: rollback-approved -> escalate to human (no revision $revision)"
  exit 1
}

Write-Line "restoring $revision on $service"
$lines = & ([Environment]::ProcessPath) -NoLogo -NoProfile -File (Join-Path $operate revisions/deploy-revision.ps1) $revision @rest 2>&1 |
  ForEach-Object { "$_" }
$code = $LASTEXITCODE
$output = (@($lines) -join "`n").TrimEnd("`n")
Write-Line $output
$result = ($output -split "`n")[-1]

if ($code -ne 0) {
  Invoke-Workshop $incident escalate, $number, rollback, rollback-approved,
  "the approved rollback to $revision on $service did not go live. The deploy command exited ${code}: $result",
  "the rollback tool ran ``bash workshop/operate/revisions/deploy-revision.sh $revision`` once.",
  "find out why the deploy failed and decide how to recover. To try the rollback again, replace ``escalate to human`` with ``rollback-approved``."
  Write-Line "incident ${number}: rollback-approved -> escalate to human (deploy exited $code)"
  exit 1
}

$kept = @((Invoke-Workshop $incident labels, $number -Capture) -split "`n" | Where-Object { $_ -and $_ -cne 'rollback-approved' })
Invoke-Workshop $incident (@('set-labels', $number, 'rolled-back') + $kept)
Invoke-Workshop $incident set-field, $number, active-revision, $revision
$comment = @(
  "Restored $revision on $service."
  ''
  '```'
  $result
  '```'
  ''
  "Next: the recovery check, ``bash workshop/operate/mitigation/checks/recovery-check.sh $number``."
) -join "`n"
Invoke-Workshop $incident comment, $number, rollback -Stdin "$comment`n"
Write-Line "incident ${number}: rollback-approved -> rolled-back ($revision on $service)"
