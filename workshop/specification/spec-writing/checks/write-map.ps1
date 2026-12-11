#Requires -Version 7
# Writes a Wayfinder map for a large or cross-cutting ticket, the PowerShell version of
# write-map.sh. The wayfinder skill maps with it.
# See workshop/specification/spec-writing/README.md#wayfinder-maps.
#
#   Get-Content -Raw map.md | pwsh workshop/specification/spec-writing/checks/write-map.ps1 <ticket number>
#
# Reads the map from stdin: a "## Wayfinder map" section with a "### Destination", a
# "### Decisions" section that holds one "#### <title>" subsection per decision, each
# with its question, and any other "### " sections, such as "### Out of scope".
#
# For each decision it creates one decision ticket, titled with the decision's title,
# whose body is the question and a link back to the ticket. A decision ticket carries
# the label wayfinder:decision and no state label, so no activity starts on it: a person
# answers it. The map goes into the ticket's body in place of its short spec, with each
# decision as "- [ ] #<number> <title>". The ticket's labels do not change.
#
# Exit 0 when it wrote the map. Exit 2 when the command was wrong, the ticket is not on
# ready-for-spec, is neither size:large nor cross-cutting, already has a map, or the
# input is not a map with at least one decision; then nothing changed.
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
  Write-ErrorLine 'usage: write-map.sh <ticket number>, with the map on stdin'
  exit 2
}
$ticket = [string]$args[0]
$found = Invoke-Workshop $tracker @('path', $ticket)
if ($found.Code -ne 0) { exit 2 }
$path = $found.Text

$labels = (Invoke-Workshop $tracker @('labels', $ticket)).Lines
if ($labels -cnotcontains 'ready-for-spec') {
  Write-ErrorLine "ticket $ticket is not on ready-for-spec. Nothing changed."
  exit 2
}
if ($labels -cnotcontains 'size:large' -and $labels -cnotcontains 'cross-cutting') {
  Write-ErrorLine "ticket $ticket is neither size:large nor cross-cutting: it gets a short spec, not a Wayfinder map. Nothing changed."
  exit 2
}
$ticketLines = Split-Lines ([IO.File]::ReadAllText($path))
if ($ticketLines -ccontains '## Wayfinder map') {
  Write-ErrorLine "ticket $ticket already has a Wayfinder map. Nothing changed."
  exit 2
}

$lines = [Console]::In.ReadToEnd().Replace("`r", '').TrimEnd("`n").Split("`n")
$first = $lines | Where-Object { $_ -notmatch '^\s*$' } | Select-Object -First 1
if ($first -cne '## Wayfinder map') {
  Write-ErrorLine 'the map must start with "## Wayfinder map". Nothing changed.'
  exit 2
}
$map = @($lines[([array]::IndexOf($lines, '## Wayfinder map'))..($lines.Count - 1)])

# The decisions: the title and the question of each "#### " subsection under "### Decisions".
$decisions = [Collections.Generic.List[object]]::new()
$inDecisions = $false
foreach ($line in $map) {
  if ($line.StartsWith('### ')) { $inDecisions = $line -ceq '### Decisions'; $current = $null; continue }
  if ($inDecisions -and $line.StartsWith('#### ')) {
    $current = [pscustomobject]@{ Title = $line.Substring(5); Question = [Collections.Generic.List[string]]::new() }
    $decisions.Add($current)
    continue
  }
  if ($null -ne $current) { $current.Question.Add($line) }
}
if ($decisions.Count -eq 0) {
  Write-ErrorLine 'the map has no decision: no "#### <title>" under "### Decisions". Nothing changed.'
  exit 2
}

$parentTitle = $ticketLines | Where-Object { $_.StartsWith('title: ') } | Select-Object -First 1 | ForEach-Object { $_.Substring(7) }
$work = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
[void][IO.Directory]::CreateDirectory($work)
try {
  # One decision ticket per decision. The question loses the empty lines around it.
  $numbers = @()
  foreach ($decision in $decisions) {
    $question = @($decision.Question)
    while ($question.Count -gt 0 -and $question[0] -eq '') { $question = @($question | Select-Object -Skip 1) }
    while ($question.Count -gt 0 -and $question[-1] -eq '') { $question = @($question | Select-Object -SkipLast 1) }
    $body = "---`ntitle: $($decision.Title)`n---`n`n## Question`n`n$($question -join "`n")`n`n## Map`n`n" +
      "A decision on the Wayfinder map of #$ticket, $parentTitle. A person answers it.`n"
    $file = Join-Path $work 'decision.md'
    [IO.File]::WriteAllText($file, $body, $utf8)
    $imported = Invoke-Workshop $tracker @('import', $file)
    if ($imported.Code -ne 0) { exit 2 }
    $number = $imported.Text
    [void](Invoke-Workshop $tracker @('set-labels', $number, 'wayfinder:decision'))
    $numbers += $number
  }
}
finally {
  Remove-Item -LiteralPath $work -Recurse -Force -ErrorAction SilentlyContinue
}

# The map, with each decision's subsection replaced by a line that links its ticket.
$list = @(for ($i = 0; $i -lt $decisions.Count; $i++) { "- [ ] #$($numbers[$i]) $($decisions[$i].Title)" })
$listed = $false
$inDecisions = $false
$newMap = [Collections.Generic.List[string]]::new()
foreach ($line in $map) {
  if ($line.StartsWith('### ')) {
    if ($inDecisions -and -not $listed) { $newMap.AddRange([string[]]$list); $newMap.Add(''); $listed = $true }
    $inDecisions = $line -ceq '### Decisions'
    $newMap.Add($line)
    if ($inDecisions) { $newMap.Add('') }
    continue
  }
  if ($inDecisions) { continue }
  $newMap.Add($line)
}
if ($inDecisions -and -not $listed) { $newMap.AddRange([string[]]$list) }

# Drops the short spec, then puts the map before "## Comments" or at the end.
$result = [Collections.Generic.List[string]]::new()
$comments = $false
$skipping = $false
$done = $false
$last = ''
$count = 0
foreach ($line in $ticketLines) {
  if ($comments) { $result.Add($line); continue }
  if ($line -ceq '## Comments') {
    $comments = $true
    $result.AddRange($newMap)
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
  $result.AddRange($newMap)
}
[IO.File]::WriteAllText($path, ($result -join "`n") + "`n", $utf8)

Write-Line "ticket ${ticket}: Wayfinder map written, decisions $(($numbers | ForEach-Object { "#$_" }) -join ', ')"
