#Requires -Version 7
# The Azure lane: az account show succeeds, which means the Azure CLI is signed in.
# Skips when the azure lane is off in workshop/config.yml. The PowerShell version of 70-azure.sh.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

& (Join-Path $env:PREFLIGHT_REPO_ROOT 'workshop/preflight/lane-on.ps1') azure
if ($LASTEXITCODE -ne 0) {
  $stdout.WriteLine('the azure lane is off in workshop/config.yml')
  exit 77
}
if (-not (Get-Command az -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
  $stdout.WriteLine('the Azure CLI, az, is not on the PATH')
  exit 1
}
$subscription = (& az account show --query name --output tsv) -join "`n"
if ($LASTEXITCODE -ne 0) {
  $stdout.WriteLine('az account show failed: sign in with az login --use-device-code')
  exit 1
}
$stdout.WriteLine("the Azure CLI is signed in to $subscription")
