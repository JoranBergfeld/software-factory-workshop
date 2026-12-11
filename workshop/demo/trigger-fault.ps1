#Requires -Version 7
# Triggers the prepared checkout fault in the demo environment, for the instructor
# demonstration (workshop/demo/README.md). The instructor runs it after the rollout has
# closed the work issue, so the incident is separate from the deploy.
#
#   pwsh workshop/demo/trigger-fault.ps1 [--resource-group <name>] [--subscription <id>] [--requests <n>]
#
# 1. It deploys the prepared faulty revision checkout-3 of ordering-api with
#    workshop/azure/checkout-revision.ps1 deploy. That command's own probe sends a basket
#    of one product, which checkout-3 prices, so the deploy passes.
# 2. It sends the Operate lab's checkout probe, a basket of two products, to the Azure
#    address <n> times (default 3, the threshold of the checkout-5xx alert). checkout-3
#    answers 500 each time.
# The alert fires a few minutes later, and its action group starts the Operate workflow.
#
# Prints one result line:
#   FAULT          checkout-3 serves and <n> checkout requests failed. Exit code 0.
#   NOT TRIGGERED  the deploy failed, or a request did not fail. Exit code 1.
# A usage error exits 64. AZURE_RESOURCE_GROUP and AZURE_SUBSCRIPTION_ID are the defaults.
#
# The PowerShell version of trigger-fault.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

# Runs another workshop PowerShell script in its own pwsh, as the bash version runs
# `bash x.sh`. Without -Capture its output passes through. With -Capture it returns the
# output without the trailing newlines, as $(...) does. $LASTEXITCODE is its exit code.
function Invoke-Workshop {
  param([string]$Path, [string[]]$Arguments = @(), [switch]$Capture)
  $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-File', $Path) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.RedirectStandardOutput = $Capture.IsPresent
  if ($Capture) { $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false) }
  [Console]::Out.Flush()
  $process = [Diagnostics.Process]::Start($start)
  $output = if ($Capture) { $process.StandardOutput.ReadToEnd() }
  $process.WaitForExit()
  $global:LASTEXITCODE = $process.ExitCode
  if ($Capture) { $output.TrimEnd("`n") }
}

Set-Location (Join-Path $PSScriptRoot ../..)
[Environment]::CurrentDirectory = (Get-Location).Path
$azure = @()
$requests = '3'

function Stop-Usage {
  Write-ErrorLine 'usage: workshop/demo/trigger-fault.ps1 [--resource-group <name>] [--subscription <id>] [--requests <n>]'
  exit 64
}

$arguments = @($args | ForEach-Object { [string]$_ })
for ($i = 0; $i -lt $arguments.Count; $i++) {
  switch -CaseSensitive ($arguments[$i]) {
    { $_ -in '--resource-group', '--subscription' } {
      if ($i + 1 -ge $arguments.Count) { Stop-Usage }
      $azure += @($arguments[$i], $arguments[$i + 1])
      $i++
    }
    '--requests' {
      if ($i + 1 -ge $arguments.Count) { Stop-Usage }
      $requests = $arguments[++$i]
    }
    default { Stop-Usage }
  }
}
if ($requests -notmatch '^[0-9]+$' -or $requests -ceq '0') { Stop-Usage }
$count = [int]$requests

Write-Line '1/2 deploying the prepared faulty revision checkout-3'
Invoke-Workshop workshop/azure/checkout-revision.ps1 (@('deploy', 'checkout-3') + $azure)
if ($LASTEXITCODE -ne 0) {
  Write-Line 'NOT TRIGGERED: checkout-3 did not deploy'
  exit 1
}

$url = Invoke-Workshop workshop/azure/checkout-probe.ps1 (@('--print-url') + $azure) -Capture
if ($LASTEXITCODE -ne 0) {
  Write-Line 'NOT TRIGGERED: ordering-api has no address'
  exit 1
}
Write-Line "2/2 sending $count checkout requests with two products to $url"
$failed = 0
$saved = $env:ORDERING_API_URL
$env:ORDERING_API_URL = $url
for ($n = 0; $n -lt $count; $n++) {
  Invoke-Workshop workshop/operate/mitigation/checks/checkout-probe.ps1
  if ($LASTEXITCODE -ne 0) { $failed++ }
}
$env:ORDERING_API_URL = $saved

if ($failed -lt $count) {
  Write-Line "NOT TRIGGERED: $failed of $count checkout requests failed. Is checkout-3 taking the traffic?"
  exit 1
}
Write-Line "FAULT: checkout-3 serves ordering-api, and $failed of $count checkout requests answered 500. The checkout-5xx alert fires within about five minutes."
exit 0
