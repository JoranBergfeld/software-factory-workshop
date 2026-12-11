#Requires -Version 7
# Provisions the Azure environment for the Deploy and Operate walkthroughs
# (workshop/azure/README.md). Run it before the workshop day from a signed-in
# Azure CLI (az login). Running it again is safe: every name is fixed, and each
# step creates what is missing and leaves what is there.
#
# Usage:
#   pwsh workshop/azure/provision.ps1 [--subscription <id>] [--location <region>]
#        [--resource-group <name>] [--assignee <object id>] [--probe-timeout <seconds>]
#        [--alert-email <address>]
#
#   --subscription <id>        default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --location <region>        default $AZURE_LOCATION, else swedencentral
#   --resource-group <name>    default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --assignee <object id>     who gets the rights to deploy and change traffic
#                              (default: the signed-in user or service principal)
#   --probe-timeout <seconds>  how long the checkout probe waits for the app (default 300)
#   --alert-email <address>    accepted, and unused. The Free plan path creates no alert.
#
# Steps:
#   1. Create the resource group, tagged workshop=software-factory-workshop.
#   2. Create the static web app shop on the Free plan, in westeurope.
#   3. List its preview environments. Free includes three, and no traffic split.
#   4. Grant the assignee Container Apps Contributor, AcrPush, Monitoring Reader and
#      Log Analytics Reader on the resource group.
#   5. Run the two-product checkout smoke against the app's hostname.
#   6. The GitHub workflow deploys app/ with skip_app_build. This step only prints that.
#   7. A pull request preview is the gate. Production is the merge to main.
#   8. Free includes three preview environments and does not split traffic.
#   9. Print the command that reads the deployment token. It does not print the token.
#
# Prints one result line:
#   PROVISIONED      every step finished and the probe passed. Exit code 0.
#   NOT SIGNED IN    the Azure CLI has no signed-in account. Nothing was created. Exit code 2.
#   NOT PROVISIONED  a step failed. The line names it. Exit code 3, or 4 when only the probe failed.
# A usage error exits 64.
#
# ORDERING_HANDLER_PATH passes through to checkout-revision.ps1.
#
# The PowerShell version of provision.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

# Runs another workshop PowerShell script in its own pwsh, as the bash version runs `bash x.sh`.
# Without -Capture its output passes through. With -Capture it returns the output without the
# trailing newlines, as $(...) does. -Stdin gives the script that text on its standard input.
# $LASTEXITCODE is the script's exit code.
function Invoke-Workshop {
  param([string]$Path, [string[]]$Arguments = @(), [string]$Stdin, [switch]$Capture)
  $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-File', $Path) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.RedirectStandardOutput = $Capture.IsPresent
  $start.RedirectStandardInput = $PSBoundParameters.ContainsKey('Stdin')
  if ($Capture) { $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false) }
  if ($start.RedirectStandardInput) { $start.StandardInputEncoding = [Text.UTF8Encoding]::new($false) }
  $process = [Diagnostics.Process]::Start($start)
  if ($start.RedirectStandardInput) { $process.StandardInput.Write($Stdin); $process.StandardInput.Close() }
  $output = if ($Capture) { $process.StandardOutput.ReadToEnd() }
  $process.WaitForExit()
  $global:LASTEXITCODE = $process.ExitCode
  if ($Capture) { $output.TrimEnd("`n") }
}

Set-Location (Join-Path $PSScriptRoot ../..)
[Environment]::CurrentDirectory = (Get-Location).Path
$here = 'workshop/azure'
$tag = 'workshop=software-factory-workshop'
$app = 'shop'
$insights = 'appi-shop'
$actionGroup = 'ag-checkout'
$alertRule = 'checkout-5xx'
$roles = @('Container Apps Contributor', 'AcrPush', 'Monitoring Reader', 'Log Analytics Reader')

$subscription = [string]$env:AZURE_SUBSCRIPTION_ID
$location = if ($env:AZURE_LOCATION) { $env:AZURE_LOCATION } else { 'swedencentral' }
$resourceGroup = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$assignee = ''
$probeTimeout = '300'
$alertEmail = ''

function Stop-Usage {
  Write-ErrorLine 'usage: workshop/azure/provision.ps1 [--subscription <id>] [--location <region>] [--resource-group <name>] [--assignee <object id>] [--probe-timeout <seconds>] [--alert-email <address>]'
  exit 64
}

