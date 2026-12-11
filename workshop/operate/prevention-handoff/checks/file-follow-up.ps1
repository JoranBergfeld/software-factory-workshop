#Requires -Version 7
# The tracker write action of the prevention handoff. It files one follow-up ticket
# for a recovered incident, on needs-triage, so that it enters Intake.
# See workshop/operate/prevention-handoff/README.md.
#
#   pwsh workshop/operate/prevention-handoff/checks/file-follow-up.ps1 <incident number> <follow-up file>
#
# The follow-up file is the agent's draft: one JSON object with title, summary and
# preventionCriterion. The ticket body is built from the draft and the incident record:
# the incident evidence, the mitigation, the recovery result and the prevention criterion.
#   Exit 0  one ticket filed: recovered becomes follow-up-filed on the incident. Also
#           exit 0, with nothing filed, when the incident already has its follow-up.
#   Exit 1  nothing filed. The recovery check has not passed (REFUSED), or the draft
#           is malformed, in which case recovered becomes escalate to human, with the record.
#   Exit 2  a usage error. Nothing changes.
#
# Files into the Markdown tracker. TRACKER_DIR, INCIDENTS_DIR and TRACKER_NOW pass through.
#
# The PowerShell version of file-follow-up.sh: same arguments, output, exit codes, ticket
# and incident changes. Needs no jq.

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

$operate = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$tracker = [IO.Path]::GetFullPath((Join-Path $operate '../tracker/tracker.ps1'))
$incident = Join-Path $operate incident.ps1
$probe = 'workshop/operate/mitigation/checks/checkout-probe.sh'

function Invoke-Incident([string[]]$Arguments) { Invoke-Workshop $incident $Arguments -Capture }

if ($args.Count -ne 2) { Write-ErrorLine 'usage: file-follow-up.ps1 <incident number> <follow-up file>'; exit 2 }
$number = [string]$args[0]
$draft = [string]$args[1]
$incident_path = Invoke-Incident path, $number
if ($LASTEXITCODE -ne 0) { exit 2 }

# One follow-up per incident, whatever the labels say.
$filed = Invoke-Incident field, $number, follow-up
if ($filed) {
  Write-Line "incident $number already has follow-up ticket $filed. Nothing filed."
  exit 0
}

# Verified recovery is the condition for the follow-up: the label and the recorded result.
$labels = @((Invoke-Incident labels, $number) -split "`n")
if ($labels -cnotcontains 'recovered' -or (Invoke-Incident field, $number, recovery) -cne 'passed') {
  Write-Line "REFUSED: incident $number has no passing recovery check. Nothing filed. Run the recovery check first."
  exit 1
}

# The draft as an object, or $null when the file is not exactly one JSON object.
function Read-Draft {
  try {
    $text = [IO.File]::ReadAllText([IO.Path]::GetFullPath($draft, (Get-Location).Path))
    if (-not $text.Trim()) { return $null }
    $value = ConvertFrom-Json -InputObject $text -DateKind String -NoEnumerate
    if ($value -is [Management.Automation.PSCustomObject]) { $value } else { $null }
  } catch { $null }
}

function Test-Text($Value) { $Value -is [string] -and $Value.Length -gt 0 }

function Get-Field($Object, [string]$Name) {
  if ($null -ne $Object -and $Object.PSObject.Properties[$Name]) { $Object.$Name } else { $null }
}

# Returns one line per rule the draft breaks.
function Test-Draft {
  $d = if (Test-Path -PathType Leaf $draft) { Read-Draft }
  if ($null -eq $d) {
    "the follow-up draft $draft is not one JSON object"
    return
  }
  $fields = 'title', 'summary', 'preventionCriterion'
  $keys = [string[]]@($d.PSObject.Properties.Name)
  [Array]::Sort($keys, [StringComparer]::Ordinal)
  foreach ($key in $keys) { if ($key -cnotin $fields) { "$key is not a field of the follow-up" } }
  foreach ($field in $fields) { if (-not (Test-Text (Get-Field $d $field))) { "$field must be a non-empty string" } }
  $criterion = Get-Field $d preventionCriterion
  if ((Test-Text $criterion) -and -not $criterion.Contains($probe)) {
    "preventionCriterion must name the check that tests it, $probe"
  }
}

