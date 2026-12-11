#Requires -Version 7
# The checkout probe. It asks the live checkout endpoint, POST /api/orders/draft on
# the Ordering API, to price a basket with two products. The faulty revision fails
# on that basket, and the same probe verifies recovery. See workshop/operate/README.md.
#
#   pwsh workshop/operate/mitigation/checks/checkout-probe.ps1
#
# Prints one result line:
#   PASS: POST /api/orders/draft answered 200 <response>   exit 0
#   FAIL: POST /api/orders/draft answered <status> <response>   exit 1
# A missing curl prints "curl: command not found" and exits 127.
#
# ORDERING_API_URL changes the address of the Ordering API (default http://localhost:5224).
#
# The PowerShell version of checkout-probe.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

if (-not (Get-Command curl -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
  Write-ErrorLine 'curl: command not found'
  exit 127
}

$base_url = if ($env:ORDERING_API_URL) { $env:ORDERING_API_URL } else { 'http://localhost:5224' }
$url = "$base_url/api/orders/draft?api-version=1.0"
$basket = '{"buyerId":"probe","items":[{"id":"1","productId":1,"productName":"Workshop mug","unitPrice":10,"oldUnitPrice":10,"quantity":1,"pictureUrl":""},{"id":"2","productId":2,"productName":"Workshop cap","unitPrice":15,"oldUnitPrice":15,"quantity":1,"pictureUrl":""}]}'

$answer = @(curl --silent --max-time 10 -X POST -H 'Content-Type: application/json' `
    --data $basket --write-out '\n%{http_code}' $url)
$status = if ($answer.Count -gt 0) { $answer[-1] } else { '' }
$body = if ($answer.Count -gt 1) { $answer[0..($answer.Count - 2)] -join "`n" } else { '' }
if (-not $status) { $status = '000' }

if ($status -eq '200') {
  Write-Line "PASS: POST /api/orders/draft answered 200 $body"
  exit 0
}
Write-Line "FAIL: POST /api/orders/draft answered $status $body"
exit 1
