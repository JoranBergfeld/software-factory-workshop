#Requires -Version 7
# The checkout revisions for the Azure walkthrough of the Operate lane
# (workshop/operate/README.md, section Optional).
#
# Usage:
#   pwsh workshop/azure/checkout-revision.ps1 build <revision> [options]
#   pwsh workshop/azure/checkout-revision.ps1 deploy <revision> [options]
#
# build checks the revision file. deploy copies it over the checkout file.
# There is no container image and no traffic weight. The two-product smoke
# reads the file: checkout-3 fails it, and checkout-2 passes it.
#
# Prints one result line:
#   BUILT: workshop/operate/revisions/<revision>.js     exit 0
#   DEPLOYED: <revision> is the checkout file           exit 0
#   NOT DEPLOYED, with the reason                       exit 1
# A usage error exits 64.
#
# SHOP_CHECKOUT_PATH, or ORDERING_HANDLER_PATH, overrides the file deploy writes.
#
# The PowerShell version of checkout-revision.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

Set-Location (Join-Path $PSScriptRoot ../..)
[Environment]::CurrentDirectory = (Get-Location).Path

$handler = if ($env:SHOP_CHECKOUT_PATH) { $env:SHOP_CHECKOUT_PATH } elseif ($env:ORDERING_HANDLER_PATH) { $env:ORDERING_HANDLER_PATH } else { 'app/js/checkout.js' }
$resourceGroup = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$subscription = [string]$env:AZURE_SUBSCRIPTION_ID
$timeout = '300'

function Stop-Usage {
  Write-ErrorLine 'usage: workshop/azure/checkout-revision.ps1 build|deploy <revision> [--resource-group <name>] [--subscription <id>] [--timeout <seconds>]'
  exit 64
}

$arguments = @($args | ForEach-Object { [string]$_ })
if ($arguments.Count -lt 2) { Stop-Usage }
$action = $arguments[0]
$revision = $arguments[1]
if ($action -cnotin 'build', 'deploy') { Stop-Usage }
if ($revision -notmatch '^[a-z0-9-]+$') { Stop-Usage }
$source = "workshop/operate/revisions/$revision.js"
if (-not (Test-Path -LiteralPath $source)) {
  Write-ErrorLine "workshop/azure/checkout-revision.ps1: workshop/operate/revisions/ has no revision $revision"
  Stop-Usage
}
for ($i = 2; $i -lt $arguments.Count; $i++) {
  $flag = $arguments[$i]
  if ($flag -cnotin '--resource-group', '--subscription', '--timeout') { Stop-Usage }
  if ($i + 1 -ge $arguments.Count) { Stop-Usage }
  $value = $arguments[++$i]
  switch -CaseSensitive ($flag) {
    '--resource-group' { $resourceGroup = $value }
    '--subscription' { $subscription = $value }
    '--timeout' { $timeout = $value }
  }
}
if ($timeout -notmatch '^[0-9]+$') { Stop-Usage }

if ($action -ceq 'build') {
  Write-Line "BUILT: $source"
  exit 0
}

Write-Line "publishing $revision over $handler in $resourceGroup"
try {
  Copy-Item -LiteralPath $source -Destination $handler -Force
} catch {
  Write-Line "NOT DEPLOYED: could not write $handler"
  exit 1
}
Write-Line "DEPLOYED: $revision is the checkout file. The two-product smoke reads it."
