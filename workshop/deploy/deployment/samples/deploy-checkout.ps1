#Requires -Version 7
# Sample deploy command for the Deployment lab (workshop/deploy/deployment/README.md).
#
# Publishes the shop snapshot that app/serve.mjs is serving, waits until the
# site answers /health, and asks POST /api/orders/draft for the response the
# edit should give. There is no compile step.
#
# Usage:
#   pwsh workshop/deploy/deployment/samples/deploy-checkout.ps1 --expect <text> [--timeout <seconds>]
#
#   --expect <text>       text the new response contains, for example '"note":"Free delivery on this order"'
#   --timeout <seconds>   how long to wait for the site to become ready (default 30)
#
# Prints the response before the publish, then one result line:
#   DEPLOYED      the endpoint returned a response that contains <text>. Exit code 0.
#   STALE         the endpoint is ready but its response does not contain <text>. Exit code 1.
#   NOT DEPLOYED  publishing the snapshot failed. Exit code 2.
#   NOT READY     /health did not answer 200 within the timeout. Exit code 3.
# A usage error exits 64. A missing curl prints "curl: command not found" and exits 127.
#
# A stale response or a site that is not ready is retried: the command publishes
# again, up to Deploy's retry limit in workshop/escalation/limits.yml, and prints a
# "retrying" line before each retry. A failed publish is not retried.
#
# SHOP_URL changes the address of the site (default http://localhost:5045).
# ORDERING_API_URL is the same setting.
# LIMITS_FILE passes through to workshop/escalation/limit.ps1.
#
# The PowerShell version of deploy-checkout.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

function Assert-Tool([string]$Name) {
  if (-not (Get-Command $Name -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
    Write-ErrorLine "${Name}: command not found"
    exit 127
  }
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
$base_url = if ($env:SHOP_URL) { $env:SHOP_URL } elseif ($env:ORDERING_API_URL) { $env:ORDERING_API_URL } else { 'http://localhost:5045' }
$draft_url = "$base_url/api/orders/draft?api-version=1.0"
$health_url = "$base_url/health"
$null_device = if ($IsWindows) { 'NUL' } else { '/dev/null' }
$expect = ''
$timeout = '30'

function Stop-Usage {
  Write-ErrorLine 'usage: pwsh workshop/deploy/deployment/samples/deploy-checkout.ps1 --expect <text> [--timeout <seconds>]'
  exit 64
}

for ($i = 0; $i -lt $args.Count; $i += 2) {
  switch -CaseSensitive ([string]$args[$i]) {
    '--expect' { if ($i + 1 -ge $args.Count) { Stop-Usage }; $expect = [string]$args[$i + 1] }
    '--timeout' { if ($i + 1 -ge $args.Count) { Stop-Usage }; $timeout = [string]$args[$i + 1] }
    default { Stop-Usage }
  }
}
if (-not $expect) { Stop-Usage }
if ($timeout -notmatch '^[0-9]+$') { Stop-Usage }
$timeout = [int]$timeout

Assert-Tool curl

$draft_request = '{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'

function Get-Checkout {
  (curl --silent --max-time 10 -X POST -H 'Content-Type: application/json' --data $draft_request $draft_url) -join "`n"
}

function Publish-Shop {
  if (Get-Command shop-publish -CommandType Application, ExternalScript -ErrorAction SilentlyContinue) {
    & shop-publish | Out-Null
  } else {
    Assert-Tool node
    & node (Join-Path $root 'app/publish.mjs') | Out-Null
  }
  if ($null -eq $LASTEXITCODE) { return 0 }
  return $LASTEXITCODE
}

$limitOutput = (& ([Environment]::ProcessPath) -NoLogo -NoProfile -File (Join-Path $PSScriptRoot '../../../escalation/limit.ps1') deploy) -join "`n"
if ($LASTEXITCODE -ne 0) { exit 2 }
$retries = [int]$limitOutput
$tries = 0

Write-Line "before: $(Get-Checkout)"

# Publishes, waits for the health endpoint and asks the checkout route once.
function Invoke-DeployOnce {
  Write-Line 'publishing the shop'
  $published = Publish-Shop
  if ($published -ne 0) {
    $script:reason = 'publishing the shop failed. The running site was not changed.'
    $script:result = "NOT DEPLOYED: $script:reason"
    return 2
  }

  Write-Line "waiting for $health_url to answer 200 (at most $timeout s)"
  $clock = [Diagnostics.Stopwatch]::StartNew()
  while (((curl --silent --output $null_device --max-time 5 --write-out '%{http_code}' $health_url) -join '') -ne '200') {
    if ($clock.Elapsed.TotalSeconds -ge $timeout) {
      $script:reason = "the shop did not answer 200 at $health_url within $timeout s"
      $script:result = "NOT READY: $script:reason"
      return 3
    }
    Start-Sleep -Seconds 1
  }

  $response = Get-Checkout
  if ($response.Contains($expect)) {
    $script:reason = $response
    $script:result = "DEPLOYED: $response"
    return 0
  }
  $script:reason = "the response does not contain ${expect}: $response"
  $script:result = "STALE: $script:reason"
  return 1
}

while ($true) {
  $code = Invoke-DeployOnce
  if ($code -in 1, 3 -and $tries -lt $retries) {
    $tries++
    Write-Line "retrying ($tries of $retries): $script:reason"
    continue
  }
  Write-Line $script:result
  exit $code
}
