#Requires -Version 7
# The keyword override, the PowerShell version of keyword-override.sh. It runs after the
# triage agent writes its output and before the schema check moves any label. When the
# ticket's title or body names a risk word from risk-words.txt, it sets crossCutting to
# true in the output, whatever the agent said, and leaves a comment that keeps the
# agent's value. See workshop/intake/triage/README.md, "Extra work".
#
#   pwsh workshop/intake/triage/checks/keyword-override.ps1 <ticket number> <output file>
#
# Exit 0 when it ran, whether or not it changed the output. Output that is not a JSON
# object with crossCutting is left as it is, for the schema check to escalate.
# Exit 2 is a usage error, a missing ticket, or a risk-word list it cannot read, and
# changes nothing.
#
# Needs PowerShell 7 only. RISK_WORDS overrides the list. TRACKER_DIR and TRACKER_NOW
# pass through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$tracker = Join-Path $PSScriptRoot '../../../tracker/tracker.ps1'
$wordsFile = if ($env:RISK_WORDS) { $env:RISK_WORDS } else { Join-Path $PSScriptRoot 'risk-words.txt' }
$wordsName = if ($env:RISK_WORDS) { $env:RISK_WORDS } else { 'workshop/intake/triage/checks/risk-words.txt' }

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

if ($args.Count -ne 2) {
  Write-ErrorLine 'usage: keyword-override.sh <ticket number> <output file>'
  exit 2
}
$ticket = [string]$args[0]
$outputFile = [string]$args[1]
$found = Invoke-Workshop $tracker @('path', $ticket)
if ($found.Code -ne 0) { exit 2 }
$path = $found.Text
if (-not (Test-Path -LiteralPath $wordsFile -PathType Leaf)) {
  Write-ErrorLine "keyword-override: no risk-word list at $wordsFile"
  exit 2
}

$words = @()
foreach ($line in [IO.File]::ReadAllText($wordsFile).Replace("`r", '').TrimEnd("`n").Split("`n")) {
  $line = $line.Trim()
  if ($line -eq '' -or $line.StartsWith('#')) { continue }
  if ($line -cnotmatch '^[a-z0-9]+([ -][a-z0-9]+)*$') {
    Write-ErrorLine "keyword-override: $wordsName has a line that is not a plain word: $line"
    exit 2
  }
  $words += $line
}

# The title and the body: the front matter's title, and everything after the front
# matter up to the comments.
$text = [Collections.Generic.List[string]]::new()
$part = 0
$number = 0
foreach ($line in [IO.File]::ReadAllText($path).Replace("`r", '').Split("`n")) {
  $number++
  if ($number -eq 1 -and $line -eq '---') { $part = 1; continue }
  if ($part -eq 1 -and $line.StartsWith('title: ')) { $text.Add($line.Substring(7)); continue }
  if ($part -eq 1 -and $line -eq '---') { $part = 2; continue }
  if ($part -eq 2 -and $line -eq '## Comments') { break }
  if ($part -eq 2) { $text.Add($line) }
}

# A word matches at the start of a word of the text, in any case.
$found = ''
foreach ($word in $words) {
  if ($text | Where-Object { $_ -match "(^|[^\p{L}\p{N}])$word" }) {
    $found = $word
    break
  }
}

if ($found -eq '') {
  Write-Line "ticket ${ticket}: no risk word; the output is unchanged"
  exit 0
}

$output = $null
try { $output = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($outputFile)) } catch { }
if ($output -isnot [Text.Json.Nodes.JsonObject] -or -not $output.ContainsKey('crossCutting')) {
  Write-Line "ticket ${ticket}: names the risk word $found, but the output is not a triage output; left for the schema check"
  exit 0
}

$was = if ($null -eq $output['crossCutting']) { 'null' } else { $output['crossCutting'].ToJsonString() }
if ($was -eq 'true') {
  Write-Line "ticket ${ticket}: names the risk word $found; the output already says crossCutting true"
  exit 0
}

# The output is written again as jq writes it: indented by two spaces, with a newline at the end.
$digest = 'sha256:' + (Get-FileHash -LiteralPath $outputFile -Algorithm SHA256).Hash.ToLowerInvariant()
$output['crossCutting'] = [Text.Json.Nodes.JsonValue]::Create($true)
$options = [Text.Json.JsonSerializerOptions]::new()
$options.WriteIndented = $true
$options.Encoder = [Text.Encodings.Web.JavaScriptEncoder]::UnsafeRelaxedJsonEscaping
[IO.File]::WriteAllText($outputFile, $output.ToJsonString($options).Replace("`r`n", "`n") + "`n", $utf8)
$comment = @(
  "Keyword override: the ticket names ``$found``, a risk word in ``$wordsName``. The agent's output said ``crossCutting: $was``. The override set it to ``true`` before the schema check ran."
  ''
  "Agent output before the override: $digest"
) -join "`n"
[void](Invoke-Workshop $tracker @('comment', $ticket, 'keyword-override') -InputText "$comment`n")
Write-Line "ticket ${ticket}: keyword override: crossCutting $was -> true (risk word: $found)"
