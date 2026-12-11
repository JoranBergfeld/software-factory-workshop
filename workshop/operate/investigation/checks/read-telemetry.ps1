#Requires -Version 7
# The telemetry reader. It reads captured telemetry: one folder with alert.json,
# requests.json, exceptions.json and revisions.json. It changes nothing.
# See workshop/operate/investigation/README.md.
#
#   pwsh workshop/operate/investigation/checks/read-telemetry.ps1 <folder> alert
#   pwsh workshop/operate/investigation/checks/read-telemetry.ps1 <folder> requests [--failed] [--endpoint <endpoint>] [--revision <revision>]
#   pwsh workshop/operate/investigation/checks/read-telemetry.ps1 <folder> exceptions [--operation <operation id>] [--revision <revision>]
#   pwsh workshop/operate/investigation/checks/read-telemetry.ps1 <folder> revisions
#
# Prints one line per record, oldest first, with the fields separated by two spaces:
#   requests    timestamp  id  operationId  revision  endpoint  resultCode  durationMs  basketItems
#   exceptions  timestamp  id  operationId  revision  type  method  message
#   revisions   revision  deployedAt  rolloutClosedAt  retiredAt  active|retired
# --failed keeps requests with a status of 500 or more. Exit 2 is a usage error.
#
# The PowerShell version of read-telemetry.sh: same arguments, output and exit codes. Needs no jq.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

function Stop-Usage {
  Get-Content $PSCommandPath | Select-Object -Skip 5 -First 4 | ForEach-Object { Write-ErrorLine ($_ -replace '^# ?', 'usage: ') }
  exit 2
}

# A JSON value as jq's tostring prints it.
function Format-Value($Value) {
  if ($null -eq $Value) { return 'null' }
  if ($Value -is [bool]) { return $Value.ToString().ToLowerInvariant() }
  if ($Value -is [string]) { return $Value }
  if ($Value -is [Management.Automation.PSCustomObject] -or $Value -is [array]) {
    return ConvertTo-Json -InputObject $Value -Compress -Depth 100
  }
  [string]$Value
}

# Reads a JSON array file; sorts it by one field, oldest first, as jq's sort_by does.
function Read-Sorted([string]$Path, [string]$Field) {
  $items = [object[]]@(Get-Content -Raw $Path | ConvertFrom-Json -DateKind String)
  [Linq.Enumerable]::ToArray([Linq.Enumerable]::OrderBy($items, [Func[object, string]] { param($item) [string]$item.$Field }, [StringComparer]::Ordinal))
}

function Get-Field($Item, [string]$Name) {
  if ($Item.PSObject.Properties[$Name]) { $Item.$Name } else { $null }
}

if ($args.Count -lt 2) { Stop-Usage }
$folder = ([string]$args[0]) -replace '/$', ''
$kind = [string]$args[1]
$rest = @($args | Select-Object -Skip 2 | ForEach-Object { [string]$_ })
if (-not (Test-Path -PathType Leaf "$folder/alert.json")) { Write-ErrorLine "read-telemetry: $folder has no alert.json"; exit 2 }

$failed = $false
$endpoint = ''
$revision = ''
$operation = ''
for ($i = 0; $i -lt $rest.Count; $i++) {
  switch -CaseSensitive ($rest[$i]) {
    '--failed' { $failed = $true }
    '--endpoint' { if ($i + 1 -ge $rest.Count) { Stop-Usage }; $endpoint = $rest[++$i] }
    '--revision' { if ($i + 1 -ge $rest.Count) { Stop-Usage }; $revision = $rest[++$i] }
    '--operation' { if ($i + 1 -ge $rest.Count) { Stop-Usage }; $operation = $rest[++$i] }
    default { Stop-Usage }
  }
}

$lines = switch -CaseSensitive ($kind) {
  'alert' {
    $alert = Get-Content -Raw "$folder/alert.json" | ConvertFrom-Json -DateKind String
    foreach ($property in $alert.PSObject.Properties) { "$($property.Name): $(Format-Value $property.Value)" }
  }
  'requests' {
    foreach ($request in Read-Sorted "$folder/requests.json" timestamp) {
      if ($failed -and -not ($request.resultCode -ge 500)) { continue }
      if ($endpoint -and $request.endpoint -cne $endpoint) { continue }
      if ($revision -and $request.revision -cne $revision) { continue }
      $basket = Get-Field $request basketItems
      if ($null -eq $basket -or $basket -eq $false) { $basket = '-' }
      (@($request.timestamp, $request.id, $request.operationId, $request.revision, $request.endpoint,
          $request.resultCode, $request.durationMs, $basket) | ForEach-Object { Format-Value $_ }) -join '  '
    }
  }
  'exceptions' {
    foreach ($exception in Read-Sorted "$folder/exceptions.json" timestamp) {
      if ($operation -and $exception.operationId -cne $operation) { continue }
      if ($revision -and $exception.revision -cne $revision) { continue }
      (@($exception.timestamp, $exception.id, $exception.operationId, $exception.revision, $exception.type,
          $exception.method, $exception.message) | ForEach-Object { Format-Value $_ }) -join '  '
    }
  }
  'revisions' {
    foreach ($item in Read-Sorted "$folder/revisions.json" deployedAt) {
      $closed = Get-Field $item rolloutClosedAt
      $retired = Get-Field $item retiredAt
      $state = if (Get-Field $item active) { 'active' } else { 'retired' }
      (@($item.revision, $item.deployedAt, ($closed ?? '-'), ($retired ?? '-'), $state) | ForEach-Object { Format-Value $_ }) -join '  '
    }
  }
  default { Stop-Usage }
}
foreach ($line in $lines) { Write-Line ($line -replace "`r", '') }
