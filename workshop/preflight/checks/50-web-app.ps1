#Requires -Version 7
# The shop answers on port 5045. The PowerShell version of 50-web-app.sh.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())
$stderr = New-LineWriter ([Console]::OpenStandardError())

$url = 'http://localhost:5045/'
$waitTimeout = if ($env:PREFLIGHT_WAIT_TIMEOUT) { [int]$env:PREFLIGHT_WAIT_TIMEOUT } else { 30 }

function Test-Tool([string]$Name) {
  [bool](Get-Command $Name -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)
}

function Get-Answer {
  $nowhere = if ($IsWindows) { 'NUL' } else { '/dev/null' }
  $code = "$(& curl --silent --output $nowhere --max-time 10 --write-out '%{http_code}' $url 2> $null)"
  if (-not $code) { '000' } else { $code }
}

if ((Get-Answer) -eq '200') {
  $stdout.WriteLine("the shop answered 200 at $url (it was already running)")
  exit 0
}

if (Test-Tool shop-serve) {
  & shop-serve start
  if ($LASTEXITCODE -ne 0) {
    $stdout.WriteLine('the shop did not start: shop-serve start failed')
    exit 1
  }
  & shop-serve wait 2>&1 | ForEach-Object { $stderr.WriteLine($_) }
  $status = Get-Answer
  & shop-serve stop
} else {
  if (-not (Test-Tool node)) {
    $stdout.WriteLine('the shop did not start: node is not on the PATH')
    exit 1
  }
  $serve = Join-Path $env:PREFLIGHT_REPO_ROOT 'app/serve.mjs'
  $errFile = Join-Path ([IO.Path]::GetTempPath()) 'shop-serve.err'
  # -WindowStyle exists only on Windows PowerShell. Linux and macOS reject it.
  if ($IsWindows) {
    $process = Start-Process -FilePath node -ArgumentList $serve -PassThru -WindowStyle Hidden -RedirectStandardError $errFile
  } else {
    $process = Start-Process -FilePath node -ArgumentList $serve -PassThru -RedirectStandardError $errFile
  }
  $deadline = [DateTime]::UtcNow.AddSeconds($waitTimeout)
  $status = Get-Answer
  while ($status -ne '200' -and [DateTime]::UtcNow -lt $deadline) {
    Start-Sleep -Seconds 1
    $status = Get-Answer
  }
  if ($process -and -not $process.HasExited) { Stop-Process -Id $process.Id -Force -ErrorAction SilentlyContinue }
}

if ($status -ne '200') {
  $got = if ($status) { $status } else { 'nothing' }
  $stdout.WriteLine("the shop did not answer 200 at $url (got $got)")
  exit 1
}
$stdout.WriteLine("the shop answered 200 at $url")
