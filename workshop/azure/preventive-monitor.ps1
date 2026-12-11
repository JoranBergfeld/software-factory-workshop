#Requires -Version 7
# The preventive monitor of the Azure walkthrough in workshop/operate/README.md (section
# Optional). The prevention ticket's criterion is that the checkout probe,
# workshop/operate/mitigation/checks/checkout-probe.sh, passes against every revision that
# takes traffic. This monitor sends that probe's request, a basket of two products, to
# ordering-api every five minutes from five locations, and alerts when it fails.
#
# Usage:
#   pwsh workshop/azure/preventive-monitor.ps1 [--resource-group <name>] [--subscription <id>]
#   pwsh workshop/azure/preventive-monitor.ps1 --status [--resource-group <name>] [--subscription <id>]
#
# Creates, or updates when it exists, in the resource group of provision.ps1:
#   checkout-probe         an Application Insights standard availability test
#   checkout-probe-failed  a metric alert on its availability, sent to the action group ag-checkout
# --status prints the test's results of the last hour, newest first:
#   timestamp  location  passed|failed  message
#
# Prints one result line:
#   MONITOR      the test and its alert are in place. Exit code 0.
#   NOT CREATED  a command failed. The line names it. Exit code 3.
# A usage error exits 64. teardown.ps1 removes both with the resource group.
#
# The PowerShell version of preventive-monitor.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

Set-Location (Join-Path $PSScriptRoot ../..)
[Environment]::CurrentDirectory = (Get-Location).Path
$app = 'ordering-api'
$insights = 'appi-eshop'
$actionGroup = 'ag-checkout'
$testName = 'checkout-probe'
$alertName = 'checkout-probe-failed'
$probe = 'workshop/operate/mitigation/checks/checkout-probe.sh'
# Geographic locations the test runs from, all in Europe.
$locations = @('emea-nl-ams-azr', 'emea-gb-db3-azr', 'emea-fr-pra-edge', 'emea-ru-msa-edge', 'emea-se-sto-edge')

$resourceGroup = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$subscription = [string]$env:AZURE_SUBSCRIPTION_ID
$status = $false

function Stop-Usage {
  Write-ErrorLine 'usage: workshop/azure/preventive-monitor.ps1 [--status] [--resource-group <name>] [--subscription <id>]'
  exit 64
}

$arguments = @($args | ForEach-Object { [string]$_ })
for ($i = 0; $i -lt $arguments.Count; $i++) {
  $flag = $arguments[$i]
  if ($flag -ceq '--status') { $status = $true; continue }
  if ($flag -cnotin '--resource-group', '--subscription') { Stop-Usage }
  if ($i + 1 -ge $arguments.Count) { Stop-Usage }
  $value = $arguments[++$i]
  if ($flag -ceq '--resource-group') { $resourceGroup = $value } else { $subscription = $value }
}

$env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL = 'yes_without_prompt'
$scope = @('--resource-group', $resourceGroup)
if ($subscription) { $scope += @('--subscription', $subscription) }

# The Azure CLI on Windows ends its lines with a carriage return.
function Get-AzValue {
  $out = az @args --output tsv
  (@($out) -join "`n") -replace "`r", ''
}

if ($status) {
  $query = "availabilityResults | where name == '$testName' | project timestamp, location, success, message | order by timestamp desc"
  $json = (@(az monitor app-insights query --app $insights @scope --offset 1h --output json --analytics-query $query) -join "`n") -replace "`r", ''
  $result = $json | ConvertFrom-Json -DateKind String -Depth 100
  foreach ($row in @($result.tables[0].rows)) {
    $outcome = if (($row[2] -is [string] -and $row[2] -eq '1') -or ($row[2] -is [bool] -and $row[2])) { 'passed' } else { 'failed' }
    $message = if ($null -eq $row[3] -or ($row[3] -is [bool] -and -not $row[3])) { '' } else { [string]$row[3] }
    Write-Line (@([string]$row[0], [string]$row[1], $outcome, $message) -join '  ')
  }
  exit 0
}

# The request is the Operate probe's own basket, so the monitor tests the criterion as written.
$basket = ''
foreach ($line in Get-Content $probe) {
  if ($line -match "^basket='(.*)'$") { $basket = $Matches[1] }
}
if (-not $basket) {
  Write-Line "NOT CREATED: could not read the basket from $probe"
  exit 3
}
$body = [Convert]::ToBase64String([Text.Encoding]::UTF8.GetBytes($basket))

$fqdn = Get-AzValue containerapp show --name $app @scope --query properties.configuration.ingress.fqdn
$insightsId = Get-AzValue monitor app-insights component show --app $insights @scope --query id
$location = Get-AzValue monitor app-insights component show --app $insights @scope --query location
$actionGroupId = Get-AzValue monitor action-group show --name $actionGroup @scope --query id
if (-not $fqdn -or -not $insightsId -or -not $actionGroupId) {
  Write-Line "NOT CREATED: $resourceGroup lacks ordering-api, $insights or $actionGroup. Run workshop/azure/provision.sh first."
  exit 3
}
$url = "https://$fqdn/api/orders/draft"

$where = @()
foreach ($id in $locations) { $where += @('--locations', "Id=$id") }
$webTest = @('monitor', 'app-insights', 'web-test', 'create', '--name', $testName) + $scope + @(
  '--location', $location,
  '--web-test-kind', 'standard', '--defined-web-test-name', $testName, '--enabled', 'true',
  '--http-verb', 'POST', '--request-url', "${url}?api-version=1.0", '--request-body', $body,
  '--headers', 'key=Content-Type', 'value=application/json',
  '--expected-status-code', '200', '--frequency', '300', '--timeout', '30', '--retry-enabled', 'false') + $where + @(
  '--description', "The prevention criterion of the checkout incident: $probe passes",
  '--tags', "hidden-link:$insightsId=Resource", '--output', 'none')
az @webTest | ForEach-Object { Write-Line $_ }
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT CREATED: could not create the availability test $testName"
  exit 3
}

$alert = @('monitor', 'metrics', 'alert', 'create', '--name', $alertName) + $scope + @(
  '--scopes', $insightsId,
  '--condition', "avg availabilityResults/availabilityPercentage < 100 where availabilityResult/name includes $testName",
  '--window-size', '5m', '--evaluation-frequency', '1m', '--severity', '2', '--action', $actionGroupId,
  '--description', 'The checkout probe failed: a revision that takes traffic breaks the prevention criterion',
  '--output', 'none')
az @alert | ForEach-Object { Write-Line $_ }
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT CREATED: could not create the alert $alertName"
  exit 3
}

Write-Line "MONITOR: $testName sends the checkout probe to $url every 5 minutes; $alertName alerts $actionGroup"
