#Requires -Version 7
# The tests check. The checks runner runs it in a checkout of the candidate's revision.
# It passes when the tests pass. The PowerShell version of tests.sh.
#
# The checkpoint runs the Catalog functional tests, the tests of the service the seeded
# changes touch. They start PostgreSQL in a container, so Docker has to be running.
# REVIEW_TESTS_COMMAND replaces the command, for another service or for the tests of
# this checkpoint. As in tests.sh, it is split into words at spaces and run as it is.

. (Join-Path $PSScriptRoot ../../../common.ps1)
$command = if ($env:REVIEW_TESTS_COMMAND) { $env:REVIEW_TESTS_COMMAND } else { 'dotnet test --project tests/Catalog.FunctionalTests/Catalog.FunctionalTests.csproj' }
Write-Line "running: $command"
$words = @($command -split '\s+' | Where-Object { $_ -ne '' })
if (-not (Get-Command -Name $words[0] -ErrorAction Ignore)) {
  Write-Line "The tests check needs $($words[0]), and $($words[0]) is not installed or not on the PATH."
  exit 127
}
exit (Invoke-Program -Program $words[0] -Arguments @($words | Select-Object -Skip 1)).Code
