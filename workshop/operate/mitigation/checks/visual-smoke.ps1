#Requires -Version 7
# Browser smoke check for the deployed shop. The PowerShell version of visual-smoke.sh.
# SHOP_URL is the deployed origin (default http://127.0.0.1:5045).

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).Path
& node (Join-Path $root 'app/smoke.mjs')
exit $LASTEXITCODE
