#Requires -Version 7
# The classification schema check, the PowerShell version of classification-gate.sh. It
# checks a classification agent's output against classification-output.schema.json and
# only then changes the ticket's labels. See workshop/intake/classification/README.md.
#
#   pwsh workshop/intake/classification/checks/classification-gate.ps1 <ticket number> <output file> [--agent <name>]
#
# It runs only on a ticket eligible for classification (see workshop/escalation/eligible.ps1):
# one with ready-for-classification and without escalate to human. On any other ticket,
# such as one on needs-info, it changes nothing and exits 2.
# Valid: ready-for-classification becomes size:<size> and one route label,
#   ready-for-build for a small ticket that is not cross-cutting and whose acceptance
#   criteria are clear, and ready-for-spec for everything else. The output says the
#   criteria are unclear with "acceptanceCriteria": "unclear"; without the field they are
#   clear. The agent's prediction is posted as its comment. Exit 0.
# Malformed, or a route that breaks the routing rule: no state label advances.
#   ready-for-classification is replaced by escalate to human, and a record says what
#   happened, what was tried and the decision needed. Exit 1.
# Every run on a ticket with ready-for-classification leaves a provenance comment.
# Exit 2 is a usage error or a ticket that is not eligible, and changes nothing.
#
# Needs PowerShell 7 only. TRACKER_DIR and TRACKER_NOW pass through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$tracker = Join-Path $PSScriptRoot '../../../tracker/tracker.ps1'
$eligible = Join-Path $PSScriptRoot '../../../escalation/eligible.ps1'
$escalate = Join-Path $PSScriptRoot '../../../escalation/escalate.ps1'
$schemaName = 'workshop/intake/classification/checks/classification-output.schema.json'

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
  Write-ErrorLine 'usage: classification-gate.sh <ticket number> <output file> [--agent <name>]'
  exit 2
}

if ($args.Count -lt 2) { Exit-Usage }
$ticket = [string]$args[0]
$outputFile = [string]$args[1]
$agent = 'classification'
for ($i = 2; $i -lt $args.Count; $i += 2) {
  if ($args[$i] -ne '--agent' -or $i + 1 -ge $args.Count) { Exit-Usage }
  $agent = [string]$args[$i + 1]
}
if ((Invoke-Tracker path $ticket).Code -ne 0) { exit 2 }
# Classification runs only on a ticket that carries ready-for-classification and not
# escalate to human. A ticket on needs-info is not classified.
$check = Invoke-Workshop $eligible @($ticket, 'classification')
if ($check.Code -ne 0) {
  Write-ErrorLine "classification-gate: $($check.Text) Nothing changed."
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

# The text of a field of a valid output, as jq -r prints it, without carriage returns
# or the last newlines.
function Get-Value([string]$Name) {
  $value = (Get-Fields (Read-Output))[$Name]
  if ($null -eq $value) { return 'null' }
  $text = switch ($value.ValueKind) { 'String' { $value.GetString() } 'True' { 'true' } 'False' { 'false' } 'Null' { 'null' } default { $value.GetRawText() } }
  $text.Replace("`r", '').TrimEnd("`n")
}

function Add-Provenance([string]$Result, [string]$Decision, [string]$Predicted, [string]$Rationale) {
  $digest = 'none'
  if (Test-Path -LiteralPath $outputFile -PathType Leaf) {
    $digest = 'sha256:' + (Get-FileHash -LiteralPath $outputFile -Algorithm SHA256).Hash.ToLowerInvariant()
  }
  $after = (Invoke-Tracker labels $ticket).Lines
  $at = if ($env:TRACKER_NOW) { $env:TRACKER_NOW } else { [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture) }
  Add-Comment 'classification-gate' @(
    'Classification provenance.'
    ''
    '```provenance'
    'activity: classification'
    "agent: $agent"
    "schema-check: $Result"
    "decision: $Decision"
    "size: $Predicted"
    "labels-before: $($before -join ', ')"
    "labels-after: $($after -join ', ')"
    "output: $digest"
    "rationale: $($Rationale.Replace("`n", ' '))"
    "at: $at"
    '```'
  )
}

$crossCutting = $before -ccontains 'cross-cutting'

# Returns one line per rule the output breaks. Returns nothing for a valid output.
# The routing rule is checked here too: small work that is not cross-cutting and has
# clear acceptance criteria goes to build, and everything else goes to spec.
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
  $known = @('size', 'route', 'acceptanceCriteria', 'examples', 'rationale')
  foreach ($field in @('size', 'route', 'rationale')) {
    if (-not $fields.Contains($field)) { "$field is missing" }
  }
  $keys = [string[]]@($fields.Keys)
  [Array]::Sort($keys, [StringComparer]::Ordinal)
  foreach ($key in $keys) {
    if ($known -cnotcontains $key) { "$key is not a field of the classification output" }
  }
  if ($fields.Contains('size') -and -not (Test-OneOf $fields['size'] @('small', 'medium', 'large'))) {
    'size must be one of small, medium, large'
  }
  if ($fields.Contains('route') -and -not (Test-OneOf $fields['route'] @('build', 'spec'))) {
    'route must be build or spec'
  }
  if ($fields.Contains('acceptanceCriteria') -and -not (Test-OneOf $fields['acceptanceCriteria'] @('clear', 'unclear'))) {
    'acceptanceCriteria must be clear or unclear'
  }
  if ($fields.Contains('examples')) {
    $examples = $fields['examples']
    if ($examples.ValueKind -ne 'Array' -or @($examples.EnumerateArray() | Where-Object { -not (Test-Text $_) }).Count -gt 0) {
      'examples must be a list of example ids'
    }
  }
  if ($fields.Contains('rationale') -and -not (Test-Text $fields['rationale'])) {
    'rationale must be a non-empty string'
  }
  $toBuild = $fields.Contains('route') -and (Test-OneOf $fields['route'] @('build'))
  $toSpec = $fields.Contains('route') -and (Test-OneOf $fields['route'] @('spec'))
  $size = if ($fields.Contains('size') -and $fields['size'].ValueKind -eq 'String') { $fields['size'].GetString() } else { $null }
  if ($toBuild -and $crossCutting) { 'route must be spec for a cross-cutting ticket' }
  if ($toBuild -and $size -cin 'medium', 'large') { "route must be spec when the size is $size" }
  $unclear = $fields.Contains('acceptanceCriteria') -and (Test-OneOf $fields['acceptanceCriteria'] @('unclear'))
  if ($toBuild -and $unclear) { 'route must be spec when the acceptance criteria are unclear' }
  if ($toSpec -and $size -ceq 'small' -and -not $crossCutting -and -not $unclear) { 'route must be build for a small ticket that is not cross-cutting and has clear acceptance criteria' }
}

