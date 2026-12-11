#Requires -Version 7
# The checkout revisions on Azure, for the Azure walkthrough of the Operate lane
# (workshop/operate/README.md, section Optional). provision.ps1 builds checkout-2 and
# checkout-3 and deploys checkout-2. The walkthrough deploys checkout-3.
#
# Usage:
#   pwsh workshop/azure/checkout-revision.ps1 build <revision> [options]
#   pwsh workshop/azure/checkout-revision.ps1 deploy <revision> [options]
#
#   <revision>               a revision in workshop/operate/revisions/, such as checkout-2
#   --resource-group <name>  default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --subscription <id>      default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --timeout <seconds>      how long deploy waits for the revision to answer (default 300)
#
# build   copies the revision over the Ordering API's checkout handler, publishes an
#         image of the Ordering API tagged <revision> to the registry that ordering-api's
#         image comes from, and puts the handler back. It creates no revision.
# deploy  makes the Container Apps revision ordering-api--<revision> take all traffic.
#         It creates the revision from the image on first use and activates it after that.
#         Each revision it creates names itself in its telemetry (service.version) and sends
#         it to the environment's OpenTelemetry agent. Every other revision gets 0 traffic.
#         Then it waits until the revision answers the one-product checkout probe.
#
# Prints one result line:
#   BUILT: <image>                                        exit 0
#   DEPLOYED: ordering-api--<revision> takes 100% of traffic  exit 0
#   NOT BUILT or NOT DEPLOYED, with the reason            exit 1
# A usage error exits 64.
#
# ORDERING_HANDLER_PATH overrides the handler file; the tests use it.
#
# The PowerShell version of checkout-revision.sh: same arguments, output and exit codes.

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
$app = 'ordering-api'
$project = 'src/Ordering.API/Ordering.API.csproj'
$handler = if ($env:ORDERING_HANDLER_PATH) { $env:ORDERING_HANDLER_PATH } else { 'src/Ordering.API/Application/Commands/CreateOrderDraftCommandHandler.cs' }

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
if ($revision -cnotmatch '^[a-z0-9-]+$') { Stop-Usage }
if (-not (Test-Path -PathType Leaf "workshop/operate/revisions/$revision.cs")) {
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

$subscriptionOnly = @()
if ($subscription) { $subscriptionOnly = @('--subscription', $subscription) }
$scope = @('--resource-group', $resourceGroup) + $subscriptionOnly

# The Azure CLI on Windows ends its lines with a carriage return.
function Get-AzValue {
  $out = az @args --output tsv
  (@($out) -join "`n") -replace "`r", ''
}

# The registry and repository of ordering-api's current image, from aspire deploy
# or an earlier deploy of this command: <server>/<repository>:<tag>.
$image = Get-AzValue containerapp show --name $app @scope --query 'properties.template.containers[0].image'
$image = ($image -split '@', 2)[0]
$server = ($image -split '/', 2)[0]
$repository = if ($image.Contains('/')) { ($image -split '/', 2)[1] } else { $image }
if ($repository.Contains(':')) { $repository = $repository.Substring(0, $repository.LastIndexOf(':')) }
if (-not $image -or $server -eq $image) {
  $result = if ($action -eq 'build') { 'NOT BUILT' } else { 'NOT DEPLOYED' }
  Write-Line "${result}: could not read the image of $app in $resourceGroup. Has provision.sh run?"
  exit 1
}
$target = "$server/${repository}:$revision"

if ($action -eq 'build') {
  $backup = [IO.Path]::GetTempFileName()
  Copy-Item -Force $handler $backup
  $built = $false
  try {
    Copy-Item -Force "workshop/operate/revisions/$revision.cs" $handler
    Write-Line "building $target"
    $registryName = ($server -split '\.', 2)[0]
    az acr login --name $registryName @subscriptionOnly | ForEach-Object { Write-Line $_ }
    if ($LASTEXITCODE -eq 0) {
      $publish = @('publish', $project, '-c', 'Release', '-t:PublishContainer',
        "-p:ContainerRegistry=$server", "-p:ContainerRepository=$repository", "-p:ContainerImageTag=$revision")
      dotnet @publish | ForEach-Object { Write-Line $_ }
      $built = $LASTEXITCODE -eq 0
    }
  } finally {
    Copy-Item -Force $backup $handler
    Remove-Item -Force $backup
  }
  if (-not $built) {
    Write-Line "NOT BUILT: $target. The output above says why."
    exit 1
  }
  Write-Line "BUILT: $target"
  exit 0
}

$name = "$app--$revision"
$null = az containerapp revision show --name $app --revision $name @scope --query name --output none 2>&1
if ($LASTEXITCODE -eq 0) {
  Write-Line "activating $name"
  az containerapp revision activate --name $app --revision $name @scope --output none | ForEach-Object { Write-Line $_ }
} else {
  Write-Line "creating $name from $target"
  az containerapp update --name $app @scope --image $target --revision-suffix $revision `
    --set-env-vars "OTEL_RESOURCE_ATTRIBUTES=service.version=$revision" `
    --remove-env-vars OTEL_EXPORTER_OTLP_ENDPOINT OTEL_EXPORTER_OTLP_PROTOCOL --output none | ForEach-Object { Write-Line $_ }
  if ($LASTEXITCODE -ne 0) {
    Write-Line "NOT DEPLOYED: could not create $name from $target. Was it built? bash $here/checkout-revision.sh build $revision"
    exit 1
  }
}

# All traffic to this revision, and 0 to every revision or rule that had some.
$weights = @("$name=100")
$traffic = (@(az containerapp ingress traffic show --name $app @scope --output json) -join "`n") -replace "`r", ''
foreach ($rule in @($traffic | ConvertFrom-Json -DateKind String)) {
  if (-not ($rule.weight -gt 0)) { continue }
  $other = if ($rule.latestRevision -eq $true -and $null -eq $rule.revisionName) { 'latest' } elseif ($null -eq $rule.revisionName) { 'null' } else { [string]$rule.revisionName }
  if ($other -and $other -ne $name) { $weights += "$other=0" }
}
az containerapp ingress traffic set --name $app @scope --revision-weight @weights --output none | ForEach-Object { Write-Line $_ }
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT DEPLOYED: could not move the traffic of $app to $name"
  exit 1
}

Invoke-Workshop "$here/checkout-probe.ps1" (@('--revision', $name) + $scope + @('--timeout', $timeout))
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT DEPLOYED: $name takes the traffic but does not answer the checkout probe"
  exit 1
}
Write-Line "DEPLOYED: $name takes 100% of traffic"
