#Requires -Version 7
# Starter deployment script for the Azure walkthrough (workshop/deploy/README.md).
#
# Deploys a revision of ordering-api, the checkout service, to the environment
# that workshop/azure/provision.ps1 created, and moves traffic between that
# revision and the one that served before it. Every change goes through the
# Azure CLI, so running the same command again gives the same result.
#
# Usage:
#   pwsh workshop/deploy/deployment/samples/deploy-revision.ps1 deploy --suffix <suffix> [--change <patch>] [--timeout <seconds>]
#        [--source <git revision>] [--project <project file>]
#   pwsh workshop/deploy/deployment/samples/deploy-revision.ps1 traffic --revision <name> --weight <0-100>
#   pwsh workshop/deploy/deployment/samples/deploy-revision.ps1 rollback --revision <name>
#
#   deploy    builds the Ordering API from the committed code, with <patch> applied
#             when --change is given, pushes the image to the environment's
#             container registry and creates the revision ordering-api--<suffix>.
#             The new revision gets no traffic: first the revision that serves is
#             given 100%, so traffic no longer follows the latest revision.
#   traffic   gives <name> <weight>% of the traffic and the revision that served
#             before it the rest.
#   rollback  gives the revision that served before <name> all the traffic and
#             deactivates <name>.
#
# deploy builds the committed code at HEAD of this repository. --source <git revision>
# builds another commit, read from $DEPLOY_REPOSITORY when it is set. --project names
# the project to build (default src/Ordering.API/Ordering.API.csproj).
# DEPLOY_APP names the container app (default ordering-api). The instructor
# demonstration uses these three to roll out the Catalog API (workshop/demo/README.md).
#
# Every command also takes --resource-group <name> (default $AZURE_RESOURCE_GROUP,
# else rg-software-factory-workshop) and --subscription <id> (default
# $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one).
#
# Prints one result line:
#   DEPLOYED / TRAFFIC / ROLLED BACK   the command did what it says. Exit code 0.
#   NOT SIGNED IN                      the Azure CLI has no signed-in account. Exit code 2.
#   NOT DEPLOYED / TRAFFIC NOT CHANGED / NOT ROLLED BACK
#                                      a step failed; the line says which. Exit code 3.
# A usage error exits 64.
#
# The PowerShell version of deploy-revision.sh: same arguments, output and exit codes.
# It needs the Azure CLI, git and the .NET SDK, as the bash version does, and no tar.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

$repository = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).ProviderPath
Set-Location $repository
if ($env:DEPLOY_REPOSITORY) { $repository = $env:DEPLOY_REPOSITORY }
$app = if ($env:DEPLOY_APP) { $env:DEPLOY_APP } else { 'ordering-api' }
$project = 'app/js/checkout.js'
$sourceRevision = 'HEAD'
$resourceGroup = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$subscription = if ($env:AZURE_SUBSCRIPTION_ID) { $env:AZURE_SUBSCRIPTION_ID } else { '' }
$suffix = ''
$change = ''
$revision = ''
$weight = ''
$timeout = '300'

function Show-Usage {
  Get-Content $PSCommandPath | Select-Object -Skip 8 -First 5 | ForEach-Object { Write-ErrorLine ($_ -replace '^# *', '') }
  exit 64
}

$rest = @($args | ForEach-Object { [string]$_ })
$command = if ($rest.Count -gt 0) { $rest[0] } else { '' }
$rest = @($rest | Select-Object -Skip 1)
if ($command -cnotin 'deploy', 'traffic', 'rollback') { Show-Usage }
while ($rest.Count -gt 0) {
  if ($rest[0] -cnotin '--suffix', '--change', '--revision', '--weight', '--timeout', '--source', '--project', '--resource-group', '--subscription') { Show-Usage }
  if ($rest.Count -lt 2) { Show-Usage }
  switch -CaseSensitive ($rest[0]) {
    '--suffix' { $suffix = $rest[1] }
    '--change' { $change = $rest[1] }
    '--revision' { $revision = $rest[1] }
    '--weight' { $weight = $rest[1] }
    '--timeout' { $timeout = $rest[1] }
    '--source' { $sourceRevision = $rest[1] }
    '--project' { $project = $rest[1] }
    '--resource-group' { $resourceGroup = $rest[1] }
    '--subscription' { $subscription = $rest[1] }
  }
  $rest = @($rest | Select-Object -Skip 2)
}
if ($timeout -notmatch '^[0-9]+$') { Show-Usage }
switch ($command) {
  'deploy' {
    if ($suffix -cnotmatch '^[a-z0-9-]+$') { Show-Usage }
    if ($change) {
      if (-not (Test-Path -PathType Leaf -LiteralPath $change)) { Write-Line "NOT DEPLOYED: the change $change does not exist"; exit 3 }
      $change = (Resolve-Path -LiteralPath $change).ProviderPath
    }
  }
  'traffic' {
    if (-not $revision) { Show-Usage }
    if ($weight -notmatch '^[0-9]+$') { Show-Usage }
    if ([long]$weight -gt 100) { Show-Usage }
  }
  'rollback' { if (-not $revision) { Show-Usage } }
}

