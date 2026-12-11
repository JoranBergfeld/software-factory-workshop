#Requires -Version 7
# The triage schema check, the PowerShell version of triage-gate.sh. It checks a triage
# agent's output against triage-output.schema.json and only then changes the ticket's labels.
# See workshop/intake/triage/README.md.
#
#   pwsh workshop/intake/triage/checks/triage-gate.ps1 <ticket number> <output file> [--agent <name>]
#
# Valid and clear: needs-triage becomes ready-for-classification, and type:<type>
#   (and cross-cutting, when it is) are added. Exit 0.
# Valid and unclear: needs-triage becomes needs-info, and the agent's question is
#   posted for the reporter. Exit 0.
# Malformed: no state label advances. needs-triage is replaced by escalate to human,
#   and a record says what happened, what was tried and the decision needed. Exit 1.
# Every run leaves a provenance comment. Exit 2 is a usage error, or a ticket that is
# not eligible for triage (see workshop/escalation/eligible.ps1), and changes nothing.
#
# Needs PowerShell 7 only. TRACKER_DIR and TRACKER_NOW pass through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$tracker = Join-Path $PSScriptRoot '../../../tracker/tracker.ps1'
$eligible = Join-Path $PSScriptRoot '../../../escalation/eligible.ps1'
$escalate = Join-Path $PSScriptRoot '../../../escalation/escalate.ps1'
$schemaName = 'workshop/intake/triage/checks/triage-output.schema.json'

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

function Invoke-Tracker { Invoke-Workshop $tracker ([string[]]$args) }
function Add-Comment([string]$Author, [string[]]$Lines) {
  [void](Invoke-Workshop $tracker @('comment', $ticket, $Author) -InputText (($Lines -join "`n") + "`n"))
}

function Exit-Usage {
  Write-ErrorLine 'usage: triage-gate.sh <ticket number> <output file> [--agent <name>]'
  exit 2
}

if ($args.Count -lt 2) { Exit-Usage }
$ticket = [string]$args[0]
$outputFile = [string]$args[1]
$agent = 'triage'
for ($i = 2; $i -lt $args.Count; $i += 2) {
  if ($args[$i] -ne '--agent' -or $i + 1 -ge $args.Count) { Exit-Usage }
  $agent = [string]$args[$i + 1]
}
if ((Invoke-Tracker path $ticket).Code -ne 0) { exit 2 }
# Triage runs only on a ticket that carries needs-triage and not escalate to human.
$check = Invoke-Workshop $eligible @($ticket, 'triage')
if ($check.Code -ne 0) {
  Write-ErrorLine "triage-gate: $($check.Text)"
  exit 2
}

$before = (Invoke-Tracker labels $ticket).Lines

# The output as a JSON element, or $null when the file is not exactly one JSON value.
function Read-Output {
  try { [Text.Json.JsonDocument]::Parse([IO.File]::ReadAllText($outputFile)).RootElement } catch { $null }
}

# The fields of a JSON object by name. A name given twice keeps its last value, as in jq.
function Get-Fields($Element) {
  $fields = [ordered]@{}
  foreach ($property in $Element.EnumerateObject()) { $fields[$property.Name] = $property.Value }
  $fields
}

function Test-Text($Value) { $Value.ValueKind -eq 'String' -and $Value.GetString().Length -gt 0 }
function Test-OneOf($Value, [string[]]$Allowed) { $Value.ValueKind -eq 'String' -and $Allowed -ccontains $Value.GetString() }

