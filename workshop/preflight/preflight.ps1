#Requires -Version 7
# Preflight: says whether this dev container is fit for the labs. The PowerShell
# version of preflight.sh, with the same lines and exit codes.
# Run from anywhere inside the dev container: pwsh workshop/preflight/preflight.ps1
#
# Runs every PowerShell script in checks/ in name order and prints one line per check:
#   PASS <check>: <message>
#   FAIL <check>: <message>
#   SKIP <check>: <message>
# Exits 0 when no check fails and 1 otherwise. README.md describes each check
# and how to add one.
#
# A check is a PowerShell script named <number>-<check>.ps1, next to its Bash version
# <number>-<check>.sh. The last line it writes to standard output is its message. Its
# exit code is its result: 0 is PASS, 77 is SKIP (the check does not apply here),
# anything else is FAIL. What it writes to standard error goes to
# <details folder>/<check>.txt, where the details folder is $PREFLIGHT_DETAILS_DIR, or
# workshop-preflight in the temporary folder when that is not set.

# Lines go out as UTF-8 with LF endings, the bytes the bash version writes.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

# Runs a script with its standard output and standard error in files and returns its
# exit code. Files and not pipes, so that a process the check leaves running, such as
# the AppHost, cannot hold preflight up.
function Invoke-Logged([string]$Path, [string]$Out, [string]$Err) {
  $arguments = '-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', ('"' + $Path + '"')
  $process = Start-Process -FilePath ([Environment]::ProcessPath) -ArgumentList $arguments -NoNewWindow -PassThru `
    -RedirectStandardOutput $Out -RedirectStandardError $Err
  $null = $process.Handle
  $process.WaitForExit()
  $process.ExitCode
}

$here = $PSScriptRoot
$env:PREFLIGHT_REPO_ROOT = [IO.Path]::GetFullPath((Join-Path $here '../..'))

$detailsDir = $env:PREFLIGHT_DETAILS_DIR
if (-not $detailsDir) {
  $temporary = if ($env:TMPDIR) { $env:TMPDIR } else { [IO.Path]::GetTempPath() }
  $detailsDir = Join-Path $temporary 'workshop-preflight'
}
$null = New-Item -ItemType Directory -Force -Path $detailsDir

$outputFile = (New-TemporaryFile).FullName
$failed = 0
$scripts = Get-ChildItem -LiteralPath (Join-Path $here 'checks') -File |
  Where-Object Extension -EQ '.ps1' | Sort-Object Name
foreach ($script in $scripts) {
  $name = $script.BaseName -replace '^[^-]*-', ''
  $details = Join-Path $detailsDir "$name.txt"
  $status = Invoke-Logged $script.FullName $outputFile $details
  $lines = @(Get-Content -LiteralPath $outputFile -Encoding utf8)
  $message = if ($lines.Count -gt 0) { $lines[-1] } else { '' }
  switch ($status) {
    0 { $stdout.WriteLine("PASS ${name}: $message") }
    77 { $stdout.WriteLine("SKIP ${name}: $message") }
    default {
      if ((Get-Item -LiteralPath $details).Length -gt 0) { $message = "$message. Details: $details" }
      $stdout.WriteLine("FAIL ${name}: $message")
      $failed = 1
    }
  }
}
Remove-Item -LiteralPath $outputFile -Force
exit $failed
