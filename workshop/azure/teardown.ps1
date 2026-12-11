#Requires -Version 7
# Tears down the Azure environment that provision.ps1 created (workshop/azure/README.md).
# Run it after the workshop. Running it again is safe.
#
# Usage:
#   pwsh workshop/azure/teardown.ps1 [--subscription <id>] [--resource-group <name>]
#
#   --subscription <id>      default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#   --resource-group <name>  default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#
# Steps:
#   1. Check that the resource group carries the tag workshop=software-factory-workshop.
#   2. Delete the resource group and everything in it, and wait until it is gone.
#   3. Purge the key vaults that were in it, which Azure otherwise keeps soft-deleted.
#   4. Remove role assignments on the group's scope that are left behind.
#   5. Sign Docker out of the container registries that were in it. checkout-revision.ps1
#      signs in with az acr login to push the images of the checkout revisions.
#   6. Confirm that the resource group no longer exists.
#
# Prints one result line:
#   TORN DOWN      the resource group does not exist. Exit code 0.
#   NOT SIGNED IN  the Azure CLI has no signed-in account. Exit code 2.
#   NOT TORN DOWN  the deletion failed or the group still exists. Exit code 3.
#   REFUSED        the group exists without the workshop's tag, so provision.ps1 did not create it. Exit code 5.
# A usage error exits 64.
#
# The PowerShell version of teardown.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

$tagValue = 'software-factory-workshop'
$subscription = [string]$env:AZURE_SUBSCRIPTION_ID
$resourceGroup = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }

function Stop-Usage {
  Write-ErrorLine 'usage: workshop/azure/teardown.ps1 [--subscription <id>] [--resource-group <name>]'
  exit 64
}

$arguments = @($args | ForEach-Object { [string]$_ })
for ($i = 0; $i -lt $arguments.Count; $i++) {
  $flag = $arguments[$i]
  if ($flag -cnotin '--subscription', '--resource-group') { Stop-Usage }
  if ($i + 1 -ge $arguments.Count) { Stop-Usage }
  $value = $arguments[++$i]
  if ($flag -ceq '--subscription') { $subscription = $value } else { $resourceGroup = $value }
}

# The Azure CLI on Windows ends its lines with a carriage return.
function Get-AzValue {
  $out = az @args --output tsv
  (@($out) -join "`n") -replace "`r", ''
}

# The words of a value, as bash splits an unquoted variable.
function Split-Words([string]$Text) { @($Text -split '\s+' | Where-Object { $_ }) }

$null = az account show --output none 2>&1
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
}
if (-not $subscription) { $subscription = Get-AzValue account show --query id }
$groupId = "/subscriptions/$subscription/resourceGroups/$resourceGroup"

$vaults = $null
$registries = ''
if ((Get-AzValue group exists --name $resourceGroup --subscription $subscription) -eq 'true') {
  $tag = Get-AzValue group show --name $resourceGroup --subscription $subscription --query tags.workshop
  if ($tag -ne $tagValue) {
    Write-Line "REFUSED: $resourceGroup has no tag workshop=$tagValue, so provision.sh did not create it. Nothing was deleted."
    exit 5
  }

  $vaults = Get-AzValue keyvault list --resource-group $resourceGroup --subscription $subscription --query '[].name'
  $registries = Get-AzValue acr list --resource-group $resourceGroup --subscription $subscription --query '[].loginServer'

  Write-Line "deleting $resourceGroup and everything in it (this takes several minutes)"
  az group delete --name $resourceGroup --subscription $subscription --yes | ForEach-Object { Write-Line $_ }
  if ($LASTEXITCODE -ne 0) {
    Write-Line "NOT TORN DOWN: 'az group delete' failed for $resourceGroup. Its output above says why."
    exit 3
  }

  foreach ($vault in Split-Words $vaults) {
    Write-Line "purging soft-deleted key vault $vault"
    az keyvault purge --name $vault --subscription $subscription | ForEach-Object { Write-Line $_ }
    if ($LASTEXITCODE -ne 0) {
      Write-Line "WARNING: could not purge key vault $vault. 'az keyvault list-deleted' lists it."
    }
  }
}

if (Get-Command docker -ErrorAction SilentlyContinue) {
  foreach ($registry in Split-Words $registries) {
    Write-Line "signing Docker out of $registry"
    $null = docker logout $registry 2>&1
  }
}

$leftover = Get-AzValue role assignment list --all --subscription $subscription `
  --query "[?scope=='$groupId' || starts_with(scope, '$groupId/')].id"
foreach ($assignment in Split-Words $leftover) {
  Write-Line "removing role assignment $assignment"
  az role assignment delete --ids $assignment --subscription $subscription | ForEach-Object { Write-Line $_ }
}

if ((Get-AzValue group exists --name $resourceGroup --subscription $subscription) -eq 'true') {
  Write-Line "NOT TORN DOWN: $resourceGroup still exists"
  exit 3
}
if ($null -eq $vaults) {
  Write-Line "TORN DOWN: $resourceGroup does not exist"
} else {
  Write-Line "TORN DOWN: $resourceGroup deleted"
}
exit 0