$arguments = @($args | ForEach-Object { [string]$_ })
for ($i = 0; $i -lt $arguments.Count; $i++) {
  $flag = $arguments[$i]
  if ($flag -cnotin '--subscription', '--location', '--resource-group', '--assignee', '--probe-timeout', '--alert-email') { Stop-Usage }
  if ($i + 1 -ge $arguments.Count) { Stop-Usage }
  $value = $arguments[++$i]
  switch -CaseSensitive ($flag) {
    '--subscription' { $subscription = $value }
    '--location' { $location = $value }
    '--resource-group' { $resourceGroup = $value }
    '--assignee' { $assignee = $value }
    '--probe-timeout' { $probeTimeout = $value }
    '--alert-email' { $alertEmail = $value }
  }
}
if ($probeTimeout -notmatch '^[0-9]+$') { Stop-Usage }

# Commands such as az monitor scheduled-query come from Azure CLI extensions. Install them without asking.
$env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL = 'yes_without_prompt'

# The Azure CLI on Windows ends its lines with a carriage return.
function Get-AzValue {
  $out = az @args --output tsv
  (@($out) -join "`n") -replace "`r", ''
}

# Runs a native command and passes its output through with LF line endings.
# $LASTEXITCODE is the command's exit code.
function Invoke-Passing {
  $rest = @($args | Select-Object -Skip 1)
  & $args[0] @rest | ForEach-Object { Write-Line $_ }
}

$null = az account show --output none 2>&1
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
}
if (-not $subscription) { $subscription = Get-AzValue account show --query id }
$scope = @('--resource-group', $resourceGroup, '--subscription', $subscription)
$groupId = "/subscriptions/$subscription/resourceGroups/$resourceGroup"

Write-Line "1/9 resource group $resourceGroup in $location"
Invoke-Passing az group create --name $resourceGroup --location $location --tags $tag --subscription $subscription --output none
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT PROVISIONED: could not create resource group $resourceGroup"
  exit 3
}

# Free Static Web Apps are not offered in every region. The resource group stays
# where the caller asked. The app itself is created in westeurope.
Write-Line "2/9 static web app $app on the Free plan (no build)"
Invoke-Passing az staticwebapp create --name $app --sku Free --location westeurope @scope --output none
if ($LASTEXITCODE -ne 0) {
  Write-Line 'NOT PROVISIONED: the static web app was not created. Its output above says why.'
  exit 3
}

Write-Line '3/9 preview environments: pull requests, three on the Free plan, no traffic split'
Invoke-Passing az staticwebapp environment list --name $app @scope --output none
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT PROVISIONED: could not list the preview environments of $app"
  exit 3
}

Write-Line '4/9 rights to deploy, change traffic and read health data'
$principalType = 'User'
if (-not $assignee) {
  if ((Get-AzValue account show --query user.type) -eq 'servicePrincipal') {
    $principalType = 'ServicePrincipal'
    $assignee = Get-AzValue ad sp show --id (Get-AzValue account show --query user.name) --query id
  } else {
    $assignee = Get-AzValue ad signed-in-user show --query id
  }
}
foreach ($role in $roles) {
  $existing = Get-AzValue role assignment list --assignee $assignee --role $role --scope $groupId `
    --subscription $subscription --query 'length(@)'
  if (-not $existing) { $existing = '0' }
  if ($existing -ne '0') {
    Write-Line "    ${role}: already granted"
    continue
  }
  Invoke-Passing az role assignment create --assignee-object-id $assignee --assignee-principal-type $principalType `
    --role $role --scope $groupId --subscription $subscription --output none
  if ($LASTEXITCODE -eq 0) {
    Write-Line "    ${role}: granted"
  } else {
    Write-Line "WARNING: could not grant $role to $assignee. The account keeps the rights it already has; an Owner of the subscription can grant it."
  }
}

$hostname = Get-AzValue staticwebapp show --name $app @scope --query defaultHostname
Write-Line '5/9 checkout smoke'
$clock = [Diagnostics.Stopwatch]::StartNew()
while ($true) {
  $env:SHOP_URL = "https://$hostname"
  Invoke-Workshop 'workshop/operate/mitigation/checks/checkout-probe.ps1'
  if ($LASTEXITCODE -eq 0) { break }
  if ([Math]::Floor($clock.Elapsed.TotalSeconds) -ge [int]$probeTimeout) {
    Write-Line 'NOT PROVISIONED: the checkout probe failed.'
    exit 4
  }
  Start-Sleep -Seconds 2
}

Write-Line '6/9 the GitHub workflow deploys app/ with skip_app_build'
Write-Line '7/9 a pull request preview is the gate; production is the merge to main'
Write-Line '8/9 Free includes three preview environments and does not split traffic'
Write-Line "9/9 set the deployment token: az staticwebapp secrets list --name $app $($scope -join ' ') --query properties.apiKey --output tsv"

Write-Line "PROVISIONED: $app https://$hostname in $resourceGroup. Production updates when main does. A pull request gets a preview, and the smoke check must pass before that merge."
