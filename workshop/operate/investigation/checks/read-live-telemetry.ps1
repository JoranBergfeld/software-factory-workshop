#Requires -Version 7
# The live telemetry reader: the Azure variant of read-telemetry.ps1, for the Azure
# walkthrough in workshop/operate/README.md (section Optional). It reads the 5xx alert
# from Azure Monitor, the requests and exceptions of ordering-api from Application
# Insights and its revisions from Azure Container Apps. It changes nothing in Azure.
#
#   pwsh workshop/operate/investigation/checks/read-live-telemetry.ps1 <folder> alert
#   pwsh workshop/operate/investigation/checks/read-live-telemetry.ps1 <folder> requests [--failed] [--endpoint <endpoint>] [--revision <revision>]
#   pwsh workshop/operate/investigation/checks/read-live-telemetry.ps1 <folder> exceptions [--operation <operation id>] [--revision <revision>]
#   pwsh workshop/operate/investigation/checks/read-live-telemetry.ps1 <folder> revisions
#
# alert writes <folder>/alert.json from the latest firing of the checkout-5xx alert
#   rule and prints it. NO ALERT (exit 1) means the rule has not fired in the last day.
# The other kinds need <folder>/alert.json. They read the requests, exceptions and
#   revisions from two hours before the alert window up to now, write them to
#   requests.json, exceptions.json and revisions.json in <folder>, and print them as
#   read-telemetry.ps1 does, with the same filters. The folder then holds what the agent
#   read, and the diagnosis check compares its citations with it.
# A revision is named as in workshop/operate/revisions/: checkout-3 for the Container Apps
#   revision ordering-api--checkout-3. Each request and exception carries the revision
#   that served it, from the service.version that checkout-revision.ps1 sets.
# Exit 2 is a usage error, or a folder with no alert.json.
#
# AZURE_RESOURCE_GROUP (default rg-software-factory-workshop) and AZURE_SUBSCRIPTION_ID
# choose the environment. Needs az; a missing az prints "az: command not found" and exits 127.
#
# The PowerShell version of read-live-telemetry.sh: same arguments, output, files and exit codes. Needs no jq.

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

$here = $PSScriptRoot
$app = 'ordering-api'
$insights = 'appi-eshop'
$rule = 'checkout-5xx'
$resource_group = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$subscription = if ($env:AZURE_SUBSCRIPTION_ID) { $env:AZURE_SUBSCRIPTION_ID } else { '' }
$env:AZURE_EXTENSION_USE_DYNAMIC_INSTALL = 'yes_without_prompt'
$reader = Join-Path $here read-telemetry.ps1

function Stop-Usage {
  Get-Content $PSCommandPath | Select-Object -Skip 6 -First 4 | ForEach-Object { Write-ErrorLine ($_ -replace '^# ?', 'usage: ') }
  exit 2
}

# A time stamp as jq's todate prints it.
function Format-Time([DateTimeOffset]$Time) {
  $Time.UtcDateTime.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [Globalization.CultureInfo]::InvariantCulture)
}

# Removes the fraction of a second and writes +00:00 as Z, as the bash version's sub() calls do.
function Format-Stamp([string]$Stamp) {
  ([regex]'\.[0-9]+').Replace($Stamp, '', 1) -replace '\+00:00$', 'Z'
}

# Writes JSON as jq prints it: two spaces of indentation and a newline at the end.
function Write-Json([string]$Path, $Value) {
  [IO.File]::WriteAllText($Path, (ConvertTo-Json -InputObject $Value -Depth 100) + "`n")
}

# Runs az and returns its output as one string. $LASTEXITCODE is az's exit code.
function Invoke-Az {
  ((az @args) -join "`n")
}

