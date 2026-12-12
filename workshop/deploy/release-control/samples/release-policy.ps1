#Requires -Version 7
# Sample release policy for the Azure walkthrough (workshop/deploy/release-control/README.md).
#
# Reads the health evidence for one revision, in the format that
# workshop/deploy/rollout-verification/README.md describes, and says whether the
# revision's exposure widens, holds or rolls back. It changes nothing in Azure.
# The same evidence always gives the same decision.
#
# Usage:
#   pwsh workshop/deploy/release-control/samples/release-policy.ps1 --revision <name>
#        [--min-probes <n>] [--min-requests <n>] [--max-5xx-percent <n>] <evidence file>
#
#   --revision <name>        the revision the decision is for. Evidence collected
#                            for another revision is rejected.
#   --min-probes <n>         fewer probe runs than this is inconclusive (default 10)
#   --min-requests <n>       fewer requests in Azure Monitor than this is inconclusive (default 10)
#   --max-5xx-percent <n>    a larger share of 5xx responses rolls back (default 1)
#
# Prints one result line:
#   WIDEN      every probe passed and the 5xx share is within the limit. Exit code 0.
#   HOLD       the evidence is missing, inconclusive or for another revision. Exit code 1.
#   ROLL BACK  a probe failed or the 5xx share is over the limit. Exit code 2.
# A usage error exits 64.
#
# The PowerShell version of release-policy.sh: same arguments, output and exit codes.
# It reads JSON with ConvertFrom-Json and needs no jq.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

$revision = ''
$evidence = ''
$minProbes = '10'
$minRequests = '10'
$max5xxPercent = '1'

function Show-Usage {
  Write-ErrorLine 'usage: pwsh workshop/deploy/release-control/samples/release-policy.ps1 --revision <name> [--min-probes <n>] [--min-requests <n>] [--max-5xx-percent <n>] <evidence file>'
  exit 64
}

function Read-Number([string[]]$Rest) {
  if ($Rest.Count -lt 2) { Show-Usage }
  if ($Rest[1] -notmatch '^[0-9]+$') { Show-Usage }
  $Rest[1]
}

$rest = @($args | ForEach-Object { [string]$_ })
while ($rest.Count -gt 0) {
  switch -CaseSensitive ($rest[0]) {
    '--revision' { if ($rest.Count -lt 2) { Show-Usage }; $revision = $rest[1]; $rest = @($rest | Select-Object -Skip 2); break }
    '--min-probes' { $minProbes = Read-Number $rest; $rest = @($rest | Select-Object -Skip 2); break }
    '--min-requests' { $minRequests = Read-Number $rest; $rest = @($rest | Select-Object -Skip 2); break }
    '--max-5xx-percent' { $max5xxPercent = Read-Number $rest; $rest = @($rest | Select-Object -Skip 2); break }
    default {
      if ($rest[0].StartsWith('-')) { Show-Usage }
      if ($evidence) { Show-Usage }
      $evidence = $rest[0]
      $rest = @($rest | Select-Object -Skip 1)
    }
  }
}
if (-not $revision -or -not $evidence) { Show-Usage }

function Stop-Hold([string]$Reason) {
  Write-Line "HOLD: ${revision}: $Reason"
  exit 1
}

if (-not (Test-Path -PathType Leaf -LiteralPath $evidence)) { Stop-Hold "no evidence: $evidence does not exist" }
$data = $null
try {
  $text = [IO.File]::ReadAllText((Resolve-Path -LiteralPath $evidence).ProviderPath)
  $data = $text | ConvertFrom-Json -AsHashtable -DateKind String -Depth 100
} catch {
  $data = $null
}
if ($data -isnot [Collections.IDictionary]) { Stop-Hold "the evidence in $evidence is not JSON" }

$collectedFor = if ($null -eq $data['revision'] -or $data['revision'] -eq $false) { '' } else { "$($data['revision'])" }
if ($collectedFor -cne $revision) {
  Stop-Hold "evidence rejected: it was collected for $(if ($collectedFor) { $collectedFor } else { 'no revision' })"
}

# Each value is a whole number, or empty when the evidence lacks it.
function Get-WholeNumber($Parent, [string]$Key) {
  if ($Parent -isnot [Collections.IDictionary]) { return '' }
  $value = $Parent[$Key]
  if ($value -isnot [int] -and $value -isnot [long] -and $value -isnot [double] -and $value -isnot [decimal] -and $value -isnot [bigint]) { return '' }
  $number = [decimal]$value
  if ($number -lt 0 -or [decimal]::Floor($number) -ne $number) { return '' }
  "$number"
}
$runs = Get-WholeNumber $data['probe'] 'runs'
$passed = Get-WholeNumber $data['probe'] 'passed'
$total = Get-WholeNumber $data['requests'] 'total'
$errors = Get-WholeNumber $data['requests'] '5xx'

if (-not $runs -or -not $passed) { Stop-Hold 'no probe result in the evidence' }
if ([decimal]$passed -gt [decimal]$runs) { Stop-Hold "the probe result says $passed of $runs passed" }
$summary = "$passed of $runs probes passed"

# A failed probe is direct evidence against the revision, whatever Azure Monitor counted.
if ([decimal]$passed -lt [decimal]$runs) {
  if ($total -and $errors) { $summary = "$summary, $errors of $total requests 5xx" }
  Write-Line "ROLL BACK: ${revision}: $summary"
  exit 2
}

if ([decimal]$runs -lt [decimal]$minProbes) { Stop-Hold "$summary; $runs probes, fewer than $minProbes" }
# No request count yet. The canary waits. A static preview is gated by the smoke job, not by this count.
if ([string]::IsNullOrEmpty([string]$total) -or [string]::IsNullOrEmpty([string]$errors)) {
  Stop-Hold "$summary; no request count from Azure Monitor"
}
if ([decimal]$errors -gt [decimal]$total) { Stop-Hold "$summary; Azure Monitor counted $errors 5xx in $total requests" }
$summary = "$summary, $errors of $total requests 5xx"
if ([decimal]$total -lt [decimal]$minRequests) { Stop-Hold "$summary; $total requests, fewer than $minRequests" }

if ([decimal]$errors * 100 -gt [decimal]$total * [decimal]$max5xxPercent) {
  Write-Line "ROLL BACK: ${revision}: $summary"
  exit 2
}
Write-Line "WIDEN: ${revision}: $summary"
