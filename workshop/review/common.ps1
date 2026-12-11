#Requires -Version 7
# Shared by the PowerShell versions of the Build and Review scripts. Dot-source it:
#   . (Join-Path $PSScriptRoot ../common.ps1)
#
# The scripts write their lines with Write-Line and Write-ErrorLine, so every line ends
# in LF and is UTF-8 without a BOM on every system, as the bash versions write them.
# They call other workshop scripts through Invoke-Workshop, which runs the .ps1 in a
# new PowerShell 7 process: the same arguments, standard input and exit code as the
# bash versions use with `bash <script>.sh`.

$script:Utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $script:Utf8
$OutputEncoding = $script:Utf8

function Write-Line([string]$Text = '') {
  [Console]::Out.Write($Text + "`n")
}

function Write-ErrorLine([string]$Text = '') {
  [Console]::Error.Write($Text + "`n")
}

# Runs a program and waits for it. Returns an object with Code, its exit code, and
# Output, its standard output as one string when -Capture is given. Without -Capture the
# output goes where this script's output goes, and -Silent drops it. -NoErrors drops
# standard error, which otherwise goes where this script's goes. -InputText is written
# to its standard input, which it otherwise shares with this script.
function Invoke-Program {
  param(
    [Parameter(Mandatory)][string]$Program,
    [string[]]$Arguments = @(),
    [string]$InputText,
    [switch]$Capture,
    [switch]$Silent,
    [switch]$NoErrors,
    [string]$WorkingDirectory
  )
  # Find the program on the PATH as PowerShell does. Process.Start on Windows looks in
  # the system folder first, where bash is WSL's and not Git's. On Windows a file runs
  # only when its extension is in PATHEXT, so a file without one, such as a bash
  # stand-in, is passed over, and a <name>.ps1 beside it runs with PowerShell 7.
  $runnable = @($env:PATHEXT -split ';' | Where-Object { $_ })
  $found = Get-Command -Name $Program -CommandType Application, ExternalScript -ErrorAction Ignore |
    Where-Object { $_.CommandType -eq 'ExternalScript' -or -not $IsWindows -or [IO.Path]::GetExtension($_.Source) -in $runnable } |
    Select-Object -First 1
  $script = $null
  if ($found.CommandType -eq 'ExternalScript') {
    # pwsh -File would split an argument such as --allow-tool=shell(git:*) at its colon,
    # so the script and its arguments travel in the environment and -Command runs it.
    $script = $found.Source
    $Program = (Get-Process -Id $PID).Path
  } elseif ($found) {
    $Program = $found.Source
  }
  $start = [Diagnostics.ProcessStartInfo]::new($Program)
  if ($script) {
    $start.Environment['WORKSHOP_INVOKE_SCRIPT'] = $script
    $start.Environment['WORKSHOP_INVOKE_ARGUMENTS'] = ConvertTo-Json -Compress -InputObject @($Arguments)
    foreach ($argument in @('-NoLogo', '-NoProfile', '-Command',
        '$a = @([string[]](ConvertFrom-Json -InputObject $env:WORKSHOP_INVOKE_ARGUMENTS) | Where-Object { $null -ne $_ }); & $env:WORKSHOP_INVOKE_SCRIPT @a; exit $LASTEXITCODE')) {
      $start.ArgumentList.Add($argument)
    }
  } else {
    foreach ($argument in $Arguments) { $start.ArgumentList.Add($argument) }
  }
  $start.UseShellExecute = $false
  if ($WorkingDirectory) { $start.WorkingDirectory = $WorkingDirectory }
  $giveInput = $PSBoundParameters.ContainsKey('InputText')
  if ($giveInput) {
    $start.RedirectStandardInput = $true
    $start.StandardInputEncoding = $script:Utf8
  }
  if ($Capture -or $Silent) {
    $start.RedirectStandardOutput = $true
    $start.StandardOutputEncoding = $script:Utf8
  }
  if ($NoErrors) {
    $start.RedirectStandardError = $true
    $start.StandardErrorEncoding = $script:Utf8
  }
  [Console]::Out.Flush()
  # A program that cannot start gets bash's exit code for a command it cannot run.
  try {
    $process = [Diagnostics.Process]::Start($start)
  } catch {
    [Console]::Error.Write("$Program`: cannot run: $($_.Exception.InnerException.Message ?? $_.Exception.Message)`n")
    return [pscustomobject]@{ Code = 126; Output = '' }
  }
  $errors = if ($NoErrors) { $process.StandardError.ReadToEndAsync() }
  $output = if ($Capture -or $Silent) { $process.StandardOutput.ReadToEndAsync() }
  if ($giveInput) {
    $process.StandardInput.Write($InputText)
    $process.StandardInput.Close()
  }
  $process.WaitForExit()
  $text = if ($output) { $output.Result } else { '' }
  if ($errors) { $null = $errors.Result }
  [pscustomobject]@{ Code = $process.ExitCode; Output = $(if ($Capture) { $text } else { '' }) }
}

