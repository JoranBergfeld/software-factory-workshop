#Requires -Version 7
# Sample deploy command for the Deployment lab (workshop/deploy/deployment/README.md).
#
# Rebuilds and restarts the Ordering API in the running AppHost, waits until it
# answers its health endpoint, and asks the checkout endpoint (POST
# /api/orders/draft) for the response the edit should give.
#
# Usage:
#   pwsh workshop/deploy/deployment/samples/deploy-checkout.ps1 --expect <text> [--timeout <seconds>]
#
#   --expect <text>       text the new response contains, for example '"note":"Free delivery on this order"'
#   --timeout <seconds>   how long to wait for the service to become ready (default 180)
#
# Prints the response before the rebuild, then one result line:
#   DEPLOYED      the endpoint returned a response that contains <text>. Exit code 0.
#   STALE         the endpoint is ready but its response does not contain <text>. Exit code 1.
#   NOT DEPLOYED  the rebuild failed, for example because the edit does not compile. Exit code 2.
#   NOT READY     the health endpoint did not answer 200 within the timeout. Exit code 3.
# A usage error exits 64. A missing curl or aspire prints "<tool>: command not found" and exits 127.
#
# ORDERING_API_URL changes the address of the Ordering API (default http://localhost:5224).
#
# The PowerShell version of deploy-checkout.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

# Stops as bash does when a tool is not installed.
function Assert-Tool([string]$Name) {
  if (-not (Get-Command $Name -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
    Write-ErrorLine "${Name}: command not found"
    exit 127
  }
}

$resource = 'ordering-api'
$base_url = if ($env:ORDERING_API_URL) { $env:ORDERING_API_URL } else { 'http://localhost:5224' }
$draft_url = "$base_url/api/orders/draft?api-version=1.0"
$health_url = "$base_url/health"
$null_device = if ($IsWindows) { 'NUL' } else { '/dev/null' }
$expect = ''
$timeout = '180'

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
Assert-Tool aspire

# One basket item. The draft endpoint prices it and stores nothing.
$draft_request = '{"buyerId":"workshop","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""}]}'

function Get-Checkout {
  (curl --silent --max-time 10 -X POST -H 'Content-Type: application/json' --data $draft_request $draft_url) -join "`n"
}

Write-Line "before: $(Get-Checkout)"

Write-Line "rebuilding $resource"
aspire resource $resource rebuild --non-interactive | ForEach-Object { Write-Line $_ }
if ($LASTEXITCODE -ne 0) {
  Write-Line "NOT DEPLOYED: 'aspire resource $resource rebuild' failed. The running service was not changed."
  exit 2
}

Write-Line "waiting for $health_url to answer 200 (at most $timeout s)"
$clock = [Diagnostics.Stopwatch]::StartNew()
while (((curl --silent --output $null_device --max-time 5 --write-out '%{http_code}' $health_url) -join '') -ne '200') {
  if ($clock.Elapsed.TotalSeconds -ge $timeout) {
    Write-Line "NOT READY: $resource did not answer 200 at $health_url within $timeout s"
    exit 3
  }
  Start-Sleep -Seconds 1
}

$response = Get-Checkout
if ($response.Contains($expect)) {
  Write-Line "DEPLOYED: $response"
  exit 0
}
Write-Line "STALE: the response does not contain ${expect}: $response"
exit 1