if ($args.Count -lt 2) { Stop-Usage }
$folder = ([string]$args[0]) -replace '/$', ''
$kind = [string]$args[1]
$rest = @($args | Select-Object -Skip 2 | ForEach-Object { [string]$_ })
if ($kind -cnotin 'alert', 'requests', 'exceptions', 'revisions') { Stop-Usage }
if (-not (Get-Command az -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
  Write-ErrorLine 'az: command not found'
  exit 127
}

$scope = @('--resource-group', $resource_group)
if ($subscription) { $scope += @('--subscription', $subscription) }

if ($kind -eq 'alert') {
  if ($rest.Count -ne 0) { Stop-Usage }
  if (-not $subscription) { $subscription = (Invoke-Az account show --query id --output tsv) -replace "`r", '' }
  $alerts = Invoke-Az rest --method get --url "https://management.azure.com/subscriptions/$subscription/providers/Microsoft.AlertsManagement/alerts?api-version=2019-05-05-preview&targetResourceGroup=$resource_group&timeRange=1d"
  if ($LASTEXITCODE -ne 0) { exit 2 }
  $fired = @(($alerts | ConvertFrom-Json -DateKind String).value | Where-Object {
      $_.properties.essentials.alertRule.ToLowerInvariant().EndsWith("/$rule")
    })
  if ($fired.Count -eq 0) {
    Write-Line "NO ALERT: the $rule alert rule in $resource_group has not fired in the last day. Alerts take a few minutes after the failures; run this again."
    exit 1
  }
  $latest = [Linq.Enumerable]::OrderBy([object[]]$fired, [Func[object, string]] { param($a) [string]$a.properties.essentials.startDateTime }, [StringComparer]::Ordinal)
  $latest = [Linq.Enumerable]::Last($latest)
  $essentials = $latest.properties.essentials
  $firedAt = Format-Stamp $essentials.startDateTime
  $at = [DateTimeOffset]::Parse($firedAt, [Globalization.CultureInfo]::InvariantCulture)
  $alert = [ordered]@{
    id               = ($latest.id -split '/')[-1]
    name             = 'Checkout 5xx'
    severity         = $essentials.severity
    service          = 'ordering-api'
    endpoint         = 'POST /api/orders/draft'
    condition        = '3 or more responses with a status of 500 to 599 within 5 minutes'
    firedAt          = $firedAt
    window           = [ordered]@{ from = (Format-Time $at.AddSeconds(-300)); to = $firedAt }
    monitorCondition = $essentials.monitorCondition
    source           = 'azure'
  }
  New-Item -ItemType Directory -Force $folder | Out-Null
  Write-Json "$folder/alert.json" $alert
  Invoke-Workshop $reader $folder, alert
  exit $LASTEXITCODE
}

if (-not (Test-Path -PathType Leaf "$folder/alert.json")) {
  Write-ErrorLine "read-live-telemetry: $folder has no alert.json. Read the alert first: $PSCommandPath $folder alert"
  exit 2
}
$from = (Get-Content -Raw "$folder/alert.json" | ConvertFrom-Json -DateKind String).window.from
$start = Format-Time ([DateTimeOffset]::Parse($from, [Globalization.CultureInfo]::InvariantCulture).AddSeconds(-7200))
$end = Format-Time ([DateTimeOffset]::UtcNow)

# Returns the rows of an Application Insights query as an array of objects.
function Invoke-Query([string]$Query) {
  $answer = Invoke-Az monitor app-insights query --app $insights @scope --analytics-query $Query `
    --start-time $start --end-time $end --output json
  if ($LASTEXITCODE -ne 0) { exit 2 }
  $table = ($answer | ConvertFrom-Json -DateKind String).tables[0]
  $rows = foreach ($row in $table.rows) {
    $record = [ordered]@{}
    for ($i = 0; $i -lt $table.columns.Count; $i++) { $record[$table.columns[$i].name] = $row[$i] }
    [pscustomobject]$record
  }
  , [object[]]@($rows)
}

$revision_of = 'iif(isempty(application_Version), cloud_RoleInstance, application_Version)'
$requests = Invoke-Query @"
requests
| where cloud_RoleName == '$app'
| extend verb = tostring(split(name, ' ')[0]), path = tostring(parse_url(url).Path)
| project timestamp, id, operationId = operation_Id, service = cloud_RoleName, revision = $revision_of,
  endpoint = strcat(verb, ' ', path), resultCode = toint(resultCode), durationMs = toint(duration), basketItems = int(null)
| order by timestamp asc
"@
$exceptions = Invoke-Query @"
exceptions
| where cloud_RoleName == '$app'
| project timestamp, id = itemId, operationId = operation_Id, service = cloud_RoleName, revision = $revision_of,
  type, message = iif(isempty(outerMessage), innermostMessage, outerMessage), method = iif(isempty(method), '-', method)
| order by timestamp asc
"@
$listed = Invoke-Az containerapp revision list --name $app @scope --all --output json
if ($LASTEXITCODE -ne 0) { exit 2 }
$revisions = [object[]]@(foreach ($item in @($listed | ConvertFrom-Json -DateKind String)) {
    $name = $item.name
    if ($name.StartsWith("$app--")) { $name = $name.Substring("$app--".Length) }
    $weight = $item.properties.trafficWeight
    [pscustomobject][ordered]@{
      revision        = $name
      service         = $app
      deployedAt      = Format-Stamp $item.properties.createdTime
      rolloutClosedAt = $null
      retiredAt       = $null
      active          = (($weight ?? 0) -gt 0)
    }
  })

Write-Json "$folder/requests.json" $requests
Write-Json "$folder/exceptions.json" $exceptions
Write-Json "$folder/revisions.json" $revisions
Invoke-Workshop $reader (@($folder, $kind) + $rest)
exit $LASTEXITCODE
