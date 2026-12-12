#Requires -Version 7
# Node.js 20 or newer is installed. The PowerShell version of 10-node.sh.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

if (-not (Get-Command node -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
  $stdout.WriteLine('Node.js 20 or newer is required. node is not on the PATH')
  exit 1
}
$version = "$(& node --version 2>&1 | Select-Object -First 1)"
if ($version -match '^v2[0-9]\.') {
  $stdout.WriteLine("Node.js $version")
  exit 0
}
$said = if ($version) { $version } else { 'nothing' }
$stdout.WriteLine("Node.js 20 or newer is required. node --version said: $said")
exit 1
