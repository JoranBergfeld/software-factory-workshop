#Requires -Version 7
# The hosted review lane: the CodeQL CLI is installed with its query pack for C#, so a
# scan needs no download. Skips when the hosted-review lane is off in workshop/config.yml.
# The PowerShell version of 80-scanner.sh.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

& (Join-Path $env:PREFLIGHT_REPO_ROOT 'workshop/preflight/lane-on.ps1') hosted-review
if ($LASTEXITCODE -ne 0) {
  $stdout.WriteLine('the hosted-review lane is off in workshop/config.yml')
  exit 77
}
$version = ''
if (Get-Command codeql -CommandType Application, ExternalScript -ErrorAction SilentlyContinue) {
  $version = (& codeql version --format=terse) -join "`n"
  if ($LASTEXITCODE -ne 0) { $version = '' }
}
if (-not $version) {
  $stdout.WriteLine('the CodeQL CLI is not on the PATH, or codeql version failed')
  exit 1
}
if (-not (@(& codeql resolve qlpacks) -cmatch '^codeql/csharp-queries ')) {
  $stdout.WriteLine("CodeQL $version has no codeql/csharp-queries pack: rebuild the container from the published image")
  exit 1
}
$stdout.WriteLine("CodeQL $version has the codeql/csharp-queries pack")
