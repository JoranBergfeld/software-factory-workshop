#Requires -Version 7
# A .NET 11 SDK is installed and satisfies eShop's global.json. The PowerShell version of 10-dotnet.sh.
# dotnet reads global.json from the folder it runs in and fails when no installed SDK matches.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

try { Set-Location -LiteralPath $env:PREFLIGHT_REPO_ROOT -ErrorAction Stop } catch { exit 1 }
if (-not (Get-Command dotnet -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
  $stdout.WriteLine('no .NET 11 SDK that satisfies global.json: dotnet is not on the PATH')
  exit 1
}
$version = "$(& dotnet --version 2>&1 | Select-Object -First 1)"
if ($version -like '11.*') {
  $stdout.WriteLine(".NET SDK $version")
  exit 0
}
$said = if ($version) { $version } else { 'nothing' }
$stdout.WriteLine("no .NET 11 SDK that satisfies global.json. dotnet --version said: $said")
exit 1
