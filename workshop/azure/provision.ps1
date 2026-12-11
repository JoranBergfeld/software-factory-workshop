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
#   --alert-email <address>    also send the checkout 5xx alert to this address
#
# Steps:
#   1. Create the resource group, tagged workshop=software-factory-workshop.
#   2. Deploy eShop to Azure Container Apps with 'aspire deploy'.
#   3. Put ordering-api, the checkout service, in multiple revision mode and give it external ingress.
#   4. Grant the assignee Container Apps Contributor, AcrPush, Monitoring Reader and
#      Log Analytics Reader on the resource group.
#   5. Run the checkout probe against ordering-api.
#   For the Azure walkthrough of the Operate lane (workshop/operate/README.md, section Optional):
#   6. Create Application Insights on the environment's Log Analytics workspace, and have the
#      environment's OpenTelemetry agent send eShop's traces and logs to it.
#   7. Build images of the checkout revisions checkout-2 (known-good) and checkout-3 (faulty).
#   8. Deploy checkout-2 as the revision ordering-api--checkout-2, with all traffic.
#   9. Create the checkout 5xx alert and its action group.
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
$app = 'ordering-api'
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

Write-Line '2/9 building the shop image and creating the container app (no compile step)'
$registryName = 'acrswworkshop'
Invoke-Passing az acr create --name $registryName --sku Basic --location $location @scope --output none
$created = $LASTEXITCODE -eq 0
if ($created) {
  Invoke-Passing az containerapp env create --name aca-env --location $location @scope --output none
  $created = $LASTEXITCODE -eq 0
}
if ($created) {
  Invoke-Passing az acr build --registry $registryName --image "${app}:base" --file app/container.Dockerfile . @scope
  $created = $LASTEXITCODE -eq 0
}
if ($created) {
  Invoke-Passing az containerapp create --name $app --environment aca-env --image "$registryName.azurecr.io/${app}:base" --target-port 8080 --ingress external @scope --output none
  $created = $LASTEXITCODE -eq 0
}
if (-not $created) {
  Write-Line 'NOT PROVISIONED: the shop image was not built. Its output above says why.'
  exit 3
}

# The Aspire deployment puts every app in single revision mode with internal
# ingress for ordering-api. These two changes come after it, so a second run of
# this command puts them back. Changing the revision mode creates no revision.
Write-Line "3/9 ${app}: multiple revision mode and external ingress"
Invoke-Passing az containerapp revision set-mode --name $app @scope --mode multiple --output none
$changed = $LASTEXITCODE -eq 0
if ($changed) {
  Invoke-Passing az containerapp ingress update --name $app @scope --type external --output none
  $changed = $LASTEXITCODE -eq 0
}
if (-not $changed) {
  Write-Line "NOT PROVISIONED: could not set the revision mode or ingress of $app"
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

Write-Line '5/9 checkout probe'
Invoke-Workshop "$here/checkout-probe.ps1" ($scope + @('--timeout', $probeTimeout))
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT PROVISIONED: the checkout probe failed. 'az containerapp logs show --name $app $($scope -join ' ')' shows the app's log."
  exit 4
}

Write-Line '6/9 Application Insights: requests and exceptions of each revision'
$workspace = Get-AzValue monitor log-analytics workspace list @scope --query '[0].id'
if (-not $workspace) {
  Write-Line "NOT PROVISIONED: $resourceGroup has no Log Analytics workspace. The Container Apps environment creates one."
  exit 3
}
$null = az monitor app-insights component show --app $insights @scope --output none 2>&1
if ($LASTEXITCODE -ne 0) {
  Invoke-Passing az monitor app-insights component create --app $insights --location $location @scope `
    --workspace $workspace --kind web --application-type web --output none
  if ($LASTEXITCODE -ne 0) {
    Write-Line "NOT PROVISIONED: could not create Application Insights $insights"
    exit 3
  }
}
$connection = Get-AzValue monitor app-insights component show --app $insights @scope --query connectionString
$insightsId = Get-AzValue monitor app-insights component show --app $insights @scope --query id
$environment = Get-AzValue containerapp show --name $app @scope --query properties.environmentId
$environment = ($environment -split '/')[-1]
$sent = $false
if ($connection -and $environment) {
  Invoke-Passing az containerapp env telemetry app-insights set --name $environment @scope `
    --connection-string $connection --enable-open-telemetry-traces true --enable-open-telemetry-logs true --output none
  $sent = $LASTEXITCODE -eq 0
}
if (-not $sent) {
  Write-Line "NOT PROVISIONED: could not send the telemetry of environment '$environment' to $insights"
  exit 3
}

Write-Line '7/9 images of the checkout revisions checkout-2 and checkout-3'
foreach ($revision in 'checkout-2', 'checkout-3') {
  Invoke-Workshop "$here/checkout-revision.ps1" (@('build', $revision) + $scope)
  if ($LASTEXITCODE -ne 0) {
    Write-Line "NOT PROVISIONED: could not build the image of $revision"
    exit 3
  }
}

Write-Line '8/9 known-good revision checkout-2 takes all traffic'
Invoke-Workshop "$here/checkout-revision.ps1" (@('deploy', 'checkout-2') + $scope + @('--timeout', $probeTimeout))
if ($LASTEXITCODE -ne 0) {
  Write-Line 'NOT PROVISIONED: could not deploy checkout-2'
  exit 3
}

Write-Line '9/9 checkout 5xx alert'
$email = @()
if ($alertEmail) { $email = @('--action', 'email', 'participant', $alertEmail) }
Invoke-Passing az monitor action-group create --name $actionGroup @scope --short-name checkout @email --output none
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT PROVISIONED: could not create the action group $actionGroup"
  exit 3
}
$actionGroupId = Get-AzValue monitor action-group show --name $actionGroup @scope --query id
Invoke-Passing az monitor scheduled-query create --name $alertRule @scope --scopes $insightsId `
  --condition "count 'Failures' >= 3" `
  --condition-query "Failures=requests | where cloud_RoleName == 'shop' and url has '/api/orders/draft' and toint(resultCode) >= 500" `
  --window-size 5m --evaluation-frequency 1m --severity 2 --action-groups $actionGroupId `
  --description 'Checkout 5xx: 3 or more responses with a status of 500 to 599 within 5 minutes on POST /api/orders/draft' `
  --output none
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT PROVISIONED: could not create the alert rule $alertRule"
  exit 3
}

$url = Get-AzValue containerapp show --name $app @scope --query properties.configuration.ingress.fqdn
Write-Line "PROVISIONED: $app https://$url in $resourceGroup. checkout-2 takes all traffic; checkout-3 is ready to deploy"
