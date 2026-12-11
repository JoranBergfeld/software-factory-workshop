#Requires -Version 7
# Sample evidence collector for the Azure walkthrough
# (workshop/deploy/rollout-verification/README.md).
#
# Collects health evidence for one revision of ordering-api and writes it to a
# file in the evidence format the README describes. Every part of the evidence
# comes from that revision alone:
#   - the synthetic checkout probe (workshop/azure/checkout-probe.ps1) asks the
#     revision through its own address, which the traffic split does not touch;
#   - the Requests metric in Azure Monitor is filtered on the revision's name,
#     and only time series labelled with that name are counted.
# The evidence names the revision, so the release policy can reject it when it
# is offered for another one.
#
# Usage:
#   pwsh workshop/deploy/rollout-verification/samples/collect-evidence.ps1 --revision <name> --output <file>
#        [--probes <n>] [--settle <seconds>] [--window <minutes>]
#        [--resource-group <name>] [--subscription <id>]
#
#   --revision <name>        the revision, for example ordering-api--note
#   --output <file>          where to write the evidence
#   --probes <n>             how many times to run the probe (default 10)
#   --settle <seconds>       how long to wait after the probes before asking Azure
#                            Monitor, which shows a request after a minute or more (default 120)
#   --window <minutes>       how far back to count requests (default 10)
#   --resource-group <name>  default $AZURE_RESOURCE_GROUP, else rg-software-factory-workshop
#   --subscription <id>      default $AZURE_SUBSCRIPTION_ID, else the Azure CLI's current one
#
# Prints one result line:
#   EVIDENCE       the file is written. Exit code 0. Azure Monitor not answering
#                  is part of the evidence ("requests": null), not an error.
#   NOT SIGNED IN  the Azure CLI has no signed-in account. Exit code 2.
# A usage error exits 64.
#
# ROLLOUT_NOW (an ISO 8601 time in UTC) replaces the current time; the tests use it.
# DEPLOY_APP names another container app (default ordering-api), and DEPLOY_PROBE
# another probe with the checkout probe's options and exit codes, by the path of its
# bash version. The instructor demonstration uses them for the Catalog API
# (workshop/demo/README.md).
# The PowerShell version of collect-evidence.sh: same arguments, output, evidence file
# and exit codes. It reads JSON with ConvertFrom-Json and needs no jq.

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

$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).ProviderPath
Set-Location $root
# DEPLOY_PROBE names the bash version of another probe; this runs the .ps1 beside it.
$probe = Join-Path $root $(if ($env:DEPLOY_PROBE) { $env:DEPLOY_PROBE -replace '\.sh$', '.ps1' } else { 'workshop/azure/checkout-probe.ps1' })
$app = if ($env:DEPLOY_APP) { $env:DEPLOY_APP } else { 'ordering-api' }
$resourceGroup = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$subscription = if ($env:AZURE_SUBSCRIPTION_ID) { $env:AZURE_SUBSCRIPTION_ID } else { '' }
$revision = ''
$output = ''
$probes = '10'
$settle = '120'
$window = '10'

function Show-Usage {
  Write-ErrorLine 'usage: pwsh workshop/deploy/rollout-verification/samples/collect-evidence.ps1 --revision <name> --output <file> [--probes <n>] [--settle <seconds>] [--window <minutes>] [--resource-group <name>] [--subscription <id>]'
  exit 64
}

$rest = @($args | ForEach-Object { [string]$_ })
while ($rest.Count -gt 0) {
  $flag = $rest[0]
  if ($flag -cnotin '--revision', '--output', '--probes', '--settle', '--window', '--resource-group', '--subscription') { Show-Usage }
  if ($rest.Count -lt 2) { Show-Usage }
  $value = $rest[1]
  if ($flag -cin '--probes', '--settle', '--window' -and $value -notmatch '^[0-9]+$') { Show-Usage }
  switch -CaseSensitive ($flag) {
    '--revision' { $revision = $value }
    '--output' { $output = $value }
    '--probes' { $probes = $value }
    '--settle' { $settle = $value }
    '--window' { $window = $value }
    '--resource-group' { $resourceGroup = $value }
    '--subscription' { $subscription = $value }
  }
  $rest = @($rest | Select-Object -Skip 2)
}
if (-not $revision -or -not $output) { Show-Usage }

$scope = @('--resource-group', $resourceGroup)
if ($subscription) { $scope += @('--subscription', $subscription) }
function Get-AzValue([string[]]$Arguments) { (az @Arguments --output tsv) -join "`n" }

