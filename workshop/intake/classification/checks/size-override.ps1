#Requires -Version 7
# A size override, the PowerShell version of size-override.sh: a person replaces a
# ticket's size label after classification. See workshop/intake/classification/README.md.
#
#   pwsh workshop/intake/classification/checks/size-override.ps1 <ticket number> <small|medium|large> --by <name>
#
# It replaces the size:<size> label, adds a comment in the person's name, and appends
# one line to the predicted-versus-actual log. The classification agent's comment and
# the provenance comment stay as they are. The state label does not change.
# The predicted size is read from the ticket's last passed classification provenance.
# Exit 0 when it recorded the override. Exit 2 when the command was wrong, the ticket
# has no size prediction, or it already has that size; then nothing changed.
#
# SIZE_LOG overrides the log file. TRACKER_DIR and TRACKER_NOW pass through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$tracker = Join-Path $PSScriptRoot '../../../tracker/tracker.ps1'
$log = if ($env:SIZE_LOG) { $env:SIZE_LOG } else { Join-Path $PSScriptRoot '../predicted-vs-actual.tsv' }

function Write-Line([string]$Text) { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text) { [Console]::Error.Write("$Text`n") }

# Runs another workshop script with PowerShell 7 in a process of its own, as the bash
# version runs it with bash. Its stdin is the given text, or empty. Its stderr goes to
# this script's stderr. Returns its exit code, and its stdout as text without the last
# newline and as lines.
function Invoke-Workshop([string]$Path, [string[]]$Arguments = @(), [string]$InputText = '') {
  $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Path) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.RedirectStandardInput = $true
  $start.StandardInputEncoding = $utf8
  $start.RedirectStandardOutput = $true
  $start.StandardOutputEncoding = $utf8
  $process = [Diagnostics.Process]::Start($start)
  $process.StandardInput.Write($InputText)
  $process.StandardInput.Close()
  $text = $process.StandardOutput.ReadToEnd().Replace("`r`n", "`n").TrimEnd("`n")
  $process.WaitForExit()
  [pscustomobject]@{ Code = $process.ExitCode; Text = $text; Lines = @(if ($text -ne '') { $text -split "`n" }) }
}

if (-not ($args.Count -eq 4 -and $args[2] -ceq '--by' -and $args[3] -ne '') -or
  [string]$args[1] -cnotin 'small', 'medium', 'large') {
  Write-ErrorLine 'usage: size-override.sh <ticket number> <small|medium|large> --by <name>'
  exit 2
}
$ticket = [string]$args[0]
$actual = [string]$args[1]
$by = [string]$args[3]

$found = Invoke-Workshop $tracker @('path', $ticket)
if ($found.Code -ne 0) { exit 2 }
$path = $found.Text

# The size in the last provenance block that classification-gate wrote for a passed output.
$predicted = ''
$gate = $false
$inside = $false
foreach ($line in [IO.File]::ReadAllText($path).Replace("`r", '').Split("`n")) {
  if ($line.StartsWith('### ')) { $gate = $line.StartsWith('### classification-gate, ') }
  if ($gate -and $line -ceq '```provenance') { $inside = $true; $passed = $false; $size = ''; continue }
  if ($inside -and $line -ceq '```') { $inside = $false; if ($passed) { $predicted = $size }; continue }
  if ($inside -and $line -cin 'schema-check: passed', 'schema-gate: passed') { $passed = $true }
  if ($inside -and $line.StartsWith('size: ')) { $size = $line.Substring(6) }
}
if ($predicted -eq '') {
  Write-ErrorLine "ticket $ticket has no size prediction from classification. Nothing changed."
  exit 2
}

$labels = @()
$current = ''
$type = 'none'
foreach ($label in (Invoke-Workshop $tracker @('labels', $ticket)).Lines) {
  if ($label.StartsWith('size:')) { $current = $label.Substring(5); $labels += "size:$actual" }
  elseif ($label.StartsWith('type:')) { $type = $label.Substring(5); $labels += $label }
  else { $labels += $label }
}
if ($current -eq '') { $labels += "size:$actual" }
if ($current -ceq $actual) {
  Write-ErrorLine "ticket $ticket already has size:$actual. Nothing changed."
  exit 2
}
$was = if ($current) { $current } else { 'none' }

$now = if ($env:TRACKER_NOW) { $env:TRACKER_NOW } else { [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture) }
[void](Invoke-Workshop $tracker (@('set-labels', $ticket) + $labels))
[void](Invoke-Workshop $tracker @('comment', $ticket, $by) -InputText "Size override: $was -> $actual. The classification agent predicted $predicted.`n")
[IO.File]::AppendAllText($log, (@($now, $ticket, $type, $predicted, $actual, 'size-override', $by) -join "`t") + "`n", $utf8)
Write-Line "ticket ${ticket}: size:$was -> size:$actual (size override, predicted $predicted)"
