#Requires -Version 7
# Writes a spec into a ticket, the PowerShell version of write-spec.sh. The to-spec skill
# drafts with it. See workshop/specification/spec-writing/README.md.
#
#   Get-Content -Raw spec.md | pwsh workshop/specification/spec-writing/checks/write-spec.ps1 <ticket number>
#
# Reads the spec from stdin: a "## Spec" section written from spec-template.md. The spec
# replaces the ticket's "## Spec" section when it has one. Otherwise it goes in before
# "## Comments", or at the end of a ticket with no comments. The command changes no label.
#
# Exit 0 when it wrote the spec. Exit 2 when the command was wrong, the ticket is not on
# ready-for-spec, or the input does not start with "## Spec"; then nothing changed.
#
# TRACKER_DIR passes through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
[Console]::InputEncoding = $utf8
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

# The lines of a text, as awk reads them: a newline at the end does not open another line.
function Split-Lines([string]$Text) {
  $lines = $Text.Replace("`r", '').Split("`n")
  if ($Text.EndsWith("`n")) { $lines = $lines[0..($lines.Count - 2)] }
  if ($Text -eq '') { $lines = @() }
  , $lines
}

if ($args.Count -ne 1) {
  Write-ErrorLine 'usage: write-spec.sh <ticket number>, with the spec on stdin'
  exit 2
}
$ticket = [string]$args[0]
$found = Invoke-Workshop $tracker @('path', $ticket)
if ($found.Code -ne 0) { exit 2 }
$path = $found.Text

if ((Invoke-Workshop $tracker @('labels', $ticket)).Lines -cnotcontains 'ready-for-spec') {
  Write-ErrorLine "ticket $ticket is not on ready-for-spec. Nothing changed."
  exit 2
}

$text = [Console]::In.ReadToEnd().Replace("`r", '').TrimEnd("`n")
$lines = $text.Split("`n")
$first = $lines | Where-Object { $_ -notmatch '^\s*$' } | Select-Object -First 1
if ($first -cne '## Spec') {
  Write-ErrorLine 'the spec must start with "## Spec". Nothing changed.'
  exit 2
}
$spec = $lines[([array]::IndexOf($lines, '## Spec'))..($lines.Count - 1)]

# Drops the old "## Spec" section, then puts the new one before "## Comments" or at the end.
$result = [Collections.Generic.List[string]]::new()
$comments = $false
$skipping = $false
$done = $false
$last = ''
$count = 0
foreach ($line in (Split-Lines ([IO.File]::ReadAllText($path)))) {
  if ($comments) { $result.Add($line); continue }
  if ($line -ceq '## Comments') {
    $comments = $true
    $result.AddRange([string[]]$spec)
    $result.Add('')
    $done = $true
    $result.Add($line)
    continue
  }
  if ($line.StartsWith('## ')) { $skipping = $line -ceq '## Spec' }
  if ($skipping) { continue }
  $last = $line
  $count++
  $result.Add($line)
}
if (-not $done) {
  if ($count -gt 0 -and $last -ne '') { $result.Add('') }
  $result.AddRange([string[]]$spec)
}
[IO.File]::WriteAllText($path, ($result -join "`n") + "`n", $utf8)
Write-Line "ticket ${ticket}: spec written"
