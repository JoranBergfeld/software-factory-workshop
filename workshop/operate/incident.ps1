#Requires -Version 7
# Incident records for the Operate lane. An incident record is a Markdown file with
# the same format as a tracker ticket, kept in its own folder so that Intake never
# picks it up. See workshop/operate/README.md.
#
#   pwsh workshop/operate/incident.ps1 open <telemetry folder>     plays the alert; prints the incident's number
#   pwsh workshop/operate/incident.ps1 field <number> <name>       prints a front matter field
#   pwsh workshop/operate/incident.ps1 set-field <number> <name> <value>
#   pwsh workshop/operate/incident.ps1 escalate <number> <author> <label to remove> <what happened> <what was tried> <decision needed>
#   pwsh workshop/operate/incident.ps1 list | show | path | labels | set-labels | comment ...   as in workshop/tracker/tracker.ps1
#
# INCIDENTS_DIR overrides the incidents folder (default workshop/operate/incidents).
# TRACKER_NOW overrides the time stamped on comments.
#
# The PowerShell version of incident.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

# Runs another workshop PowerShell script in its own pwsh, as the bash version runs `bash x.sh`.
# Without -Capture its output passes through. With -Capture it returns the output without the
# trailing newlines, as $(...) does. -Stdin gives the script that text on its standard input.
# $LASTEXITCODE is the script's exit code.
function Invoke-Workshop {
  param([string]$Path, [string[]]$Arguments = @(), [string]$Stdin, [switch]$Capture)
  $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-File', $Path) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.RedirectStandardOutput = $Capture.IsPresent
  $start.RedirectStandardInput = $PSBoundParameters.ContainsKey('Stdin')
  if ($Capture) { $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false) }
  if ($start.RedirectStandardInput) { $start.StandardInputEncoding = [Text.UTF8Encoding]::new($false) }
  $process = [Diagnostics.Process]::Start($start)
  if ($start.RedirectStandardInput) { $process.StandardInput.Write($Stdin); $process.StandardInput.Close() }
  $output = if ($Capture) { $process.StandardOutput.ReadToEnd() }
  $process.WaitForExit()
  $global:LASTEXITCODE = $process.ExitCode
  if ($Capture) { $output.TrimEnd("`n") }
}

function Stop-Incident([string]$Message) {
  Write-ErrorLine "incident: $Message"
  exit 2
}

$here = $PSScriptRoot
$env:TRACKER_DIR = if ($env:INCIDENTS_DIR) { $env:INCIDENTS_DIR } else { Join-Path $here incidents }
$tracker = Join-Path $here '../tracker/tracker.ps1'

function Invoke-Tracker([string[]]$Arguments, [switch]$Capture) {
  Invoke-Workshop $tracker $Arguments -Capture:$Capture
}

# The lines of a ticket file, without the newline at the end of the file.
function Read-Lines([string]$Path) {
  $text = [IO.File]::ReadAllText($Path)
  if ($text.EndsWith("`n")) { $text = $text.Substring(0, $text.Length - 1) }
  , ($text -split "`n")
}

$command = if ($args.Count -gt 0) { [string]$args[0] } else { '' }
$rest = @($args | Select-Object -Skip 1 | ForEach-Object { [string]$_ })

switch ($command) {
  'open' {
    if ($rest.Count -ne 1 -or -not (Test-Path -PathType Leaf "$($rest[0])/alert.json")) {
      Stop-Incident 'usage: open <telemetry folder with an alert.json>'
    }
    $telemetry = $rest[0].TrimEnd('/')
    $alert = Get-Content -Raw "$telemetry/alert.json" | ConvertFrom-Json -DateKind String
    $seed = [IO.Path]::GetTempFileName()
    $text = @(
      '---'
      "title: $($alert.name) on $($alert.service)"
      '---'
      ''
      '## Alert'
      ''
      "- Alert: $($alert.id)"
      "- Fired at: $($alert.firedAt)"
      "- Service: $($alert.service)"
      "- Endpoint: $($alert.endpoint)"
      "- Condition: $($alert.condition)"
      "- Window: $($alert.window.from) to $($alert.window.to)"
      "- Telemetry: ``$telemetry``"
    ) -join "`n"
    [IO.File]::WriteAllText($seed, "$text`n")
    $number = Invoke-Tracker import, $seed -Capture
    $code = $LASTEXITCODE
    Remove-Item -Force $seed
    if ($code -ne 0) { exit 2 }
    Invoke-Tracker set-labels, $number, ready-for-investigation
    Invoke-Workshop $PSCommandPath set-field, $number, telemetry, $telemetry
    Write-Line $number
  }
  'field' {
    if ($rest.Count -ne 2) { Stop-Incident 'usage: field <number> <name>' }
    $path = Invoke-Tracker path, $rest[0] -Capture
    if ($LASTEXITCODE -ne 0) { exit 2 }
    $lines = Read-Lines $path
    if ($lines[0] -ne '---') { exit 0 }
    foreach ($line in $lines | Select-Object -Skip 1) {
      if ($line -eq '---') { break }
      if ($line.StartsWith("$($rest[1]): ")) { Write-Line $line.Substring($rest[1].Length + 2); break }
    }
  }
  'set-field' {
    if ($rest.Count -ne 3) { Stop-Incident 'usage: set-field <number> <name> <value>' }
    $path = Invoke-Tracker path, $rest[0] -Capture
    if ($LASTEXITCODE -ne 0) { exit 2 }
    $name, $value = $rest[1], $rest[2]
    $inside = $false
    $done = $false
    $out = [Collections.Generic.List[string]]::new()
    $lines = Read-Lines $path
    for ($i = 0; $i -lt $lines.Count; $i++) {
      $line = $lines[$i]
      if ($i -eq 0 -and $line -eq '---') { $inside = $true; $out.Add($line); continue }
      if ($inside -and $line.StartsWith("${name}: ")) {
        if (-not $done) { $out.Add("${name}: $value") }
        $done = $true
        continue
      }
      if ($inside -and $line -eq '---') {
        if (-not $done) { $out.Add("${name}: $value") }
        $done = $true
        $inside = $false
      }
      $out.Add($line)
    }
    [IO.File]::WriteAllText("$path.new", ($out -join "`n") + "`n")
    Move-Item -Force "$path.new" $path
  }
  'escalate' {
    if ($rest.Count -ne 6) {
      Stop-Incident 'usage: escalate <number> <author> <label to remove> <what happened> <what was tried> <decision needed>'
    }
    $number, $author, $remove = $rest[0], $rest[1], $rest[2]
    $labels = Invoke-Tracker labels, $number -Capture
    $kept = @($labels -split "`n" | Where-Object { $_ -and $_ -ne $remove -and $_ -ne 'escalate to human' })
    Invoke-Tracker (@('set-labels', $number, 'escalate to human') + $kept)
    $comment = @(
      "Escalated to a human by ``$author``."
      ''
      "What happened: $($rest[3])"
      ''
      "What was tried: $($rest[4])"
      ''
      "Decision needed: $($rest[5])"
    ) -join "`n"
    Invoke-Workshop $tracker comment, $number, $author -Stdin "$comment`n"
  }
  { $_ -in 'list', 'show', 'path', 'labels', 'set-labels', 'comment' } {
    Invoke-Tracker (@($command) + $rest)
    exit $LASTEXITCODE
  }
  default {
    Get-Content $PSCommandPath | Select-Object -Skip 1 -First 12 | ForEach-Object { Write-Line ($_ -replace '^# ?', '') }
    if ($command) { exit 2 }
  }
}
