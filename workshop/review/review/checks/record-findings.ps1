#Requires -Version 7
# The findings check. It checks the review agent's output against
# review-findings.schema.json and only then records the findings on the ticket, where
# the merge gate reads them. See workshop/review/review/README.md.
# The PowerShell version of record-findings.sh. It reads JSON with ConvertFrom-Json and
# needs no jq.
#
#   pwsh workshop/review/review/checks/record-findings.ps1 <ticket number> <output file> [--agent <name>]
#
# Valid: adds a comment from review-findings with a fenced findings block for the
#   candidate's current revision, and the findings under it. No label changes: the
#   merge gate decides. Exit 0.
# Malformed: no findings are recorded. ready-for-review is replaced by escalate to
#   human, and a record says what happened, what was tried and the decision needed.
#   Exit 1.
# Exit 2 is a usage error, a ticket that is not eligible for review (see
# workshop/escalation/eligible.sh) or a ticket with no candidate, and changes nothing.
#
# REVIEW_REPO and REVIEW_TARGET pass through to workshop/review/candidate.ps1.
# TRACKER_DIR and TRACKER_NOW pass through to the tracker.

. (Join-Path $PSScriptRoot ../../common.ps1)
$tracker = Join-Path $PSScriptRoot ../../../tracker/tracker.ps1
$schemaName = 'workshop/review/review/checks/review-findings.schema.json'

function Exit-Usage {
  Write-ErrorLine 'usage: record-findings.sh <ticket number> <output file> [--agent <name>]'
  exit 2
}

if ($args.Count -lt 2) { Exit-Usage }
$ticket = [string]$args[0]
$outputFile = [string]$args[1]
$agent = 'candidate-review'
for ($i = 2; $i -lt $args.Count) {
  if ($args[$i] -eq '--agent' -and $i + 1 -lt $args.Count -and [string]$args[$i + 1] -ne '') { $agent = [string]$args[$i + 1]; $i += 2 }
  else { Exit-Usage }
}
if ((Invoke-Workshop $tracker @('path', $ticket) -Silent).Code -ne 0) { exit 2 }
$eligible = Invoke-Workshop (Join-Path $PSScriptRoot ../../../escalation/eligible.ps1) @($ticket, 'review') -Capture
if ($eligible.Code -ne 0) { Write-ErrorLine "record-findings: $(Get-Trimmed $eligible.Output)"; exit 2 }
$shown = Invoke-Workshop (Join-Path $PSScriptRoot ../../candidate.ps1) @('show', $ticket) -Capture
if ($shown.Code -ne 0) { exit 2 }
$shownLines = @(Get-Lines $shown.Output)
$branch = Get-Field $shownLines branch
$revision = Get-Field $shownLines revision
$short = Get-Short $revision

$before = @(Get-Lines (Invoke-Workshop $tracker @('labels', $ticket) -Capture).Output)
$kept = @($before | Where-Object { $_ -ne 'ready-for-review' })

function Test-Text($Value) { $Value -is [string] -and $Value.Length -gt 0 }
function Test-Object($Value) { $Value -is [Collections.IDictionary] }
function Test-Number($Value) {
  $Value -is [int] -or $Value -is [long] -or $Value -is [double] -or $Value -is [decimal] -or $Value -is [Numerics.BigInteger]
}
# Keys in the order jq's keys gives them: sorted by code point.
function Get-SortedKeys($Object) {
  $keys = [string[]]@($Object.Keys)
  [Array]::Sort($keys, [StringComparer]::Ordinal)
  , $keys
}

