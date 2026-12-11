#Requires -Version 7
# The Docker daemon of the dev container answers. The PowerShell version of 30-docker.sh.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

$answers = $false
if (Get-Command docker -CommandType Application, ExternalScript -ErrorAction SilentlyContinue) {
  & docker info *> $null
  $answers = $LASTEXITCODE -eq 0
}
if (-not $answers) {
  $stdout.WriteLine('the Docker daemon in the container does not answer (docker info failed)')
  exit 1
}
$stdout.WriteLine('the Docker daemon answers')
