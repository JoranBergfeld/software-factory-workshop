#Requires -Version 7
# The diagnosis check. It checks the incident-response agent's diagnosis against the
# incident's captured telemetry, and only then proposes a rollback.
# See workshop/operate/investigation/README.md.
#
#   pwsh workshop/operate/investigation/checks/diagnosis-check.ps1 <incident number> <diagnosis file>
#
# Conclusive, and every citation holds: ready-for-investigation becomes
#   rollback-proposed, and the incident records the endpoint, the active revision
#   and the known-good revision to restore. Exit 0.
# Inconclusive, malformed, or a citation that does not hold: ready-for-investigation
#   becomes escalate to human, with a record of what happened, what was tried and the
#   decision needed. No rollback is proposed. Exit 1.
# Exit 2 is a usage error and changes nothing.
#
# INCIDENTS_DIR and TRACKER_NOW pass through to the incident record.
#
# The PowerShell version of diagnosis-check.sh: same arguments, output, exit codes and
# incident changes. Needs no jq.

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

$incident = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../incident.ps1'))

if ($args.Count -ne 2) { Write-ErrorLine 'usage: diagnosis-check.ps1 <incident number> <diagnosis file>'; exit 2 }
$number = [string]$args[0]
$diagnosis = [string]$args[1]
$null = Invoke-Workshop $incident path, $number -Capture
if ($LASTEXITCODE -ne 0) { exit 2 }
$telemetry = Invoke-Workshop $incident field, $number, telemetry -Capture
if (-not $telemetry -or -not (Test-Path -PathType Leaf "$telemetry/requests.json")) {
  Write-ErrorLine "diagnosis-check: incident $number has no telemetry folder"
  exit 2
}

# The JSON type of a value, named as jq names it.
function Get-JsonType($Value) {
  if ($null -eq $Value) { 'null' }
  elseif ($Value -is [bool]) { 'boolean' }
  elseif ($Value -is [string]) { 'string' }
  elseif ($Value -is [array]) { 'array' }
  elseif ($Value -is [Management.Automation.PSCustomObject]) { 'object' }
  else { 'number' }
}

# A value as jq's string interpolation prints it.
function Format-Value($Value) {
  switch (Get-JsonType $Value) {
    'string' { $Value }
    'null' { 'null' }
    'boolean' { $Value.ToString().ToLowerInvariant() }
    'number' { [string]$Value }
    default { ConvertTo-Json -InputObject $Value -Compress -Depth 100 }
  }
}

# jq's ==: equal values of the same type.
function Test-Same($Left, $Right) {
  $type = Get-JsonType $Left
  if ($type -ne (Get-JsonType $Right)) { return $false }
  switch ($type) {
    'null' { $true }
    'string' { $Left -ceq $Right }
    'boolean' { $Left -eq $Right }
    'number' { $Left -eq $Right }
    default { (Format-Value $Left) -ceq (Format-Value $Right) }
  }
}

# jq's < for the result codes: null sorts below every number.
function Test-Below($Value, [int]$Limit) { (Get-JsonType $Value) -eq 'null' -or ((Get-JsonType $Value) -eq 'number' -and $Value -lt $Limit) }

function Test-Text($Value) { (Get-JsonType $Value) -eq 'string' -and $Value.Length -gt 0 }

function Get-Field($Object, [string]$Name) {
  if ($Object -is [Management.Automation.PSCustomObject] -and $Object.PSObject.Properties[$Name]) { $Object.$Name } else { $null }
}

function Read-JsonArray([string]$Path) {
  , [object[]]@(Get-Content -Raw $Path | ConvertFrom-Json -DateKind String)
}

# The diagnosis as an object, or $null when the file is not exactly one JSON object.
function Read-Diagnosis {
  try {
    $text = [IO.File]::ReadAllText([IO.Path]::GetFullPath($diagnosis, (Get-Location).Path))
    if (-not $text.Trim()) { return $null }
    $value = ConvertFrom-Json -InputObject $text -DateKind String -NoEnumerate
    if ($value -is [Management.Automation.PSCustomObject]) { $value } else { $null }
  } catch { $null }
}

