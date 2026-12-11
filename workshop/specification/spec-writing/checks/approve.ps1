#Requires -Version 7
# Approval of a spec, the PowerShell version of approve.sh: a person approves the spec in
# a ticket on ready-for-spec. See workshop/specification/spec-writing/README.md.
#
#   pwsh workshop/specification/spec-writing/checks/approve.ps1 <ticket number> --by <name>
#
# Approval moves the ticket to ready-for-build only when the build-ready check passes
# on its spec. Then it replaces ready-for-spec with ready-for-build and adds a comment
# in the person's name. Approval sets no priority: when the work is built stays with a
# person. A large or cross-cutting ticket is not approved here: it gets a Wayfinder map.
#
# Exit 0 when the ticket moved to ready-for-build. Exit 1 when the spec is not
# build-ready or the ticket needs a Wayfinder map; then nothing changed and the lines
# say why. Exit 2 when the command was wrong or the ticket is not on ready-for-spec.
#
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$tracker = Join-Path $PSScriptRoot '../../../tracker/tracker.ps1'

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

if (-not ($args.Count -eq 3 -and $args[1] -ceq '--by' -and $args[2] -ne '')) {
  Write-ErrorLine 'usage: approve.sh <ticket number> --by <name>'
  exit 2
}
$ticket = [string]$args[0]
$by = [string]$args[2]
if ((Invoke-Workshop $tracker @('path', $ticket)).Code -ne 0) { exit 2 }

$current = (Invoke-Workshop $tracker @('labels', $ticket)).Lines
$wayfinder = ''
foreach ($label in $current) {
  if ($label -ceq 'size:large' -or $label -ceq 'cross-cutting') { $wayfinder = $label }
}
if ($current -cnotcontains 'ready-for-spec') {
  Write-ErrorLine "ticket $ticket is not on ready-for-spec. Nothing changed."
  exit 2
}
if ($wayfinder) {
  Write-Line "ticket ${ticket}: not approved, it stays on ready-for-spec"
  Write-Line "- the ticket is ${wayfinder}: it gets a Wayfinder map, not a short spec"
  exit 1
}

$check = Invoke-Workshop (Join-Path $PSScriptRoot 'build-ready.ps1') @($ticket)
if ($check.Code -ne 0) {
  Write-Line $check.Text
  Write-Line "ticket ${ticket}: not approved, it stays on ready-for-spec"
  exit 1
}

$labels = @($current | ForEach-Object { if ($_ -ceq 'ready-for-spec') { 'ready-for-build' } else { $_ } })
[void](Invoke-Workshop $tracker (@('set-labels', $ticket) + $labels))
[void](Invoke-Workshop $tracker @('comment', $ticket, $by) -InputText "Approved the spec. The build-ready check passed. Approval does not set priority.`n")
Write-Line "ticket ${ticket}: ready-for-spec -> ready-for-build (approved by $by)"
