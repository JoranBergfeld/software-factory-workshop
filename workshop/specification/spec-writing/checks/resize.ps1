#Requires -Version 7
# A resize in Specification, the PowerShell version of resize.sh: a person replaces the
# size of a ticket on ready-for-spec, without sending it back to Intake.
# See workshop/specification/spec-writing/README.md.
#
#   pwsh workshop/specification/spec-writing/checks/resize.ps1 <ticket number> <small|medium|large> --by <name>
#
# It replaces the size:<size> label, adds a comment in the person's name, and appends
# one line to the predicted-versus-actual log, with the source spec-resize. The ticket
# stays on ready-for-spec. What it gets next depends on the new size: a Wayfinder map for
# large work, a short spec for medium work, and acceptance criteria for small work,
# which then goes to Build through approval.
#
# The predicted size is the one in the ticket's last passed classification provenance.
# A ticket that classification did not size predicts the size it had before its first resize.
#
# Exit 0 when it recorded the resize. Exit 2 when the command was wrong, the ticket is
# not on ready-for-spec, or it already has that size; then nothing changed.
#
# SIZE_LOG overrides the log file. TRACKER_DIR and TRACKER_NOW pass through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$tracker = Join-Path $PSScriptRoot '../../../tracker/tracker.ps1'
$log = if ($env:SIZE_LOG) { $env:SIZE_LOG } else { Join-Path $PSScriptRoot '../../../intake/classification/predicted-vs-actual.tsv' }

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
  Write-ErrorLine 'usage: resize.sh <ticket number> <small|medium|large> --by <name>'
  exit 2
}
$ticket = [string]$args[0]
$actual = [string]$args[1]
$by = [string]$args[3]

$found = Invoke-Workshop $tracker @('path', $ticket)
if ($found.Code -ne 0) { exit 2 }
$path = $found.Text

$labels = @()
$current = ''
$type = 'none'
$onSpec = $false
foreach ($label in (Invoke-Workshop $tracker @('labels', $ticket)).Lines) {
  if ($label.StartsWith('size:')) { $current = $label.Substring(5); $labels += "size:$actual" }
  elseif ($label.StartsWith('type:')) { $type = $label.Substring(5); $labels += $label }
  elseif ($label -ceq 'ready-for-spec') { $onSpec = $true; $labels += $label }
  else { $labels += $label }
}
if ($current -eq '') { $labels += "size:$actual" }
if (-not $onSpec) {
  Write-ErrorLine "ticket $ticket is not on ready-for-spec. Nothing changed."
  exit 2
}
if ($current -ceq $actual) {
  Write-ErrorLine "ticket $ticket already has size:$actual. Nothing changed."
  exit 2
}

# The size in the last provenance block that classification-gate wrote for a passed output.
$ticketLines = [IO.File]::ReadAllText($path).Replace("`r", '').Split("`n")
$predicted = ''
$gate = $false
$inside = $false
foreach ($line in $ticketLines) {
  if ($line.StartsWith('### ')) { $gate = $line.StartsWith('### classification-gate, ') }
  if ($gate -and $line -ceq '```provenance') { $inside = $true; $passed = $false; $size = ''; continue }
  if ($inside -and $line -ceq '```') { $inside = $false; if ($passed) { $predicted = $size }; continue }
  if ($inside -and $line -cin 'schema-check: passed', 'schema-gate: passed') { $passed = $true }
  if ($inside -and $line.StartsWith('size: ')) { $size = $line.Substring(6) }
}
# A ticket classification did not size predicts what the first resize recorded, and
# without one, the size it has now.
if ($predicted -eq '') {
  $predicted = $ticketLines | ForEach-Object {
    if ($_ -cmatch '^Spec resize: [a-z]+ -> [a-z]+\. The predicted size was ([a-z]+)\.') { $Matches[1] }
  } | Select-Object -First 1
}
if (-not $predicted) { $predicted = if ($current) { $current } else { 'none' } }
$was = if ($current) { $current } else { 'none' }

$next = switch ($actual) {
  'large' { 'It stays on ready-for-spec and gets a Wayfinder map in place of a short spec.' }
  'medium' { 'It stays on ready-for-spec and gets a short spec.' }
  'small' { 'It stays on ready-for-spec until its acceptance criteria are written and approved, and then goes to Build.' }
}

$now = if ($env:TRACKER_NOW) { $env:TRACKER_NOW } else { [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture) }
[void](Invoke-Workshop $tracker (@('set-labels', $ticket) + $labels))
[void](Invoke-Workshop $tracker @('comment', $ticket, $by) -InputText "Spec resize: $was -> $actual. The predicted size was $predicted. $next`n")
[IO.File]::AppendAllText($log, (@($now, $ticket, $type, $predicted, $actual, 'spec-resize', $by) -join "`t") + "`n", $utf8)
Write-Line "ticket ${ticket}: size:$was -> size:$actual (spec resize, predicted $predicted)"
Write-Line $next