# Returns one line per rule the diagnosis breaks. Returns nothing when every rule holds.
function Test-Diagnosis {
  if (-not (Test-Path -PathType Leaf $diagnosis)) {
    "the diagnosis file $diagnosis does not exist"
    return
  }
  $d = Read-Diagnosis
  if ($null -eq $d) {
    'the diagnosis is not valid JSON: the check expects exactly one JSON object'
    return
  }
  $requests = Read-JsonArray "$telemetry/requests.json"
  $exceptions = Read-JsonArray "$telemetry/exceptions.json"
  $revisions = Read-JsonArray "$telemetry/revisions.json"
  $first_active = @($revisions | Where-Object { $v = Get-Field $_ 'active'; $null -ne $v -and $v -ne $false }) | Select-Object -First 1
  $active = Get-Field $first_active 'revision'
  $fields = 'conclusive', 'service', 'endpoint', 'activeRevision', 'knownGoodRevision', 'failingRequests', 'exceptions', 'rationale', 'question'

  $keys = [string[]]@($d.PSObject.Properties.Name)
  [Array]::Sort($keys, [StringComparer]::Ordinal)
  foreach ($key in $keys) { if ($key -cnotin $fields) { "$key is not a field of the diagnosis" } }
  if ((Get-JsonType (Get-Field $d conclusive)) -ne 'boolean') { 'conclusive must be true or false' }
  if (-not (Test-Text (Get-Field $d rationale))) { 'rationale must be a non-empty string' }
  if ((Get-Field $d conclusive) -ne $true -or (Get-JsonType (Get-Field $d conclusive)) -ne 'boolean') { return }

  foreach ($field in 'service', 'endpoint', 'activeRevision', 'knownGoodRevision') {
    if (-not (Test-Text (Get-Field $d $field))) { "$field must be a non-empty string" }
  }
  $failing = Get-Field $d failingRequests
  $cited_exceptions = Get-Field $d exceptions
  if ((Get-JsonType $failing) -ne 'array' -or $failing.Count -eq 0) { 'failingRequests must cite at least one request' }
  if ((Get-JsonType $cited_exceptions) -ne 'array' -or $cited_exceptions.Count -eq 0) {
    'exceptions must cite at least one exception that links to a failing request'
  }
  $endpoint = Get-Field $d endpoint
  $service = Get-Field $d service
  $active_cited = Get-Field $d activeRevision
  $good = Get-Field $d knownGoodRevision
  $failing = if ((Get-JsonType $failing) -eq 'array') { $failing } else { @() }
  $cited_exceptions = if ((Get-JsonType $cited_exceptions) -eq 'array') { $cited_exceptions } else { @() }

  foreach ($id in $failing) {
    $request = $requests | Where-Object { Test-Same (Get-Field $_ id) $id } | Select-Object -First 1
    if ($null -eq $request) { "$(Format-Value $id) is not a request in the telemetry"; continue }
    if (Test-Below (Get-Field $request resultCode) 500) {
      "$(Format-Value $id) answered $(Format-Value (Get-Field $request resultCode)), which is not a failure"
    }
    if (-not (Test-Same (Get-Field $request endpoint) $endpoint)) {
      "$(Format-Value $id) is on $(Format-Value (Get-Field $request endpoint)), not $(Format-Value $endpoint)"
    }
    if (-not (Test-Same (Get-Field $request service) $service)) {
      "$(Format-Value $id) is on $(Format-Value (Get-Field $request service)), not $(Format-Value $service)"
    }
    if (-not (Test-Same (Get-Field $request revision) $active_cited)) {
      "$(Format-Value $id) was served by $(Format-Value (Get-Field $request revision)), not $(Format-Value $active_cited)"
    }
  }

  $operations = @($requests | Where-Object { $request_id = Get-Field $_ id; @($failing | Where-Object { Test-Same $_ $request_id }).Count -gt 0 } |
      ForEach-Object { Get-Field $_ operationId })
  foreach ($id in $cited_exceptions) {
    $exception = $exceptions | Where-Object { Test-Same (Get-Field $_ id) $id } | Select-Object -First 1
    if ($null -eq $exception) { "$(Format-Value $id) is not an exception in the telemetry"; continue }
    $operation = Get-Field $exception operationId
    if (@($operations | Where-Object { Test-Same $_ $operation }).Count -eq 0) {
      "$(Format-Value $id) does not belong to any cited failing request"
    }
  }

  if ((Test-Text $active_cited) -and -not (Test-Same $active_cited $active)) {
    "activeRevision $active_cited is not the active revision, $(Format-Value $active)"
  }
  if (Test-Text $good) {
    $served = @($requests | Where-Object { (Test-Same (Get-Field $_ revision) $good) -and (Test-Same (Get-Field $_ endpoint) $endpoint) })
    $codes = @($served | ForEach-Object { Get-Field $_ resultCode } | Where-Object { (Get-JsonType $_) -eq 'number' })
    if (Test-Same $good $active) { "$good is not known-good: it is the active revision" }
    elseif (@($revisions | Where-Object { Test-Same (Get-Field $_ revision) $good }).Count -eq 0) {
      "$good is not known-good: it is not in the revision history"
    }
    elseif (@($codes | Where-Object { $_ -ge 500 }).Count -gt 0) {
      "$good is not known-good: it answered $(Format-Value $endpoint) with a status of 500 or more"
    }
    elseif (@($codes | Where-Object { $_ -ge 200 -and $_ -lt 300 }).Count -eq 0) {
      "$good is not known-good: the telemetry has no successful request to $(Format-Value $endpoint) on it"
    }
  }
}

