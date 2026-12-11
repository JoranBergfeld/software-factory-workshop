#Requires -Version 7
# The recovery check. After a rollback it runs the same checkout probe that showed
# the failure and attaches the result to the incident. See workshop/operate/README.md.
#
#   pwsh workshop/operate/mitigation/checks/recovery-check.ps1 <incident number>
#
# Needs rolled-back on the incident.
#   Exit 0  the probe passed. rolled-back becomes recovered, and the recovery field is passed.
#   Exit 1  the probe failed. rolled-back becomes escalate to human, with the record,
#           and the recovery field is failed.
#   Exit 2  the incident has not been rolled back, or a usage error. Nothing changes.
#
# INCIDENTS_DIR, TRACKER_NOW and ORDERING_API_URL pass through.
#
# The PowerShell version of recovery-check.sh: same arguments, output, exit codes and incident changes.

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

$here = $PSScriptRoot
$incident = [IO.Path]::GetFullPath((Join-Path $here '../../incident.ps1'))

$number = if ($args.Count -gt 0) { [string]$args[0] } else { '' }
if ($args.Count -ne 1) { Write-ErrorLine 'usage: recovery-check.ps1 <incident number>'; exit 2 }
$null = Invoke-Workshop $incident path, $number -Capture
if ($LASTEXITCODE -ne 0) { exit 2 }

$labels = @((Invoke-Workshop $incident labels, $number -Capture) -split "`n" | Where-Object { $_ })
if ($labels -cnotcontains 'rolled-back') {
  Write-Line "REFUSED: incident $number has no rolled-back label. The recovery check runs after the rollback."
  exit 2
}

$probe = @(& ([Environment]::ProcessPath) -NoLogo -NoProfile -File (Join-Path $here checkout-probe.ps1) 2>&1 | ForEach-Object { "$_" })
$result = if ($probe.Count -gt 0) { $probe[-1] } else { '' }
$revision = Invoke-Workshop $incident field, $number, active-revision -Capture

if ($result.Split(':')[0] -ceq 'PASS') {
  $kept = @((Invoke-Workshop $incident labels, $number -Capture) -split "`n" | Where-Object { $_ -and $_ -cne 'rolled-back' })
  Invoke-Workshop $incident (@('set-labels', $number, 'recovered') + $kept)
  Invoke-Workshop $incident set-field, $number, recovery, passed
  $comment = @(
    "Recovery check passed on $revision. The checkout probe, ``workshop/operate/mitigation/checks/checkout-probe.sh``, printed:"
    ''
    '```'
    $result
    '```'
  ) -join "`n"
  Invoke-Workshop $incident comment, $number, recovery-check -Stdin "$comment`n"
  Write-Line "incident ${number}: rolled-back -> recovered"
  Write-Line $result
  exit 0
}

Invoke-Workshop $incident set-field, $number, recovery, failed
$happened = @("after the rollback to $revision the checkout probe still fails. It printed:", '', '```', $result, '```') -join "`n"
Invoke-Workshop $incident escalate, $number, recovery-check, rolled-back, $happened,
"the recovery check ran ``workshop/operate/mitigation/checks/checkout-probe.sh`` once, after the rollback.",
"the incident is not recovered, and no prevention ticket is filed. Decide on another recovery action. To run the recovery check again, replace ``escalate to human`` with ``rolled-back``; to investigate again, with ``ready-for-investigation``."
Write-Line "incident ${number}: rolled-back -> escalate to human (recovery check failed)"
Write-Line $result
exit 1
