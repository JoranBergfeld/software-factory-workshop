#Requires -Version 7
# The probe of the demonstration's change, for the rollout of the Catalog API in the
# instructor demonstration (workshop/demo/README.md). The PowerShell version of
# catalog-probe.sh: same arguments, output and exit codes. It reads JSON with
# ConvertFrom-Json and does not need jq.
#
# Usage:
#   pwsh workshop/demo/catalog-probe.ps1 [--revision <name>] [--url <base url>]
#        [--resource-group <name>] [--subscription <id>] [--timeout <seconds>] [--print-url]
#
# Prints one result line:
#   PASS        200 with items in ascending price. Exit code 0.
#   FAIL        not within the timeout. The line shows the last status and body. Exit code 1.
#   NO ADDRESS  the app or revision has no address in Azure. Exit code 2.
# A usage error exits 64.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

$app = 'catalog-api'
$resourceGroup = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$subscription = [string]$env:AZURE_SUBSCRIPTION_ID
$revision = ''
$baseUrl = ''
$timeout = '120'
$printUrl = $false

function Stop-Usage {
  Write-ErrorLine 'usage: workshop/demo/catalog-probe.ps1 [--revision <name>] [--url <base url>] [--resource-group <name>] [--subscription <id>] [--timeout <seconds>] [--print-url]'
  exit 64
}

$arguments = @($args | ForEach-Object { [string]$_ })
for ($i = 0; $i -lt $arguments.Count; $i++) {
  $flag = $arguments[$i]
  if ($flag -ceq '--print-url') { $printUrl = $true; continue }
  if ($flag -cnotin '--revision', '--url', '--resource-group', '--subscription', '--timeout') { Stop-Usage }
  if ($i + 1 -ge $arguments.Count) { Stop-Usage }
  $value = $arguments[++$i]
  switch -CaseSensitive ($flag) {
    '--revision' { $revision = $value }
    '--url' { $baseUrl = $value -replace '/$', '' }
    '--resource-group' { $resourceGroup = $value }
    '--subscription' { $subscription = $value }
    '--timeout' { $timeout = $value }
  }
}
if ($timeout -notmatch '\A[0-9]+\z') { Stop-Usage }
$timeout = [int]$timeout

$azScope = @('--resource-group', $resourceGroup)
if ($subscription) { $azScope += @('--subscription', $subscription) }

if (-not $baseUrl) {
  if ($revision) {
    $fqdn = az containerapp revision show --name $app --revision $revision @azScope --query properties.fqdn --output tsv
  } else {
    $fqdn = az containerapp show --name $app @azScope --query properties.configuration.ingress.fqdn --output tsv
  }
  $fqdn = (@($fqdn) -join "`n") -replace "`r", ''
  if (-not $fqdn) {
    $which = if ($revision) { " revision $revision" } else { '' }
    Write-Line "NO ADDRESS: $app$which in $resourceGroup has no address. Is its ingress external?"
    exit 2
  }
  $baseUrl = "https://$fqdn"
}
if ($printUrl) {
  Write-Line $baseUrl
  exit 0
}
$url = "$baseUrl/api/catalog/items?api-version=2.0&sort=price-asc&pageSize=10"

# The prices of the items in the body, in their order, or $null when the body is not
# the catalog's answer.
function Get-Prices([string]$Body) {
  try { $data = ConvertFrom-Json -InputObject $Body -AsHashtable -ErrorAction Stop } catch { return $null }
  if ($data -isnot [Collections.IDictionary] -or $data['data'] -isnot [Collections.IList]) { return $null }
  , @($data['data'] | ForEach-Object { if ($_ -is [Collections.IDictionary]) { $_['price'] } else { $null } })
}

function Test-Ascending($Prices) {
  if ($null -eq $Prices -or $Prices.Count -lt 2) { return $false }
  foreach ($price in $Prices) { if ($price -isnot [ValueType] -or $price -is [bool]) { return $false } }
  for ($i = 1; $i -lt $Prices.Count; $i++) { if ([double]$Prices[$i] -lt [double]$Prices[$i - 1]) { return $false } }
  $true
}

$clock = [Diagnostics.Stopwatch]::StartNew()
while ($true) {
  # The body, then the status code on a line of its own.
  $answer = @(curl --silent --max-time 15 --write-out '\n%{http_code}' $url | ForEach-Object { $_ -replace "`r$", '' })
  $status = if ($answer.Count -gt 0) { $answer[-1] } else { '' }
  $body = if ($answer.Count -gt 1) { $answer[0..($answer.Count - 2)] -join "`n" } else { '' }
  $prices = Get-Prices $body
  if ($status -eq '200' -and (Test-Ascending $prices)) {
    $shown = ($prices | ForEach-Object { ([IFormattable]$_).ToString($null, [cultureinfo]::InvariantCulture) }) -join ', '
    Write-Line "PASS: $url answered 200 with prices $shown"
    exit 0
  }
  if ([Math]::Floor($clock.Elapsed.TotalSeconds) -ge $timeout) {
    $start = $body.Substring(0, [Math]::Min(300, $body.Length))
    Write-Line "FAIL: $url answered $status within $timeout s, without items in ascending price: $start"
    exit 1
  }
  Start-Sleep -Seconds 2
}
