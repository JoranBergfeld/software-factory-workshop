#Requires -Version 7
# Running the AppHost serves the eShop web app. The PowerShell version of 50-web-app.sh.
# If the web app already answers, the check passes and leaves the AppHost running.
# Otherwise it starts the AppHost, asks again, and stops the AppHost.
#
# The first start in a new container restores eShop's NuGet packages and builds
# it, which takes minutes. PREFLIGHT_START_TIMEOUT and PREFLIGHT_WAIT_TIMEOUT
# change the two limits below. Both are in seconds.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())
$stderr = New-LineWriter ([Console]::OpenStandardError())

$url = 'http://localhost:5045/'
$startTimeout = if ($env:PREFLIGHT_START_TIMEOUT) { [int]$env:PREFLIGHT_START_TIMEOUT } else { 1200 }
$waitTimeout = if ($env:PREFLIGHT_WAIT_TIMEOUT) { [int]$env:PREFLIGHT_WAIT_TIMEOUT } else { 600 }

function Test-Tool([string]$Name) {
  [bool](Get-Command $Name -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)
}

function Get-Answer {
  $nowhere = if ($IsWindows) { 'NUL' } else { '/dev/null' }
  "$(& curl --silent --output $nowhere --max-time 10 --write-out '%{http_code}' $url 2> $null)"
}

# Runs a command with a time limit, like timeout(1), and writes what it prints to
# standard error. Its output goes through files and not pipes, so that the AppHost it
# leaves running cannot hold the check up. Returns its exit code, or 124 when it ran
# longer than the limit.
function Invoke-WithTimeout([int]$Seconds, [string]$Name, [string[]]$Arguments) {
  $command = Get-Command $Name -CommandType Application, ExternalScript | Select-Object -First 1
  $file = $command.Source
  if ($command.CommandType -eq 'ExternalScript') {
    $Arguments = @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $file + '"')) + $Arguments
    $file = [Environment]::ProcessPath
  }
  $out = (New-TemporaryFile).FullName
  $err = (New-TemporaryFile).FullName
  $process = Start-Process -FilePath $file -ArgumentList $Arguments -NoNewWindow -PassThru `
    -RedirectStandardOutput $out -RedirectStandardError $err
  $null = $process.Handle
  if ($process.WaitForExit($Seconds * 1000)) {
    $code = $process.ExitCode
  } else {
    $process.Kill($true)
    $process.WaitForExit()
    $code = 124
  }
  $stderr.Write([IO.File]::ReadAllText($out))
  $stderr.Write([IO.File]::ReadAllText($err))
  Remove-Item -LiteralPath $out, $err -Force
  $code
}

function Invoke-ToStandardError([string]$Name, [string[]]$Arguments) {
  & $Name @Arguments 2>&1 | ForEach-Object { $stderr.WriteLine("$_") }
}

if (-not (Test-Tool curl)) {
  $stdout.WriteLine("curl is not on the PATH, so the check cannot ask $url")
  exit 1
}
if ((Get-Answer) -eq '200') {
  $stdout.WriteLine("the web app answered 200 at $url (the AppHost was already running)")
  exit 0
}

try { Set-Location -LiteralPath $env:PREFLIGHT_REPO_ROOT -ErrorAction Stop } catch { exit 1 }
# The AppHost serves the web app on plain HTTP at port 5045 only when this is set.
$env:ESHOP_USE_HTTP_ENDPOINTS = '1'

if (-not (Test-Tool aspire)) {
  $stdout.WriteLine('the AppHost did not start: the Aspire CLI is not on the PATH')
  exit 1
}
$started = Invoke-WithTimeout $startTimeout aspire @('start', '--non-interactive')
if ($started -ne 0) {
  Invoke-ToStandardError aspire @('stop', '--non-interactive')
  $stdout.WriteLine("the AppHost did not start: aspire start exited $started (124 means it ran longer than $startTimeout s)")
  exit 1
}

# aspire wait returns when the web app is healthy, when it failed to start, or
# after the limit. The answer to the request below decides the check.
Invoke-ToStandardError aspire @('wait', 'webapp', '--timeout', "$waitTimeout", '--non-interactive')
$status = Get-Answer
Invoke-ToStandardError aspire @('stop', '--non-interactive')

if ($status -ne '200') {
  $stdout.WriteLine("the web app did not answer 200 at $url after the AppHost started (got $status, waited at most $waitTimeout s)")
  exit 1
}
$stdout.WriteLine("the web app answered 200 at $url")
