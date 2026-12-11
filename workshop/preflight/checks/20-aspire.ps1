#Requires -Version 7
# The Aspire CLI is installed. The PowerShell version of 20-aspire.sh.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

$version = ''
if (Get-Command aspire -CommandType Application, ExternalScript -ErrorAction SilentlyContinue) {
  $version = "$(& aspire --version 2> $null | Select-Object -First 1)"
}
if (-not $version) {
  $stdout.WriteLine('the Aspire CLI is not on the PATH, or aspire --version failed')
  exit 1
}
$stdout.WriteLine("Aspire CLI $version")