$scope = @('--resource-group', $resourceGroup)
if ($subscription) { $scope += @('--subscription', $subscription) }
function Get-AzValue([string[]]$Arguments) { (az @Arguments --output tsv) -join "`n" }
# Passes a tool's output through with LF line endings, as the bash version prints it.
function Write-Through { process { Write-Line "$_" } }
# True when the tool is on the PATH. Otherwise prints a line that names it.
function Test-Tool([string]$Name, [string]$What) {
  if (Get-Command $Name -CommandType Application, ExternalScript -ErrorAction SilentlyContinue) { return $true }
  Write-ErrorLine "deploy-revision: $Name ($What) is not installed"
  $false
}

$signedIn = $false
if (Test-Tool az 'the Azure CLI') {
  az account show --output none *> $null
  $signedIn = $LASTEXITCODE -eq 0
}
if (-not $signedIn) {
  Write-Line "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
}

# Prints the active revision other than $Skip with the most traffic: the one that served before.
function Get-PreviousRevision([string]$Skip) {
  $best = ''
  $most = 0.0
  foreach ($line in @(az containerapp revision list --name $app @scope --query '[?properties.active].[name, properties.trafficWeight]' --output tsv)) {
    $fields = "$line" -split "`t"
    $name = $fields[0]
    if ($name -ceq $Skip -or $name -eq '') { continue }
    $value = 0.0
    if ($fields.Count -gt 1) { [void][double]::TryParse($fields[1], [Globalization.NumberStyles]::Float, [Globalization.CultureInfo]::InvariantCulture, [ref]$value) }
    if ($best -eq '' -or $value -gt $most) { $best = $name; $most = $value }
  }
  $best
}

