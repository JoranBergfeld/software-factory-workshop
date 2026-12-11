#Requires -Version 7
# Connects the demo environment in Azure to the demo repository on GitHub, for the last
# part of the instructor demonstration (workshop/demo/README.md). Run it once after
# workshop/azure/provision.ps1, from the demo repository's checkout, signed in with
# `az login` and `gh auth login`. Safe to run again.
#
#   $env:DEMO_DISPATCH_TOKEN = '<token>'; pwsh workshop/demo/connect-azure.ps1 --repo <owner>/<name>
#        [--resource-group <name>] [--subscription <id>]
#
# 1. The identity the Deploy and Operate workflows sign in as: the app registration
#    eshop-factory-demo, its service principal, and a federated credential for the
#    repository's main branch, so GitHub Actions signs in with OpenID Connect and no
#    Azure secret is stored.
# 2. Its roles on the resource group, as provision.ps1 grants an assignee: Container Apps
#    Contributor, AcrPush, Monitoring Reader and Log Analytics Reader.
# 3. The Catalog API, which the demonstration's change rolls out: multiple revision mode,
#    so two revisions split traffic, and external ingress, so the catalog probe reaches
#    each revision from a GitHub runner.
# 4. The alert relay: the Logic App la-checkout-dispatch, which sends the
#    repository_dispatch event checkout-5xx to the repository, added to the action group
#    ag-checkout of the checkout-5xx alert. It holds DEMO_DISPATCH_TOKEN, a fine-grained
#    token with Contents read and write on the repository only.
# 5. The repository's secrets AZURE_CLIENT_ID, AZURE_TENANT_ID and AZURE_SUBSCRIPTION_ID,
#    and its variable AZURE_RESOURCE_GROUP.
#
# Prints one result line:
#   CONNECTED      every step is in place. Exit code 0.
#   NOT SIGNED IN  the Azure CLI has no signed-in account. Nothing changed. Exit code 2.
#   NOT CONNECTED  a step failed; the line names it. Exit code 3.
# A usage error, or no DEMO_DISPATCH_TOKEN, exits 64.
#
# The PowerShell version of connect-azure.sh: same arguments, output and exit codes. It
# writes the JSON files with ConvertTo-Json and needs no jq.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

$resourceGroup = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$subscription = [string]$env:AZURE_SUBSCRIPTION_ID
$repo = ''
$name = 'eshop-factory-demo'
$relay = 'la-checkout-dispatch'
$receiver = 'github-dispatch'
$actionGroup = 'ag-checkout'

function Stop-Usage {
  Write-ErrorLine 'usage: DEMO_DISPATCH_TOKEN=<token> workshop/demo/connect-azure.ps1 --repo <owner>/<name> [--resource-group <name>] [--subscription <id>]'
  exit 64
}

$arguments = @($args | ForEach-Object { [string]$_ })
for ($i = 0; $i -lt $arguments.Count; $i++) {
  $flag = $arguments[$i]
  if ($flag -cnotin '--repo', '--resource-group', '--subscription') { Stop-Usage }
  if ($i + 1 -ge $arguments.Count) { Stop-Usage }
  $value = $arguments[++$i]
  switch -CaseSensitive ($flag) {
    '--repo' { $repo = $value }
    '--resource-group' { $resourceGroup = $value }
    '--subscription' { $subscription = $value }
  }
}
if ($repo -cnotmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+$') { Stop-Usage }
if (-not $env:DEMO_DISPATCH_TOKEN) {
  Write-ErrorLine "connect-azure: set DEMO_DISPATCH_TOKEN to a token with Contents read and write on $repo"
  Stop-Usage
}

$scope = @('--resource-group', $resourceGroup)
$sub = @()
if ($subscription) { $scope += @('--subscription', $subscription); $sub = @('--subscription', $subscription) }

# The Azure CLI on Windows ends its lines with a carriage return. $LASTEXITCODE is az's.
function Get-AzValue {
  $out = az @args --output tsv
  (@($out) -join "`n") -replace "`r", ''
}

# Runs a command and passes its output through with LF line endings.
function Invoke-Passing {
  $rest = @($args | Select-Object -Skip 1)
  & $args[0] @rest | ForEach-Object { Write-Line $_ }
}

function Stop-Failed([string]$What) {
  Write-Line "NOT CONNECTED: $What"
  exit 3
}

$null = az account show @sub --output none 2>&1
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
}
$subscription = Get-AzValue account show @sub --query id
$tenant = Get-AzValue account show @sub --query tenantId
$groupId = Get-AzValue group show --name $resourceGroup @sub --query id
if ($LASTEXITCODE -ne 0) { Stop-Failed "the resource group $resourceGroup does not exist. Run workshop/azure/provision.ps1 first." }

$files = Join-Path ([IO.Path]::GetTempPath()) ('connect-azure.' + [IO.Path]::GetRandomFileName())
$null = New-Item -ItemType Directory -Path $files
if (-not $IsWindows) { [IO.File]::SetUnixFileMode($files, [IO.UnixFileMode]'UserRead, UserWrite, UserExecute') }
$files = $files -replace '\\', '/'

function Write-Json([string]$Path, $Value) {
  $json = ConvertTo-Json -InputObject $Value -Depth 20
  [IO.File]::WriteAllText($Path, ($json -replace "`r", '') + "`n", [Text.UTF8Encoding]::new($false))
}

