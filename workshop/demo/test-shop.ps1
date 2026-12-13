#Requires -Version 7
# Use Git for Windows' Bash, even if WSL also supplies bash.exe.
$bash = if ($IsWindows) {
  Join-Path (Split-Path (Split-Path (Get-Command git.exe).Source)) 'bin/bash.exe'
} else { 'bash' }
& $bash (Join-Path $PSScriptRoot 'test-shop.sh') @args
exit $LASTEXITCODE