$problems = @(Test-Draft | ForEach-Object { $_ -replace "`r", '' })
if ($problems.Count -gt 0) {
  $list = ($problems | ForEach-Object { "- $_" }) -join "`n"
  Invoke-Workshop $incident escalate, $number, prevention-handoff, recovered,
  "the follow-up draft ``$draft`` failed the check of the tracker write action:`n`n$list",
  'the tracker write action read the draft and filed nothing.',
  'write the follow-up by hand, or correct the draft. To file it, replace `escalate to human` with `recovered` and run the action again.'
  Write-Line "incident ${number}: recovered -> escalate to human (follow-up draft failed the check)"
  foreach ($problem in $problems) { Write-Line "  $problem" }
  exit 1
}

# A field of a JSON file as `jq -r '.field // empty'` prints it.
function Get-Value($Object, [string]$Name) {
  $value = Get-Field $Object $Name
  if ($null -eq $value -or $value -eq $false) { return '' }
  ([string]$value) -replace "`r", ''
}

$d = Read-Draft
$telemetry = Invoke-Incident field, $number, telemetry
$diagnosis = Invoke-Incident field, $number, diagnosis
$record = @((Invoke-Incident show, $number) -split "`n")
$tickets = if ($env:TRACKER_DIR) { $env:TRACKER_DIR } else { Join-Path $operate '../tracker/tickets' }
New-Item -ItemType Directory -Force $tickets | Out-Null
$from = [IO.Path]::GetFullPath($tickets, (Get-Location).Path)
$link = [IO.Path]::GetRelativePath($from, [IO.Path]::GetFullPath($incident_path, (Get-Location).Path)) -replace '\\', '/'
$restored = @($record | Where-Object { $_ -cmatch '^Restored .* on .*\.$' }) | Select-Object -Last 1
$recovery = @($record | Where-Object { $_ -cmatch '^PASS: ' }) | Select-Object -Last 1
$alert = @($record | Where-Object { $_.StartsWith('- Alert: ') } | ForEach-Object { $_.Substring(9) }) | Select-Object -First 1
$faulty = @($record | ForEach-Object { if ($_ -cmatch '^Diagnosis: .* fails on revision (.*)\.$') { $Matches[1] } }) | Select-Object -Last 1

$body = [Collections.Generic.List[string]]::new()
$body.AddRange([string[]]@(
    '---'
    "title: $(Get-Value $d title)"
    '---'
    ''
    '## What happened'
    ''
    (Get-Value $d summary)
    ''
    '## Incident evidence'
    ''
    "- Incident record: [incident $number]($link)"
    "- Alert: $alert"
    "- Endpoint: ``$(Invoke-Incident field, $number, endpoint)`` on ``$(Invoke-Incident field, $number, service)``"
    "- Faulty revision: $faulty"
  ))
if ($diagnosis -and (Test-Path -PathType Leaf $diagnosis)) {
  $cited = Get-Content -Raw $diagnosis | ConvertFrom-Json -DateKind String
  $body.Add("- Failing requests: $(@($cited.failingRequests) -join ', ')")
  $body.Add("- Exceptions: $(@($cited.exceptions) -join ', ')")
}
$body.AddRange([string[]]@(
    "- Telemetry: ``$telemetry``"
    "- Diagnosis: ``$diagnosis``"
    ''
    '## Mitigation'
    ''
    "$restored The rollback was approved by relabelling the incident to ``rollback-approved``."
    ''
    '## Recovery result'
    ''
    '```'
    "$recovery"
    '```'
    ''
    '## Prevention criterion'
    ''
    (Get-Value $d preventionCriterion)
  ))
$file = [IO.Path]::GetTempFileName()
try {
  [IO.File]::WriteAllText($file, ($body -join "`n") + "`n")
  $ticket = Invoke-Workshop $tracker import, $file -Capture
  if ($LASTEXITCODE -ne 0) { exit 2 }
} finally {
  Remove-Item -Force $file
}
$kept = @((Invoke-Incident labels, $number) -split "`n" | Where-Object { $_ -and $_ -cne 'recovered' })
Invoke-Workshop $incident (@('set-labels', $number, 'follow-up-filed') + $kept)
Invoke-Workshop $incident set-field, $number, follow-up, $ticket
Invoke-Workshop $incident comment, $number, prevention-handoff -Stdin "Filed follow-up ticket $ticket on ``needs-triage``.`n"
Write-Line "incident ${number}: recovered -> follow-up-filed (ticket $ticket on needs-triage)"
