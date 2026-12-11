#Requires -Version 7
# Says whether an optional lane is on in workshop/config.yml, or in the file WORKSHOP_CONFIG
# names. The PowerShell version of lane-on.sh. The lane checks in checks/ run it first
# and skip when their lane is off.
#
#   pwsh workshop/preflight/lane-on.ps1 <azure|playwright-mcp|hosted-review>
#
# Exits 0 when the lane is on, and 1 when it is off or the file does not exist.

if ($args.Count -lt 1 -or -not $args[0]) {
  [Console]::Error.Write("usage: lane-on.ps1 <lane>`n")
  exit 1
}
$lane = $args[0]
$config = $env:WORKSHOP_CONFIG
if (-not $config) { $config = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../config.yml')) }
if (-not (Test-Path -LiteralPath $config -PathType Leaf)) { exit 1 }

# A line that starts at the left margin opens a section. The lane is on when the
# lanes: section has the line "<lane>: true".
$inside = $false
$on = $false
foreach ($line in [IO.File]::ReadAllLines($config)) {
  $line = $line.Replace("`r", '')
  if ($line -cmatch '^[^ #]') {
    $inside = $line -cmatch '^lanes:'
    continue
  }
  $fields = -split $line
  if ($inside -and $fields.Count -ge 2 -and $fields[0] -ceq "${lane}:" -and $fields[1] -ceq 'true') { $on = $true }
}
if ($on) { exit 0 } else { exit 1 }
