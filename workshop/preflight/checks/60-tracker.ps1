#Requires -Version 7
# The hosted tracker chosen in workshop setup answers: its token lists one ticket.
# Skips for the Markdown tracker, which needs no token. Reads workshop/config.yml, or
# the file WORKSHOP_CONFIG names, and asks the tracker through tracker.ps1 probe.
# The PowerShell version of 60-tracker.sh.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())
$stderr = New-LineWriter ([Console]::OpenStandardError())

$config = $env:WORKSHOP_CONFIG
if (-not $config) { $config = Join-Path $env:PREFLIGHT_REPO_ROOT 'workshop/config.yml' }
$tracker = 'markdown'
if (Test-Path -LiteralPath $config -PathType Leaf) {
  $tracker = [IO.File]::ReadAllLines($config) | ForEach-Object { $_.Replace("`r", '') } |
    Where-Object { $_.StartsWith('tracker: ') } | Select-Object -First 1 | ForEach-Object { $_.Substring(9) }
}
if (-not $tracker -or $tracker -eq 'markdown') {
  $stdout.WriteLine('the Markdown tracker needs no token')
  exit 77
}

# The tracker's output goes through files and not pipes, as preflight.ps1 runs its checks.
$out = (New-TemporaryFile).FullName
$err = (New-TemporaryFile).FullName
$trackerScript = Join-Path $env:PREFLIGHT_REPO_ROOT 'workshop/tracker/tracker.ps1'
$process = Start-Process -FilePath ([Environment]::ProcessPath) -NoNewWindow -PassThru `
  -ArgumentList '-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $trackerScript + '"'), 'probe' `
  -RedirectStandardOutput $out -RedirectStandardError $err
$null = $process.Handle
$process.WaitForExit()
$item = [IO.File]::ReadAllText($out).TrimEnd("`n").Replace("`r", '')
$errors = [IO.File]::ReadAllText($err)
Remove-Item -LiteralPath $out, $err -Force
if ($process.ExitCode -eq 0) {
  $stdout.WriteLine("the $tracker token lists ticket $item")
  exit 0
}
$stderr.Write($errors)
$lines = @($errors.Replace("`r", '').TrimEnd("`n").Split("`n"))
$stdout.WriteLine(($lines[-1] -replace '^tracker: ', ''))
exit 1
