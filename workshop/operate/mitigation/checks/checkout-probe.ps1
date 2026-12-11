#Requires -Version 7
# The checkout probe. The PowerShell version of checkout-probe.sh.
# SHOP_URL is the origin (default http://localhost:5045). ORDERING_API_URL is
# the same setting. A command named shop-smoke on the PATH replaces the browser check.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

if ($env:SHOP_URL) {
} elseif ($env:ORDERING_API_URL) {
  $env:SHOP_URL = $env:ORDERING_API_URL
} else {
  $env:SHOP_URL = 'http://localhost:5045'
}

if (Get-Command shop-smoke -CommandType Application, ExternalScript -ErrorAction SilentlyContinue) {
  & shop-smoke
  exit $LASTEXITCODE
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
& node (Join-Path $root 'app/smoke.mjs')
exit $LASTEXITCODE
