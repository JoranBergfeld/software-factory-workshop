#Requires -Version 7
# Prints a lane's retry or round limit from limits.yml. The PowerShell version of limit.sh.
# See workshop/escalation/README.md.
#
#   pwsh workshop/escalation/limit.ps1 <lane>
#
# Exit 0 with the limit on stdout. Exit 2 when the lane has no entry or its entry
# is not a whole number. LIMITS_FILE overrides the limits file.

$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8

function Stop-Limit([string]$Message) {
  [Console]::Error.Write("$Message`n")
  exit 2
}

$limits = $env:LIMITS_FILE
if ([string]::IsNullOrEmpty($limits)) { $limits = Join-Path $PSScriptRoot 'limits.yml' }

if ($args.Count -ne 1) { Stop-Limit 'usage: limit.ps1 <lane>' }
$lane = [string]$args[0]
if (-not (Test-Path -LiteralPath $limits -PathType Leaf)) { Stop-Limit "limit.ps1: no limits file at $limits" }

# The entry is "<lane>: <number>", and may end in a comment.
$value = ''
foreach ($line in ([System.IO.File]::ReadAllText($limits, $utf8) -replace "`r", '') -split "`n") {
  if ($line.StartsWith("${lane}:", [StringComparison]::Ordinal)) {
    $value = $line.Substring($lane.Length + 1) -replace '#.*', '' -replace '\s', ''
    break
  }
}

if ($value -eq '') { Stop-Limit "limit.ps1: no limit for the lane '$lane' in $limits" }
if ($value -notmatch '^[0-9]+$') { Stop-Limit "limit.ps1: the limit for '$lane' is '$value', not a whole number" }
[Console]::Out.Write("$value`n")
