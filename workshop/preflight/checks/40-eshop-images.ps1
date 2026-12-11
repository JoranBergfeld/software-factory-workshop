#Requires -Version 7
# Every image the eShop AppHost needs is in the Docker daemon of the dev container.
# The PowerShell version of 40-eshop-images.sh.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

$docker = [bool](Get-Command docker -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)
$count = 0
$missing = ''
foreach ($line in [IO.File]::ReadAllLines((Join-Path $env:PREFLIGHT_REPO_ROOT '.devcontainer/eshop-images.txt'))) {
  $image = $line.Trim()
  if ($image -eq '' -or $image.StartsWith('#')) { continue }
  $count++
  $present = $false
  if ($docker) {
    & docker image inspect $image *> $null
    $present = $LASTEXITCODE -eq 0
  }
  if (-not $present) { $missing = "$missing $image" }
}

if ($missing) {
  $stdout.WriteLine("missing from the container's Docker daemon:$missing. Load them with: bash .devcontainer/load-eshop-images.sh")
  exit 1
}
$stdout.WriteLine("all $count eShop images are in the container's Docker daemon")
