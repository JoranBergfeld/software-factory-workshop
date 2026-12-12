#Requires -Version 7
# Checks the greenfield reviews module. The PowerShell version of reviews-api-check.sh.
# REVIEWS_MODULE names the file (default app/js/reviews.js).

$ErrorActionPreference = 'Stop'
$root = (Resolve-Path (Join-Path $PSScriptRoot '../../..')).Path
if (-not $env:REVIEWS_MODULE) { $env:REVIEWS_MODULE = Join-Path $root 'app/js/reviews.js' }
& node (Join-Path $root 'workshop/greenfield/checks/reviews-check.mjs')
exit $LASTEXITCODE