# A field of the diagnosis as `jq -r '.field // empty'` prints it.
function Get-Value([string]$Name) {
  $value = Get-Field (Read-Diagnosis) $Name
  if ($null -eq $value -or $value -eq $false) { return '' }
  (Format-Value $value) -replace "`r", ''
}

$problems = @(Test-Diagnosis | ForEach-Object { $_ -replace "`r", '' })

function Invoke-Escalation([string]$Happened, [string]$Decision) {
  Invoke-Workshop $incident escalate, $number, investigation, ready-for-investigation, $Happened,
  "the incident-response agent read the captured telemetry in ``$telemetry`` and wrote ``$diagnosis``. The diagnosis check compared it with the telemetry and proposed no rollback.",
  "$Decision To investigate again, replace ``escalate to human`` with ``ready-for-investigation``."
}

if ($problems.Count -gt 0) {
  $list = ($problems | ForEach-Object { "- $_" }) -join "`n"
  Invoke-Escalation "the diagnosis failed the diagnosis check:`n`n$list" 'trace the alert by hand, or correct the diagnosis and run the check again.'
  Write-Line "incident ${number}: ready-for-investigation -> escalate to human (diagnosis check failed)"
  foreach ($problem in $problems) { Write-Line "  $problem" }
  exit 1
}

if ((Get-Value conclusive) -cne 'true') {
  $question = Get-Value question
  if (-not $question) { $question = 'decide what caused the alert and which recovery action to take.' }
  Invoke-Escalation "the agent found the evidence inconclusive: $(Get-Value rationale)" $question
  Write-Line "incident ${number}: ready-for-investigation -> escalate to human (inconclusive)"
  exit 1
}

$service = Get-Value service
$endpoint = Get-Value endpoint
$active = Get-Value activeRevision
$good = Get-Value knownGoodRevision

$kept = @((Invoke-Workshop $incident labels, $number -Capture) -split "`n" | Where-Object { $_ -and $_ -cne 'ready-for-investigation' })
Invoke-Workshop $incident (@('set-labels', $number, 'rollback-proposed') + $kept)
Invoke-Workshop $incident set-field, $number, service, $service
Invoke-Workshop $incident set-field, $number, endpoint, $endpoint
Invoke-Workshop $incident set-field, $number, active-revision, $active
Invoke-Workshop $incident set-field, $number, known-good-revision, $good
Invoke-Workshop $incident set-field, $number, diagnosis, $diagnosis
$d = Read-Diagnosis
$comment = @(
  "Diagnosis: ``$endpoint`` on ``$service`` fails on revision $active."
  ''
  Get-Value rationale
  ''
  "Failing requests: $(@($d.failingRequests) -join ', ')"
  ''
  "Exceptions: $(@($d.exceptions) -join ', ')"
  ''
  "Telemetry: ``$telemetry``. Diagnosis: ``$diagnosis``."
  ''
  "Proposed mitigation: restore $good on $service."
  ''
  'To approve, a person replaces `rollback-proposed` with `rollback-approved`.'
) -join "`n"
Invoke-Workshop $incident comment, $number, investigation -Stdin "$comment`n"
Write-Line "incident ${number}: ready-for-investigation -> rollback-proposed (restore $good on $service)"