if (-not (Get-Command az -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
  Write-ErrorLine 'collect-evidence: az (the Azure CLI) is not installed'
  Write-Line "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
}
az account show --output none *> $null
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT SIGNED IN: run 'az login' and then this command again"
  exit 2
}

# 1. The synthetic checkout probe, against the revision's own address. Each run
#    is one request: a timeout of 0 means no retry.
$passed = 0
for ($i = 0; $i -lt [int]$probes; $i++) {
  $null = Invoke-Workshop $probe (@('--revision', $revision) + $scope + @('--timeout', '0')) -Capture
  if ($LASTEXITCODE -eq 0) { $passed++ }
}
Write-Line "probe: $passed of $probes passed against $revision"

$weightText = Get-AzValue (@('containerapp', 'revision', 'show', '--name', $app, '--revision', $revision) + $scope + @('--query', 'properties.trafficWeight'))
$weight = if ($weightText -match '^[0-9]+$') { [long]$weightText } else { $null }

# 2. Azure Monitor: the Requests metric of this revision, per status code category.
if ([long]$settle -ne 0) {
  Write-Line "waiting $settle s for Azure Monitor to count the probes"
  Start-Sleep -Seconds ([int]$settle)
}
$format = "yyyy-MM-dd'T'HH:mm:ss'Z'"
$culture = [Globalization.CultureInfo]::InvariantCulture
$now = if ($env:ROLLOUT_NOW) { $env:ROLLOUT_NOW } else { [DateTime]::UtcNow.ToString($format, $culture) }
$nowTime = [DateTimeOffset]::Parse($now, $culture, [Globalization.DateTimeStyles]::AssumeUniversal).UtcDateTime
$from = $nowTime.AddMinutes(-[long]$window).ToString($format, $culture)
$appId = Get-AzValue (@('containerapp', 'show', '--name', $app) + $scope + @('--query', 'id'))

# The value of the dimension with this name, compared without case, or $null.
function Get-Dimension($Series, [string]$Name) {
  foreach ($entry in @($Series['metadatavalues'])) {
    if ($entry -is [Collections.IDictionary] -and $entry['name'] -is [Collections.IDictionary] -and
      "$($entry['name']['value'])".ToLowerInvariant() -eq $Name.ToLowerInvariant()) { return $entry['value'] }
  }
  $null
}

$requests = $null
$metrics = az monitor metrics list --resource $appId --metric Requests --aggregation Total --interval PT1M `
  --start-time $from --end-time $now `
  --filter "revisionName eq '$revision' and statusCodeCategory eq '*'" --output json 2> $null
if ($LASTEXITCODE -eq 0) {
  try {
    $answer = ($metrics -join "`n") | ConvertFrom-Json -AsHashtable -DateKind String -Depth 100
    $series = @(foreach ($line in @($answer['value'][0]['timeseries'])) {
        if ($line -isnot [Collections.IDictionary] -or (Get-Dimension $line 'revisionName') -cne $revision) { continue }
        $sum = 0.0
        foreach ($point in @($line['data'])) {
          if ($point -is [Collections.IDictionary] -and $point['total']) { $sum += [double]$point['total'] }
        }
        @{ category = Get-Dimension $line 'statusCodeCategory'; total = [long][Math]::Floor($sum) }
      })
    if ($series.Count -gt 0) {
      function Get-Count([string]$Category) {
        $count = [long]0
        foreach ($entry in $series) { if ($entry.category -ceq $Category) { $count += $entry.total } }
        $count
      }
      $total = [long]0
      foreach ($entry in $series) { $total += $entry.total }
      $requests = [ordered]@{
        from = $from; to = $now; total = $total
        '2xx' = Get-Count '2xx'; '4xx' = Get-Count '4xx'; '5xx' = Get-Count '5xx'
      }
    }
  } catch {
    $requests = $null
  }
}

$evidence = [ordered]@{
  app = $app; revision = $revision; trafficWeight = $weight; collectedAt = $now
  probe = [ordered]@{ runs = [long]$probes; passed = [long]$passed }; requests = $requests
}
$json = ($evidence | ConvertTo-Json -Depth 10) -replace "`r`n", "`n"
[IO.File]::WriteAllText([IO.Path]::GetFullPath($output, $root), "$json`n")

if ($null -eq $requests) {
  Write-Line "EVIDENCE: ${revision}: $passed of $probes probes passed, no request count from Azure Monitor yet; written to $output"
} else {
  Write-Line "EVIDENCE: ${revision}: $passed of $probes probes passed, $($requests['5xx']) of $($requests.total) requests 5xx; written to $output"
}