$problems = @(Get-Problems | ForEach-Object { $_.Replace("`r", '') -split "`n" })
$kept = @($before | Where-Object { $_ -ne 'ready-for-classification' })

if ($problems.Count -gt 0) {
  $record = (@(
      "What happened: the output of the agent ``$agent`` in ``$outputFile`` failed the schema check."
      ''
    ) + ($problems | ForEach-Object { "- $_" }) + @(
      ''
      "What was tried: the schema check checked the output against ``$schemaName`` and the routing rule. No state label advanced and no size label was set: ``ready-for-classification`` was replaced by ``escalate to human``."
      ''
      'Decision needed: set the size and the route by hand, or run the classification agent again. To run classification again, replace `escalate to human` with `ready-for-classification`.'
    )) -join "`n"
  [void](Invoke-Workshop $escalate @($ticket, 'ready-for-classification', 'classification-gate', '--by', 'the classification schema check') -InputText "$record`n")
  Add-Provenance failed escalated none (($problems -join ';').Replace(';', '; '))
  Write-Line "ticket ${ticket}: ready-for-classification -> escalate to human (schema check failed)"
  foreach ($problem in $problems) { Write-Line "  $problem" }
  exit 1
}

$size = Get-Value size
$route = Get-Value route
$rationale = Get-Value rationale
$fields = Get-Fields (Read-Output)
$examples = if ($fields.Contains('examples') -and $fields['examples'].ValueKind -eq 'Array') {
  (@($fields['examples'].EnumerateArray() | ForEach-Object { $_.GetString() }) -join ', ').Replace("`r", '').TrimEnd("`n")
} else { '' }
$criteria = if ($fields.Contains('acceptanceCriteria')) { Get-Value acceptanceCriteria } else { '' }
$routeLabel = "ready-for-$route"

[void](Invoke-Workshop $tracker (@('set-labels', $ticket, $routeLabel) + $kept + @("size:$size")))
Add-Comment $agent @(
  "Size prediction: $size"
  ''
  "Route: $route"
  ''
  if ($criteria) { "Acceptance criteria: $criteria"; '' }
  "Examples: $(if ($examples) { $examples } else { 'none' })"
  ''
  "Rationale: $rationale"
)
Add-Provenance passed $routeLabel $size $rationale
Write-Line "ticket ${ticket}: ready-for-classification -> $routeLabel (size:$size)"
