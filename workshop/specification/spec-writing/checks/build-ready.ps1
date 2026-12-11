#Requires -Version 7
# The build-ready check, the PowerShell version of build-ready.sh.
# See workshop/specification/spec-writing/README.md.
#
#   pwsh workshop/specification/spec-writing/checks/build-ready.ps1 <ticket number>
#
# Reads the spec in a ticket of the Markdown tracker: the "## Spec" section, written
# from workshop/specification/spec-writing/spec-template.md. Passes when every section
# of the template is filled, the Ticket section links to the ticket as #<number>, and
# there is at least one acceptance criterion.
#
# Exit 0 when the spec passes, 1 when it fails, with one line per problem, and 2 on a
# usage error. The check reads the ticket and changes nothing: no label, no comment.
# It cannot tell whether a criterion is verifiable. That is the critique's job.
#
# TRACKER_DIR passes through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$tracker = Join-Path $PSScriptRoot '../../../tracker/tracker.ps1'
$sections = @('Ticket', 'Outcome', 'Boundaries', 'Acceptance criteria')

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

# Removes HTML comments, which is where the template keeps its guidance. A comment can
# span lines. Everything from its first <!-- to the last --> of the lines it joins goes.
function Remove-Comments([string[]]$Lines) {
  for ($i = 0; $i -lt $Lines.Count; $i++) {
    $chunk = $Lines[$i]
    if ($chunk.Contains('<!--')) {
      while (-not $chunk.Contains('-->') -and $i + 1 -lt $Lines.Count) { $i++; $chunk += "`n" + $Lines[$i] }
      if ($chunk.Contains('-->')) { $chunk = $chunk -replace '(?s)<!--.*-->', '' }
    }
    $chunk -split "`n"
  }
}

if ($args.Count -ne 1) {
  Write-ErrorLine 'usage: build-ready.sh <ticket number>'
  exit 2
}
$ticket = [string]$args[0]
$found = Invoke-Workshop $tracker @('path', $ticket)
if ($found.Code -ne 0) { exit 2 }
$ticketLines = [IO.File]::ReadAllText($found.Text).Replace("`r", '').Split("`n")

# The "## Spec" section of the ticket without HTML comments. Empty when the ticket has no spec.
$inside = $false
$specLines = @(foreach ($line in $ticketLines) {
    if ($line.StartsWith('## ')) { $inside = $line -ceq '## Spec'; continue }
    if ($inside) { $line }
  })
$spec = @(Remove-Comments $specLines)

# The lines of one "### " section of the spec, or $null when there is no such heading.
function Get-Section([string]$Name) {
  $inside = $false
  $seen = $false
  $body = @(foreach ($line in $spec) {
      if ($line.StartsWith('### ')) { $inside = $line -ceq "### $Name"; if ($inside) { $seen = $true }; continue }
      if ($inside) { $line }
    })
  if ($seen) { , $body } else { $null }
}

# A filled section has a line of text. An empty checkbox, "- [ ]", is not text.
function Test-Filled([string[]]$Lines) {
  if ($Lines.Count -eq 0) { return $false }
  @($Lines | Where-Object { $_ -notmatch '^\s*([-*]\s*(\[[ xX]?\])?)?\s*$' }).Count -gt 0
}

$problems = @()
if ($ticketLines -cnotcontains '## Spec') {
  $problems += 'the ticket has no spec: there is no "## Spec" section'
}
else {
  foreach ($name in $sections) {
    $body = Get-Section $name
    if ($null -eq $body) { $problems += "the spec has no $name section" }
    elseif (-not (Test-Filled $body)) { $problems += "the $name section is not filled" }
  }
  # The Ticket section links to this ticket: #<number>, a GitHub issue URL that ends in
  # /issues/<number>, or a path to the ticket's file in the Markdown tracker.
  $number = [regex]::Escape($ticket)
  $link = "(^|[^\p{L}\p{N}&/])#$number([^0-9]|$)|/issues/$number([^0-9]|$)|tickets/$number-"
  $body = @(Get-Section 'Ticket')
  if ((Test-Filled $body) -and -not ($body | Where-Object { $_ -match $link })) {
    $problems += "the spec does not link to its ticket, #$ticket"
  }
  # An acceptance criterion is a list item with text, with or without a checkbox.
  $criteria = @(Get-Section 'Acceptance criteria') |
    ForEach-Object { $_ -replace '^(\s*([-*]|[0-9]+\.)\s+)\[[ xX]?\]', '$1' } |
    Where-Object { $_ -match '^\s*([-*]|[0-9]+\.)\s+\S' }
  if (-not $criteria) { $problems += 'the spec has no acceptance criterion' }
}

if ($problems.Count -gt 0) {
  Write-Line "ticket ${ticket}: build-ready check failed"
  foreach ($problem in $problems) { Write-Line "- $problem" }
  exit 1
}
Write-Line "ticket ${ticket}: build-ready check passed"