try {
  Write-Line "1/5 the identity $name, signed in from $repo's main branch"
  $appId = Get-AzValue ad app list --display-name $name --query '[0].appId'
  if (-not $appId) {
    $appId = Get-AzValue ad app create --display-name $name --query appId
    if ($LASTEXITCODE -ne 0) { Stop-Failed "could not create the app registration $name" }
  }
  $spId = Get-AzValue ad sp list --filter "appId eq '$appId'" --query '[0].id'
  if (-not $spId) {
    $spId = Get-AzValue ad sp create --id $appId --query id
    if ($LASTEXITCODE -ne 0) { Stop-Failed "could not create the service principal of $name" }
  }
  if (-not (Get-AzValue ad app federated-credential list --id $appId --query "[?name=='demo-main'].name")) {
    Write-Json "$files/federated.json" ([ordered]@{
        name      = 'demo-main'
        issuer    = 'https://token.actions.githubusercontent.com'
        subject   = "repo:${repo}:ref:refs/heads/main"
        audiences = @('api://AzureADTokenExchange')
      })
    Invoke-Passing az ad app federated-credential create --id $appId --parameters "@$files/federated.json" --output none
    if ($LASTEXITCODE -ne 0) { Stop-Failed "could not add the federated credential for $repo" }
  }

  Write-Line "2/5 the roles of $name on $resourceGroup"
  foreach ($role in 'Container Apps Contributor', 'AcrPush', 'Monitoring Reader', 'Log Analytics Reader') {
    if (-not (Get-AzValue role assignment list --assignee $spId --role $role --scope $groupId --query '[0].id')) {
      Invoke-Passing az role assignment create --assignee-object-id $spId --assignee-principal-type ServicePrincipal `
        --role $role --scope $groupId --output none
      if ($LASTEXITCODE -ne 0) { Stop-Failed "could not grant $role to $name" }
    }
  }

  Write-Line '3/5 catalog-api: multiple revision mode and external ingress'
  Invoke-Passing az containerapp revision set-mode --name catalog-api @scope --mode multiple --output none
  if ($LASTEXITCODE -ne 0) { Stop-Failed 'could not set catalog-api to multiple revision mode' }
  Invoke-Passing az containerapp ingress update --name catalog-api @scope --type external --output none
  if ($LASTEXITCODE -ne 0) { Stop-Failed 'could not give catalog-api external ingress' }

  Write-Line "4/5 the alert relay $relay, called by $actionGroup"
  $location = Get-AzValue group show --name $resourceGroup @sub --query location
  Write-Json "$files/relay.json" ([ordered]@{
      definition = [ordered]@{
        '$schema'      = 'https://schema.management.azure.com/providers/Microsoft.Logic/schemas/2016-06-01/workflowdefinition.json#'
        contentVersion = '1.0.0.0'
        parameters     = [ordered]@{ repository = @{ type = 'String' }; token = @{ type = 'SecureString' } }
        triggers       = [ordered]@{ manual = [ordered]@{ type = 'Request'; kind = 'Http'; inputs = @{ schema = @{} } } }
        actions        = [ordered]@{
          dispatch = [ordered]@{
            type     = 'Http'
            runAfter = @{}
            inputs   = [ordered]@{
              method  = 'POST'
              uri     = "@{concat('https://api.github.com/repos/', parameters('repository'), '/dispatches')}"
              headers = [ordered]@{
                Accept        = 'application/vnd.github+json'
                Authorization = "@{concat('Bearer ', parameters('token'))}"
                'User-Agent'  = 'eshop-factory-demo'
              }
              body    = @{ event_type = 'checkout-5xx' }
            }
          }
        }
        outputs        = @{}
      }
      parameters = [ordered]@{ repository = @{ value = $repo }; token = @{ value = $env:DEMO_DISPATCH_TOKEN } }
    })
  $relayId = Get-AzValue resource create @scope --resource-type Microsoft.Logic/workflows --name $relay `
    --location $location --properties "@$files/relay.json" --query id
  if ($LASTEXITCODE -ne 0) { Stop-Failed "could not create the Logic App $relay" }
  Remove-Item -LiteralPath "$files/relay.json" -Force
  if ((Get-AzValue monitor action-group show --name $actionGroup @scope --query "length(logicAppReceivers[?name=='$receiver'])") -cne '1') {
    $callback = Get-AzValue rest --method post --url "https://management.azure.com$relayId/triggers/manual/listCallbackUrl?api-version=2016-06-01" --query value
    if ($LASTEXITCODE -ne 0) { Stop-Failed "could not read the address of $relay" }
    Invoke-Passing az monitor action-group update --name $actionGroup @scope `
      --add-action logicapp $receiver $relayId $callback usecommonalertschema --output none
    if ($LASTEXITCODE -ne 0) { Stop-Failed "could not add $relay to $actionGroup" }
  }

  Write-Line "5/5 the secrets and the variable of $repo"
  Invoke-Passing gh secret set AZURE_CLIENT_ID --repo $repo --body $appId
  if ($LASTEXITCODE -ne 0) { Stop-Failed 'could not set the secret AZURE_CLIENT_ID' }
  Invoke-Passing gh secret set AZURE_TENANT_ID --repo $repo --body $tenant
  if ($LASTEXITCODE -ne 0) { Stop-Failed 'could not set the secret AZURE_TENANT_ID' }
  Invoke-Passing gh secret set AZURE_SUBSCRIPTION_ID --repo $repo --body $subscription
  if ($LASTEXITCODE -ne 0) { Stop-Failed 'could not set the secret AZURE_SUBSCRIPTION_ID' }
  Invoke-Passing gh variable set AZURE_RESOURCE_GROUP --repo $repo --body $resourceGroup
  if ($LASTEXITCODE -ne 0) { Stop-Failed 'could not set the variable AZURE_RESOURCE_GROUP' }

  Write-Line "CONNECTED: $repo signs in to $resourceGroup as $name, and the checkout-5xx alert starts its Operate workflow"
} finally {
  Remove-Item -LiteralPath $files -Recurse -Force -ErrorAction Ignore
}
exit 0