# One line per rule the output breaks, in the order the bash version prints them.
# Nothing for a valid output. Sets $script:review to the output read.
function Get-Problems {
  if (-not (Test-Path -LiteralPath $outputFile -PathType Leaf)) {
    return "the output file $outputFile does not exist"
  }
  $text = [IO.File]::ReadAllText($outputFile)
  $invalid = 'the output is not valid JSON: the findings check expects exactly one JSON object'
  if ($text.Trim() -eq '') { return $invalid }
  try { $value = ConvertFrom-JsonText $text } catch { return $invalid }
  $script:review = $value
  if (-not (Test-Object $value)) { return 'the output is not a JSON object' }
  foreach ($field in 'summary', 'findings') { if (-not $value.Contains($field)) { "$field is missing" } }
  foreach ($key in (Get-SortedKeys $value)) { if ($key -cnotin 'summary', 'findings') { "$key is not a field of the review findings" } }
  if ($value.Contains('summary') -and -not (Test-Text $value['summary'])) { 'summary must be a non-empty string' }
  if ($value.Contains('findings') -and $value['findings'] -isnot [array]) { 'findings must be a list' }
  if ($value.Contains('findings') -and $value['findings'] -is [array]) {
    $index = 0
    foreach ($finding in $value['findings']) {
      $index++
      $at = "finding $index"
      if (-not (Test-Object $finding)) { "$at is not a JSON object"; continue }
      foreach ($field in 'dimension', 'blocking', 'file', 'message') { if (-not $finding.Contains($field)) { "${at}: $field is missing" } }
      foreach ($key in (Get-SortedKeys $finding)) {
        if ($key -cnotin 'dimension', 'blocking', 'file', 'line', 'message') { "${at}: $key is not a field of a finding" }
      }
      if ($finding.Contains('dimension') -and -not ($finding['dimension'] -is [string] -and $finding['dimension'] -cin 'quality', 'security')) {
        "${at}: dimension must be quality or security"
      }
      if ($finding.Contains('blocking') -and $finding['blocking'] -isnot [bool]) { "${at}: blocking must be true or false" }
      if ($finding.Contains('file') -and -not (Test-Text $finding['file'])) { "${at}: file must be a non-empty string" }
      if ($finding.Contains('line')) {
        $line = $finding['line']
        if (-not (Test-Number $line) -or [Math]::Floor([double]$line) -ne [double]$line -or $line -lt 1) { "${at}: line must be a whole number of 1 or more" }
      }
      if ($finding.Contains('message') -and -not (Test-Text $finding['message'])) { "${at}: message must be a non-empty string" }
    }
  }
}

$digest = if (Test-Path -LiteralPath $outputFile -PathType Leaf) { Get-FileDigest $outputFile } else { 'none' }
$now = Get-Now
$script:review = $null
$problems = @(Get-Problems | ForEach-Object { $_.Replace("`r", '') })

if ($problems.Count -gt 0) {
  $null = Invoke-Workshop $tracker (@('set-labels', $ticket, 'escalate to human') + $kept)
  $lines = @(
    'Escalated to a human by the findings check.'
    ''
    "What happened: the output of the review agent ``$agent`` in ``$outputFile``, for ``$branch`` at ``$short``, does not match the findings schema. The merge gate did not read it."
    ''
    $problems | ForEach-Object { "- $_" }
    ''
    "What was tried: the findings check checked the output against ``$schemaName`` and recorded no findings. No state label advanced: ``ready-for-review`` was replaced by ``escalate to human``."
    ''
    "Decision needed: review ``$branch`` yourself, or fix the agent and run it again. To run Review again, replace ``escalate to human`` with ``ready-for-review``."
    ''
    '```provenance'
    'activity: review'
    'decision: escalated'
    "agent: $agent"
    'findings-schema: failed'
    "candidate: $branch"
    "revision: $revision"
    "output: $digest"
    "labels-before: $(Join-Labels $before)"
    "labels-after: $(Join-Labels (@('escalate to human') + $kept))"
    "at: $now"
    '```'
  )
  $null = Invoke-Workshop $tracker @('comment', $ticket, 'review-findings') -InputText (($lines -join "`n") + "`n")
  Write-Line "ticket ${ticket}: ready-for-review -> escalate to human (the review findings do not match the schema)"
  foreach ($problem in $problems) { Write-Line "  $problem" }
  exit 1
}

$findings = @($review['findings'])
$total = $findings.Count
$blocking = @($findings | Where-Object { $_['blocking'] }).Count
$lines = [Collections.Generic.List[string]]::new()
$lines.AddRange([string[]]@(
    "Review findings for ``$branch`` at ``$short``, from the agent ``$agent``."
    ''
    '```findings'
    "candidate: $branch"
    "revision: $revision"
    "agent: $agent"
    "output: $digest"
    "findings: $total"
    "blocking: $blocking"
    "at: $now"
    '```'
    ''
  ))
$lines.AddRange([string[]]@(Get-Lines ($review['summary'] + "`n")))
if ($total -gt 0) {
  $lines.Add('')
  foreach ($finding in $findings) {
    $kind = if ($finding['blocking']) { 'Blocking' } else { 'Not blocking' }
    $where = if ($finding.Contains('line')) { " line $($finding['line'])" } else { '' }
    $lines.Add(("- ${kind}, $($finding['dimension']): ``$($finding['file'])``${where}: $($finding['message'].Replace("`n", ' '))").Replace("`r", ''))
  }
}
$null = Invoke-Workshop $tracker @('comment', $ticket, 'review-findings') -InputText (($lines -join "`n") + "`n")
Write-Line "ticket $ticket, $branch at ${short}: $total findings recorded, $blocking blocking"