# Returns one line per rule the output breaks. Returns nothing for a valid output.
function Get-Problems {
  if (-not (Test-Path -LiteralPath $outputFile -PathType Leaf)) {
    return "the output file $outputFile does not exist"
  }
  $root = Read-Output
  if ($null -eq $root) {
    return 'the output is not valid JSON: the schema check expects exactly one JSON object'
  }
  if ($root.ValueKind -ne 'Object') { return 'the output is not a JSON object' }
  $fields = Get-Fields $root
  $known = @('type', 'clarity', 'crossCutting', 'question', 'rationale')
  foreach ($field in @('type', 'clarity', 'crossCutting', 'rationale')) {
    if (-not $fields.Contains($field)) { "$field is missing" }
  }
  $keys = [string[]]@($fields.Keys)
  [Array]::Sort($keys, [StringComparer]::Ordinal)
  foreach ($key in $keys) {
    if ($known -cnotcontains $key) { "$key is not a field of the triage output" }
  }
  if ($fields.Contains('type') -and -not (Test-OneOf $fields['type'] @('bug', 'feature', 'chore'))) {
    'type must be one of bug, feature, chore'
  }
  if ($fields.Contains('clarity') -and -not (Test-OneOf $fields['clarity'] @('clear', 'needs-info'))) {
    'clarity must be clear or needs-info'
  }
  if ($fields.Contains('crossCutting') -and $fields['crossCutting'].ValueKind -notin 'True', 'False') {
    'crossCutting must be true or false'
  }
  if ($fields.Contains('rationale') -and -not (Test-Text $fields['rationale'])) {
    'rationale must be a non-empty string'
  }
  if ($fields.Contains('question') -and -not (Test-Text $fields['question'])) {
    'question must be a non-empty string'
  }
  if ($fields.Contains('clarity') -and (Test-OneOf $fields['clarity'] @('needs-info')) -and -not $fields.Contains('question')) {
    'question is required when clarity is needs-info'
  }
}

# The text of a field of a valid output, as jq -r prints it, without carriage returns
# or the last newlines.
function Get-Value([string]$Name) {
  $value = (Get-Fields (Read-Output))[$Name]
  $text = switch ($value.ValueKind) { 'String' { $value.GetString() } 'True' { 'true' } 'False' { 'false' } default { $value.GetRawText() } }
  $text.Replace("`r", '').TrimEnd("`n")
}

function Add-Provenance([string]$Result, [string]$Decision, [string]$Rationale) {
  $digest = 'none'
  if (Test-Path -LiteralPath $outputFile -PathType Leaf) {
    $digest = 'sha256:' + (Get-FileHash -LiteralPath $outputFile -Algorithm SHA256).Hash.ToLowerInvariant()
  }
  $after = (Invoke-Tracker labels $ticket).Lines
  $at = if ($env:TRACKER_NOW) { $env:TRACKER_NOW } else { [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture) }
  Add-Comment 'triage-gate' @(
    'Triage provenance.'
    ''
    '```provenance'
    'activity: triage'
    "agent: $agent"
    "schema-check: $Result"
    "decision: $Decision"
    "labels-before: $($before -join ', ')"
    "labels-after: $($after -join ', ')"
    "output: $digest"
    "rationale: $($Rationale.Replace("`n", ' '))"
    "at: $at"
    '```'
  )
}

$problems = @(Get-Problems | ForEach-Object { $_.Replace("`r", '') -split "`n" })
$kept = @($before | Where-Object { $_ -ne 'needs-triage' })

if ($problems.Count -gt 0) {
  $record = (@(
      "What happened: the output of the agent ``$agent`` in ``$outputFile`` failed the schema check."
      ''
    ) + ($problems | ForEach-Object { "- $_" }) + @(
      ''
      "What was tried: the schema check checked the output against ``$schemaName``. No state label advanced: ``needs-triage`` was replaced by ``escalate to human``."
      ''
      'Decision needed: set the type, whether the ticket is clear and whether it is cross-cutting by hand, or run the triage agent again. To run triage again, replace `escalate to human` with `needs-triage`.'
    )) -join "`n"
  [void](Invoke-Workshop $escalate @($ticket, 'needs-triage', 'triage-gate', '--by', 'the triage schema check') -InputText "$record`n")
  Add-Provenance failed escalated (($problems -join ';').Replace(';', '; '))
  Write-Line "ticket ${ticket}: needs-triage -> escalate to human (schema check failed)"
  foreach ($problem in $problems) { Write-Line "  $problem" }
  exit 1
}

$type = Get-Value type
$clarity = Get-Value clarity
$crossCutting = Get-Value crossCutting
$rationale = Get-Value rationale

if ($clarity -eq 'needs-info') {
  [void](Invoke-Workshop $tracker (@('set-labels', $ticket, 'needs-info') + $kept))
  Add-Comment $agent @('Question for the reporter:', '', (Get-Value question))
  Add-Provenance passed needs-info $rationale
  Write-Line "ticket ${ticket}: needs-triage -> needs-info"
  exit 0
}

$added = @("type:$type")
if ($crossCutting -eq 'true') { $added += 'cross-cutting' }
[void](Invoke-Workshop $tracker (@('set-labels', $ticket, 'ready-for-classification') + $kept + $added))
Add-Provenance passed ready-for-classification $rationale
Write-Line "ticket ${ticket}: needs-triage -> ready-for-classification ($($added -join ', '))"
