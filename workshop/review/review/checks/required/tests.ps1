#Requires -Version 7
# The tests check. The checks runner runs it in a checkout of the candidate's revision.
# It passes when the tests pass. The PowerShell version of tests.sh.
#
# The checkpoint runs the shop's logic tests with node --test. They need no build.
# REVIEW_TESTS_COMMAND replaces the command. As in tests.sh, it is split into words
# at spaces and run as it is.

. (Join-Path $PSScriptRoot ../../../common.ps1)
$command = if ($env:REVIEW_TESTS_COMMAND) { $env:REVIEW_TESTS_COMMAND } else { 'node --test app/js/catalog.test.js app/js/basket.test.js app/js/checkout.test.js app/js/orders.test.js' }
Write-Line "running: $command"
$words = @($command -split '\s+' | Where-Object { $_ -ne '' })
if (-not (Get-Command -Name $words[0] -ErrorAction Ignore)) {
  Write-Line "The tests check needs $($words[0]), and $($words[0]) is not installed or not on the PATH."
  exit 127
}
exit (Invoke-Program -Program $words[0] -Arguments @($words | Select-Object -Skip 1)).Code