# Runs another workshop script, given as the path of its .ps1, with PowerShell 7.
function Invoke-Workshop {
  param(
    [Parameter(Mandatory)][string]$Script,
    [string[]]$Arguments = @(),
    [string]$InputText,
    [switch]$Capture,
    [switch]$Silent,
    [switch]$NoErrors
  )
  $pass = @{} + $PSBoundParameters
  $pass.Remove('Script')
  $pass['Program'] = (Get-Process -Id $PID).Path
  $pass['Arguments'] = @('-NoLogo', '-NoProfile', '-File', $Script) + $Arguments
  Invoke-Program @pass
}

# Splits text into its lines, without carriage returns, as `while read` sees them.
# Writes one line at a time: wrap the call in @() to index or count the lines.
function Get-Lines([string]$Text) {
  if ([string]::IsNullOrEmpty($Text)) { return }
  $lines = $Text.Replace("`r", '').Split("`n")
  $count = if ($lines[-1] -eq '') { $lines.Count - 1 } else { $lines.Count }
  for ($i = 0; $i -lt $count; $i++) { $lines[$i] }
}

# Text as `$(...)` keeps it: without the newlines at its end.
function Get-Trimmed([string]$Text) {
  $Text.TrimEnd("`n")
}

# The first seven characters of a revision.
function Get-Short([string]$Revision) {
  $Revision.Substring(0, [Math]::Min(7, $Revision.Length))
}

# Labels joined as "a, b, c".
function Join-Labels([string[]]$Labels) {
  ($Labels | Where-Object { $null -ne $_ }) -join ', '
}

# A path in the temporary folder that does not exist yet.
function New-TemporaryPath {
  Join-Path ([IO.Path]::GetTempPath()) ('ws.' + [IO.Path]::GetRandomFileName())
}

function Get-FileDigest([string]$Path) {
  'sha256:' + (Get-FileHash -Algorithm SHA256 -LiteralPath $Path).Hash.ToLowerInvariant()
}

function Get-TextDigest([string]$Text) {
  $bytes = [Security.Cryptography.SHA256]::HashData($script:Utf8.GetBytes($Text))
  'sha256:' + [Convert]::ToHexString($bytes).ToLowerInvariant()
}

# The current time as the tracker stamps it, or TRACKER_NOW.
function Get-Now {
  if ($env:TRACKER_NOW) { $env:TRACKER_NOW } else { [DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'") }
}

# Runs git and returns its exit code and its standard output.
function Invoke-Git {
  param([string[]]$Arguments, [switch]$NoErrors, [switch]$Silent)
  $pass = @{ Program = 'git'; Arguments = $Arguments; Capture = -not $Silent; Silent = [bool]$Silent; NoErrors = [bool]$NoErrors }
  Invoke-Program @pass
}

# Reads one JSON value. -DateKind String, where PowerShell has it, keeps text that looks
# like a date as text.
function ConvertFrom-JsonText([string]$Text) {
  $options = @{ AsHashtable = $true; NoEnumerate = $true; ErrorAction = 'Stop' }
  if ((Get-Command ConvertFrom-Json).Parameters.ContainsKey('DateKind')) { $options['DateKind'] = 'String' }
  $Text | ConvertFrom-Json @options
}

# The value of "<name>: " lines in text, joined by newlines, as `sed -n 's/^<name>: //p'` prints them.
function Get-Field([string[]]$Lines, [string]$Name) {
  $prefix = "${Name}: "
  (@($Lines | Where-Object { $_.StartsWith($prefix, [StringComparison]::Ordinal) } | ForEach-Object { $_.Substring($prefix.Length) })) -join "`n"
}

# Runs a PowerShell command given as text, such as REVIEW_COVERAGE_COMMAND, and writes
# its output. True when it ran without an error and a program it ran exited 0.
function Invoke-CommandText([string]$Command) {
  $errorsBefore = $global:Error.Count
  $global:LASTEXITCODE = 0
  try {
    Invoke-Expression $Command | ForEach-Object { Write-Line "$_" }
  } catch {
    Write-ErrorLine "$_"
    return $false
  }
  $global:LASTEXITCODE -eq 0 -and $global:Error.Count -eq $errorsBefore
}