switch ($command) {
  'deploy' {
    $newRevision = "$app--$suffix"
    $serving = Get-PreviousRevision $newRevision
    if (-not $serving) {
      Write-Line "NOT DEPLOYED: $app in $resourceGroup has no active revision. Run workshop/azure/provision.sh first."
      exit 3
    }

    Write-Line "1/4 $serving keeps 100% of the traffic while $newRevision starts"
    az containerapp ingress traffic set --name $app @scope --revision-weight latest=0 "$serving=100" --output none | Write-Through
    if ($LASTEXITCODE -ne 0) {
      Write-Line "NOT DEPLOYED: could not pin the traffic to $serving"
      exit 3
    }

    $changeName = if ($change) { Split-Path -Leaf $change } else { '' }
    if ($app -ceq 'ordering-api' -and $sourceRevision -ceq 'HEAD' -and $project -ceq 'app/js/checkout.js') {
      Write-Line "2/4 packing the shop$(if ($change) { " with $changeName" })"
    } else {
      Write-Line "2/4 packing $project at $sourceRevision$(if ($change) { " with $changeName" })"
    }
    $sourceDir = Join-Path ([IO.Path]::GetTempPath()) ([IO.Path]::GetRandomFileName())
    New-Item -ItemType Directory $sourceDir | Out-Null
    try {
      if (-not (Test-Tool git 'git')) { Write-Line 'NOT DEPLOYED: could not copy the committed code'; exit 3 }
      $archive = "$sourceDir.zip"
      git -C $repository archive --format=zip --output $archive $sourceRevision
      if ($LASTEXITCODE -ne 0) {
        if ($sourceRevision -ceq 'HEAD') { Write-Line 'NOT DEPLOYED: could not copy the committed code' }
        else { Write-Line "NOT DEPLOYED: $sourceRevision is not a commit of $repository" }
        exit 3
      }
      [IO.Compression.ZipFile]::ExtractToDirectory($archive, $sourceDir)
      Remove-Item -Force $archive
      if ($change) {
        Push-Location $sourceDir
        git init -q
        git apply $change | Write-Through
        $applied = $LASTEXITCODE -eq 0
        Pop-Location
        if (-not $applied) {
          Write-Line "NOT DEPLOYED: $changeName does not apply to the committed code"
          exit 3
        }
      }
      $registry = Get-AzValue (@('acr', 'list') + $scope + @('--query', '[0].name'))
      $server = Get-AzValue (@('acr', 'list') + $scope + @('--query', '[0].loginServer'))
      $image = "$server/${app}:$suffix"
      $loggedIn = $false
      if ($registry) {
        $login = @('acr', 'login', '--name', $registry)
        if ($subscription) { $login += @('--subscription', $subscription) }
        az @login > $null
        $loggedIn = $LASTEXITCODE -eq 0
      }
      if (-not $loggedIn) {
        Write-Line "NOT DEPLOYED: could not sign in to the container registry in $resourceGroup"
        exit 3
      }
      $built = $false
      if (Get-Command shop-image -CommandType Application, ExternalScript -ErrorAction SilentlyContinue) {
        shop-image $sourceDir $project | Write-Through
        $built = $LASTEXITCODE -eq 0
      } else {
        az acr build --registry $registry --image "${app}:$suffix" --file app/container.Dockerfile $sourceDir | Write-Through
        $built = $LASTEXITCODE -eq 0
      }
      if (-not $built) {
        Write-Line "NOT DEPLOYED: the build of $image failed. Its output above says why."
        exit 3
      }
    } finally {
      Remove-Item -Recurse -Force -ErrorAction SilentlyContinue $sourceDir, "$sourceDir.zip"
    }

    Write-Line "3/4 creating $newRevision from $image"
    az containerapp update --name $app @scope --image $image --revision-suffix $suffix --output none | Write-Through
    if ($LASTEXITCODE -ne 0) {
      Write-Line "NOT DEPLOYED: could not create $newRevision"
      exit 3
    }

    Write-Line "4/4 waiting for $newRevision to run (at most $timeout s)"
    $clock = [Diagnostics.Stopwatch]::StartNew()
    while ($true) {
      $running = Get-AzValue (@('containerapp', 'revision', 'show', '--name', $app, '--revision', $newRevision) + $scope + @('--query', 'properties.runningState'))
      if ($running -cin 'Running', 'RunningAtMaxScale') { break }
      if ($running -cin 'Failed', 'Degraded') {
        Write-Line "NOT DEPLOYED: $newRevision is $running. 'az containerapp logs show --name $app --revision $newRevision $($scope -join ' ')' shows why. $serving keeps 100%."
        exit 3
      }
      if ($clock.Elapsed.TotalSeconds -ge [double]$timeout) {
        Write-Line "NOT DEPLOYED: $newRevision is not running after $timeout s (state: $(if ($running) { $running } else { 'unknown' })). $serving keeps 100%."
        exit 3
      }
      Start-Sleep -Seconds 5
    }
    Write-Line "DEPLOYED: $newRevision, image $image, 0% of traffic; $serving keeps 100%"
  }

  'traffic' {
    $serving = Get-PreviousRevision $revision
    if (-not $serving) {
      Write-Line "TRAFFIC NOT CHANGED: no other active revision of $app to share the traffic with"
      exit 3
    }
    $remainder = 100 - [long]$weight
    az containerapp ingress traffic set --name $app @scope --revision-weight "$revision=$weight" "$serving=$remainder" --output none | Write-Through
    if ($LASTEXITCODE -ne 0) {
      Write-Line "TRAFFIC NOT CHANGED: could not give $revision $weight%"
      exit 3
    }
    Write-Line "TRAFFIC: $revision $weight%, $serving $remainder%"
  }

  'rollback' {
    $serving = Get-PreviousRevision $revision
    if (-not $serving) {
      Write-Line "NOT ROLLED BACK: no other active revision of $app to go back to. $revision keeps its traffic."
      exit 3
    }
    az containerapp ingress traffic set --name $app @scope --revision-weight "$serving=100" "$revision=0" --output none | Write-Through
    if ($LASTEXITCODE -ne 0) {
      Write-Line "NOT ROLLED BACK: could not give $serving all the traffic"
      exit 3
    }
    az containerapp revision deactivate --name $app --revision $revision @scope --output none | Write-Through
    if ($LASTEXITCODE -ne 0) {
      Write-Line "ROLLED BACK: $serving 100%, $revision 0% but still active; deactivate it by hand"
      exit 0
    }
    Write-Line "ROLLED BACK: $serving 100%, $revision 0% and deactivated"
  }
}
