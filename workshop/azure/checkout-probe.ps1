#Requires -Version 7
# Checkout probe for the Azure environment (workshop/azure/README.md).
#
# Asks the Ordering API on Azure Container Apps to price one basket item through
# POST /api/orders/draft, the same checkout endpoint and request as the local
# Deployment lab (workshop/deploy/deployment/README.md). It asks again until the
# endpoint answers 200 with a priced order, or the timeout runs out.
#
# Usage:
#   pwsh workshop/azure/checkout-probe.ps1 [--revision <name>] [--url <base url>]
#        [--resource-group <name>] [--subscription <id>] [--timeout <seconds>] [--print-url]
#
#   --revision <name>        ask this revision directly, through its own address,
#                            instead of the app's address, which splits traffic
#   --url <base url>         ask this address and look nothing up in Azure
#   --resource-group <name>  default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --subscription <id>      default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --timeout <seconds>      how long to keep asking (default 120)
#   --print-url              print the base address, such as https://<host>, and ask nothing.
#                            The Operate lab's probe takes it as ORDERING_API_URL.
#
# Prints one result line:
#   PASS  the endpoint answered 200 with a priced order. Exit code 0.
#   FAIL  it did not within the timeout. The line shows the last status and body. Exit code 1.
#   NO ADDRESS  the app or revision has no address in Azure. Exit code 2.
# A usage error exits 64.
#
# The PowerShell version of checkout-probe.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

$app = 'ordering-api'
$resourceGroup = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$subscription = [string]$env:AZURE_SUBSCRIPTION_ID
$revision = ''
$baseUrl = ''
$timeout = '120'
$printUrl = $false

function Stop-Usage {
  Write-ErrorLine 'usage: workshop/azure/checkout-probe.ps1 [--revision <name>] [--url <base url>] [--resource-group <name>] [--subscription <id>] [--timeout <seconds>] [--print-url]'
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
if ($timeout -notmatch '^[0-9]+$') { Stop-Usage }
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
$draftUrl = "$baseUrl/api/orders/draft?api-version=1.0"

# One basket item. The draft endpoint prices it and stores nothing.
$draftRequest = '{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'

$clock = [Diagnostics.Stopwatch]::StartNew()
while ($true) {
  # The body, then the status code on a line of its own.
  $curlArguments = @('--silent', '--max-time', '15', '--write-out', '\n%{http_code}', '-X', 'POST',
    '-H', 'Content-Type: application/json', '--data', $draftRequest, $draftUrl)
  $answer = @(curl @curlArguments | ForEach-Object { $_ -replace "`r$", '' })
  $status = if ($answer.Count -gt 0) { $answer[-1] } else { '' }
  $body = if ($answer.Count -gt 1) { $answer[0..($answer.Count - 2)] -join "`n" } else { '' }
  if ($status -eq '200' -and $body.Contains('"total":10')) {
    Write-Line "PASS: $draftUrl answered 200: $body"
    exit 0
  }
  if ([Math]::Floor($clock.Elapsed.TotalSeconds) -ge $timeout) {
    Write-Line "FAIL: $draftUrl answered $status within $timeout s, with no priced order: $body"
    exit 1
  }
  Start-Sleep -Seconds 2
}
