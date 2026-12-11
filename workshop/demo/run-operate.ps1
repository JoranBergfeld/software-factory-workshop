#Requires -Version 7
# Runs Operate on one checkout alert for the instructor demonstration.
# The PowerShell version of run-operate.sh, which describes the steps. See
# workshop/demo/README.md.
#
#   pwsh workshop/demo/run-operate.ps1 open
#   pwsh workshop/demo/run-operate.ps1 agent <investigate|mitigate|hand-off>
#   pwsh workshop/demo/run-operate.ps1 apply <investigate|mitigate|hand-off>
#
# Exit 0 when the step did its work or had nothing to do, 1 when GitHub or a command
# failed, 2 for a usage error.
#
# Needs gh, az (signed in) and, for agent, copilot. It does not need jq. The environment
# variables are those of run-operate.sh.

. (Join-Path $PSScriptRoot ../review/common.ps1)

$here = $PSScriptRoot -replace '\\', '/'
$root = ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot ../..))) -replace '\\', '/'
# Paths in the comments are relative to the repository, as the run's artifact holds them.
try {
  Set-Location -LiteralPath $root -ErrorAction Stop
  [Environment]::CurrentDirectory = $root
} catch { exit 2 }
$operate = 'workshop/operate'
$tracker = "$root/workshop/tracker/tracker.ps1"
$runs = if ($env:DEMO_OPERATE_RUNS_DIR) { $env:DEMO_OPERATE_RUNS_DIR } else { "$operate/runs" }
$temporary = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } elseif ($env:TMPDIR) { $env:TMPDIR } else { [IO.Path]::GetTempPath().TrimEnd('\', '/') }
$work = if ($env:DEMO_WORK_DIR) { $env:DEMO_WORK_DIR } else { "$temporary/demo-operate" }
$policy = if ($env:DEMO_ROLLBACK_POLICY) { $env:DEMO_ROLLBACK_POLICY } else { "$here/policy/rollback-policy.yml" }
$folder = "$runs/azure-checkout-5xx"
# The alert rule the Operate lab's live telemetry reader reads: the incident class.
$incidentClass = 'checkout-5xx'

function Exit-Usage {
  Write-ErrorLine 'usage: run-operate.sh open | agent <investigate|mitigate|hand-off> | apply <investigate|mitigate|hand-off>'
  exit 2
}

$step = if ($args.Count -ge 1) { [string]$args[0] } else { '' }
$phase = if ($args.Count -ge 2) { [string]$args[1] } else { '' }
switch -CaseSensitive ($step) {
  'open' { if ($args.Count -ne 1) { Exit-Usage } }
  { $_ -cin @('agent', 'apply') } {
    if ($args.Count -ne 2) { Exit-Usage }
    if ($phase -cnotin @('investigate', 'mitigate', 'hand-off')) { Exit-Usage }
  }
  default { Exit-Usage }
}

$number = ''

# ---------------------------------------------------------------------------
# Files and text.

function Read-Text([string]$Path) {
  [IO.File]::ReadAllText($Path).Replace("`r", '')
}

function Write-Text([string]$Path, [string]$Text) {
  [IO.File]::WriteAllText($Path, $Text, [Text.UTF8Encoding]::new($false))
}

# Lines as a file holds them: each followed by a newline.
function Join-Text([string[]]$Lines) {
  if (-not $Lines -or $Lines.Count -eq 0) { return '' }
  ($Lines -join "`n") + "`n"
}

# Text as `$(cat file)` gives it, or '' when the file does not exist.
function Read-Value([string]$Path) {
  if (Test-Path -LiteralPath $Path -PathType Leaf) { Get-Trimmed (Read-Text $Path) } else { '' }
}

# Lines without the blank lines at their start.
function Get-FromFirstText([string[]]$Lines) {
  $lines = @($Lines)
  $first = 0
  while ($first -lt $lines.Count -and $lines[$first] -eq '') { $first++ }
  for ($i = $first; $i -lt $lines.Count; $i++) { $lines[$i] }
}

# The lines after "## Comments" in a record.
function Get-Comments([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
  $found = $false
  foreach ($line in @(Get-Lines (Read-Text $Path))) {
    if ($found) { $line }
    if ($line -ceq '## Comments') { $found = $true }
  }
}

function Get-Value($Object, [string[]]$Keys) {
  foreach ($key in $Keys) {
    if ($null -eq $Object -or $Object -isnot [Collections.IDictionary] -or -not $Object.Contains($key)) { return $null }
    $Object = $Object[$key]
  }
  $Object
}

# ---------------------------------------------------------------------------
# Programs.

# Runs a workshop script, given as the path of its .ps1. Its standard output and error
# go where this script's go, unless:
#   -Capture   returns standard output, as $(...) does
#   -Merge     returns standard output followed by standard error, as $(... 2>&1) does
#   -Silent    drops standard output
# Returns an object with Code and Output.
function Invoke-Script {
  param(
    [Parameter(Mandatory)][string]$Script,
    [string[]]$Arguments = @(),
    [string]$InputText,
    [switch]$Capture,
    [switch]$Merge,
    [switch]$Silent
  )
  $start = [Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-File', $Script) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.WorkingDirectory = $root
  $utf8 = [Text.UTF8Encoding]::new($false)
  $giveInput = $PSBoundParameters.ContainsKey('InputText')
  if ($giveInput) { $start.RedirectStandardInput = $true; $start.StandardInputEncoding = $utf8 }
  if ($Capture -or $Merge -or $Silent) { $start.RedirectStandardOutput = $true; $start.StandardOutputEncoding = $utf8 }
  if ($Merge) { $start.RedirectStandardError = $true; $start.StandardErrorEncoding = $utf8 }
  [Console]::Out.Flush()
  [Console]::Error.Flush()
  $process = [Diagnostics.Process]::Start($start)
  $output = if ($start.RedirectStandardOutput) { $process.StandardOutput.ReadToEndAsync() }
  $errors = if ($start.RedirectStandardError) { $process.StandardError.ReadToEndAsync() }
  if ($giveInput) {
    $process.StandardInput.Write($InputText)
    $process.StandardInput.Close()
  }
  $process.WaitForExit()
  $text = ''
  if ($Merge) {
    $text = $output.Result
    if ($text -ne '' -and -not $text.EndsWith("`n")) { $text += "`n" }
    $text += $errors.Result
  } elseif ($Capture) {
    $text = $output.Result
  } elseif ($output) {
    $null = $output.Result
  }
  [pscustomobject]@{ Code = $process.ExitCode; Output = $text }
}

# Runs gh, or copilot, as PowerShell finds it on the PATH. Its standard output goes where
# this script's goes, unless -Capture returns it or -Silent drops it. Returns an object
# with Code and Output.
function Invoke-Tool {
  param([Parameter(Mandatory)][string]$Name, [string[]]$Arguments = @(), [switch]$Capture, [switch]$Silent, [switch]$NoErrors)
  [Console]::Out.Flush()
  $global:LASTEXITCODE = 0
  try {
    if ($NoErrors) { $lines = @(& $Name @Arguments 2> $null) } else { $lines = @(& $Name @Arguments) }
    $code = $global:LASTEXITCODE
  } catch {
    if (-not $NoErrors) { Write-ErrorLine "run-operate: ${Name}: $_" }
    return [pscustomobject]@{ Code = 127; Output = '' }
  }
  $lines = @($lines | ForEach-Object { "$_" })
  if (-not $Capture -and -not $Silent) { foreach ($line in $lines) { Write-Line $line } }
  [pscustomobject]@{ Code = $code; Output = $(if ($Capture) { Join-Text $lines } else { '' }) }
}

function Invoke-Incident {
  param([string[]]$Arguments, [string]$InputText, [switch]$Capture, [switch]$Silent)
  $pass = @{ Script = "$root/$operate/incident.ps1"; Arguments = $Arguments; Capture = $Capture; Silent = $Silent }
  if ($PSBoundParameters.ContainsKey('InputText')) { $pass['InputText'] = $InputText }
  Invoke-Script @pass
}

function Get-IncidentLabels {
  @(Get-Lines (Invoke-Incident @('labels', $script:number) -Capture).Output | Where-Object { $_ -ne '' })
}

function Get-IncidentField([string]$Name) {
  Get-Trimmed (Invoke-Incident @('field', $script:number, $Name) -Capture).Output
}

function Get-IncidentPath {
  Get-Trimmed (Invoke-Incident @('path', $script:number) -Capture).Output
}

function Test-OnLabel([string]$Label) {
  (Get-IncidentLabels) -ccontains $Label
}

function Test-Eligible {
  (Read-Value "$work/eligible") -eq 'yes'
}

function Exit-NotEligible([string]$Why) {
  Write-Text "$work/eligible" "no`n"
  Write-Line $Why
  exit 0
}

function Get-RunUrl {
  if ($env:GITHUB_RUN_ID -and $env:GITHUB_REPOSITORY) {
    $server = if ($env:GITHUB_SERVER_URL) { $env:GITHUB_SERVER_URL } else { 'https://github.com' }
    "$server/$($env:GITHUB_REPOSITORY)/actions/runs/$($env:GITHUB_RUN_ID)"
  }
}

# The body of a ticket or incident record: no front matter and no comments. Lines that
# name files on the workflow's runner name the run's artifact instead, and the incident
# record is the incident issue.
function Get-Body([string]$Path) {
  $url = Get-RunUrl
  $artifact = if ($url) { "the ``incident-evidence`` artifact of [the workflow run]($url)" } else { 'the `incident-evidence` artifact of the workflow run' }
  $githubIssue = Read-Value "$work/github-issue"
  $lines = @(Get-Lines (Read-Text $Path))
  $kept = [Collections.Generic.List[string]]::new()
  $front = $false
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    if ($i -eq 0 -and $line -ceq '---') { $front = $true; continue }
    if ($front) { if ($line -ceq '---') { $front = $false }; continue }
    if ($line -ceq '## Comments') { break }
    $kept.Add($line)
  }
  foreach ($line in @(Get-FromFirstText $kept.ToArray())) {
    if ($line.StartsWith('- Incident record: ', [StringComparison]::Ordinal)) { "- Incident record: #$githubIssue" }
    elseif ($line.StartsWith('- Telemetry: ', [StringComparison]::Ordinal)) { "- Telemetry: in $artifact" }
    elseif ($line.StartsWith('- Diagnosis: ', [StringComparison]::Ordinal)) { "- Diagnosis: in $artifact" }
    else { $line }
  }
}

# Posts the record's comments since the last sync to the incident issue, then moves the
# issue's labels to the record's.
function Sync-Issue {
  $issue = Read-Value "$work/github-issue"
  $path = Get-IncidentPath
  $skip = [int](Read-Value "$work/synced")
  $comments = @(Get-Comments $path)
  $new = @(Get-FromFirstText @($comments | Select-Object -Skip $skip))
  Write-Text "$work/comment.md" (Join-Text $new)
  if ($new.Count -gt 0) {
    if ((Invoke-Tool gh @('issue', 'comment', $issue, '--body-file', "$work/comment.md") -Silent).Code -ne 0) {
      Write-ErrorLine "run-operate: could not comment on incident issue $issue"
      return $false
    }
  }
  Write-Text "$work/synced" "$($comments.Count)`n"

  $before = @(Get-Lines (Read-Text "$work/labels") | Where-Object { $_ -ne '' })
  $after = @(Get-IncidentLabels)
  $edit = @()
  foreach ($label in $after) { if ($before -cnotcontains $label) { $edit += @('--add-label', $label) } }
  foreach ($label in $before) { if ($after -cnotcontains $label) { $edit += @('--remove-label', $label) } }
  if ($edit.Count -gt 0) {
    if ((Invoke-Tool gh (@('issue', 'edit', $issue) + $edit) -Silent).Code -ne 0) {
      Write-ErrorLine "run-operate: could not move the labels of incident issue $issue"
      return $false
    }
  }
  Write-Text "$work/labels" $(if ($after.Count -gt 0) { Join-Text $after } else { "`n" })
  $true
}

# Keeps the record and the alert as the commands left them, for apply to put back.
function Save-State {
  Copy-Item -LiteralPath (Get-IncidentPath) -Destination "$work/record.md" -Force
  Copy-Item -LiteralPath "$folder/alert.json" -Destination "$work/alert.json" -Force
}

function Restore-State {
  Copy-Item -LiteralPath "$work/record.md" -Destination (Get-IncidentPath) -Force
  Copy-Item -LiteralPath "$work/alert.json" -Destination "$folder/alert.json" -Force
}

# ---------------------------------------------------------------------------
# Steps.

function Invoke-Open {
  foreach ($path in @($work, $folder)) {
    if (Test-Path -LiteralPath $path) { Remove-Item -LiteralPath $path -Recurse -Force }
  }
  $null = New-Item -ItemType Directory -Force -Path $work, $runs

  $reader = "$root/$operate/investigation/checks/read-live-telemetry.ps1"
  $alert = Invoke-Script $reader @($folder, 'alert') -Merge
  if ($alert.Code -ne 0) {
    Write-Line (Get-Trimmed $alert.Output)
    Exit-NotEligible 'no checkout alert to respond to'
  }
  Write-Line (Get-Trimmed $alert.Output)
  $data = ConvertFrom-JsonText (Read-Text "$folder/alert.json")
  $id = "$(Get-Value $data 'id')".Replace("`r", '')
  # The relay sends a dispatch when an alert resolves too. Only a firing alert is an incident.
  $condition = Get-Value $data 'monitorCondition'
  $condition = if ($null -eq $condition -or $condition -eq $false) { 'Fired' } else { "$condition".Replace("`r", '') }
  if ($condition -cne 'Fired') { Exit-NotEligible "alert $id has resolved; nothing to do" }
  $existing = ''
  $list = Invoke-Tool gh @('issue', 'list', '--label', 'incident', '--state', 'all', '--limit', '200', '--json', 'number,body') -Capture
  try {
    $items = ConvertFrom-JsonText $list.Output
    foreach ($item in $items) {
      $body = Get-Value $item 'body'
      if ($null -eq $body) { $body = '' }
      if ("$body".Contains($id)) { $existing = "$(Get-Value $item 'number')"; break }
    }
  } catch { $existing = '' }
  if ($existing) { Exit-NotEligible "alert $id already has incident issue #$existing; nothing to do" }

  if ((Invoke-Script $reader @($folder, 'revisions') -Silent).Code -ne 0) {
    Write-ErrorLine "run-operate: could not read the telemetry of alert $id"
    exit 1
  }
  $opened = Invoke-Incident @('open', $folder) -Capture
  if ($opened.Code -ne 0) { exit 1 }
  $script:number = Get-Trimmed $opened.Output
  Write-Text "$work/incident" "$script:number`n"
  $probe = Invoke-Script "$root/workshop/azure/checkout-probe.ps1" @('--print-url') -Capture
  Write-Text "$work/ordering-url" $probe.Output
  if ($probe.Code -ne 0) { Write-ErrorLine 'run-operate: ordering-api has no address'; exit 1 }

  $body = @(
    "The ``$incidentClass`` alert fired in Azure Monitor, and the Operate workflow of the instructor demonstration opened this incident with no one asked. Its comments follow the incident record: the diagnosis, the rollback, the recovery check and the prevention handoff."
    ''
  ) + @(Get-Body (Get-IncidentPath))
  $url = Get-RunUrl
  if ($url) { $body += @('', "Workflow run: $url") }
  Write-Text "$work/issue-body.md" (Join-Text $body)
  $title = Get-IncidentField 'title'
  $created = Invoke-Tool gh @('issue', 'create', '--title', "Incident: $title", '--body-file', "$work/issue-body.md",
    '--label', 'incident', '--label', 'ready-for-investigation') -Capture
  if ($created.Code -ne 0) { Write-ErrorLine 'run-operate: could not open the incident issue'; exit 1 }
  $createdText = Get-Trimmed $created.Output
  $issue = $createdText.Substring($createdText.LastIndexOf('/') + 1)
  if ($issue -cnotmatch '\A[0-9]+\z') {
    Write-ErrorLine "run-operate: gh did not print the incident issue's address: $createdText"
    exit 1
  }
  Write-Text "$work/github-issue" "$issue`n"
  $null = Invoke-Incident @('set-field', $script:number, 'github-issue', $issue)
  Write-Text "$work/labels" (Invoke-Incident @('labels', $script:number) -Capture).Output
  Write-Text "$work/synced" "0`n"
  Save-State
  Write-Text "$work/eligible" "yes`n"
  Write-Line "incident ${script:number}: opened from alert $id as issue #$issue"
}

# The flags every agent run gets. Shell commands are allowed one by one.
$copilotFlags = @('--agent', 'incident-response', '-s', '--no-ask-user', '--no-auto-update', '--disable-builtin-mcps',
  '--disallow-temp-dir', '--deny-tool=url', '--secret-env-vars=GH_TOKEN,COPILOT_GITHUB_TOKEN',
  '--allow-tool=read',
  '--allow-tool=shell(bash workshop/operate/incident.sh show:*)',
  '--allow-tool=shell(bash workshop/operate/incident.sh labels:*)',
  '--allow-tool=shell(bash workshop/operate/incident.sh field:*)')

function Get-Trigger {
  switch -CaseSensitive ($phase) {
    'investigate' { 'ready-for-investigation' }
    'mitigate' { 'rollback-approved' }
    'hand-off' { 'recovered' }
  }
}

function Invoke-Agent {
  if (-not (Test-Eligible)) {
    Write-Line 'no incident; no agent runs'
    return
  }
  $script:number = Read-Value "$work/incident"
  $trigger = Get-Trigger
  if (-not (Test-OnLabel $trigger) -or (Test-OnLabel 'escalate to human')) {
    Write-Line "incident $script:number is not on $trigger; the agent does not $phase"
    return
  }
  $status = 0
  switch -CaseSensitive ($phase) {
    'investigate' {
      $status = (Invoke-Tool copilot (@('-p', "Investigate incident $script:number. The workflow runs the diagnosis check after you.") + $copilotFlags + @(
            '--allow-tool=write',
            '--allow-tool=shell(bash workshop/operate/investigation/checks/read-telemetry.sh:*)',
            '--allow-tool=shell(bash workshop/operate/investigation/checks/read-live-telemetry.sh:*)'))).Code
    }
    'mitigate' {
      # No write tool: the incident record changes only through the two commands.
      $saved = $env:ORDERING_API_URL
      $env:ORDERING_API_URL = Read-Value "$work/ordering-url"
      try {
        $status = (Invoke-Tool copilot (@('-p', "Mitigate incident $script:number. ORDERING_API_URL is set to the Azure address.") + $copilotFlags + @(
              '--allow-tool=shell(bash workshop/operate/mitigation/checks/rollback-azure.sh:*)',
              '--allow-tool=shell(bash workshop/operate/mitigation/checks/recovery-check.sh:*)'))).Code
      } finally {
        $env:ORDERING_API_URL = $saved
      }
    }
    'hand-off' {
      $status = (Invoke-Tool copilot (@('-p', "Hand off prevention for incident $script:number. Write the draft; the workflow files it.") + $copilotFlags + @(
            '--allow-tool=write'))).Code
    }
  }
  if ($status -ne 0) { Write-Line "incident ${script:number}: copilot exited $status; what the agent left decides what happens next" }
}

# Approves the proposed rollback when the policy grants it for the incident's class and service.
function Approve-ByPolicy {
  $service = Get-IncidentField 'service'
  $good = Get-IncidentField 'known-good-revision'
  $grant = "auto-rollback: $incidentClass on $service"
  $granted = (Test-Path -LiteralPath $policy -PathType Leaf) -and (@(Get-Lines (Read-Text $policy)) -ccontains $grant)
  if (-not $granted) {
    $text = "The rollback to $good on $service waits for a person. ``workshop/demo/policy/rollback-policy.yml`` grants no automatic rollback for $incidentClass on $service. A person approves it by replacing ``rollback-proposed`` with ``rollback-approved`` and runs the Operate lab's mitigation by hand.`n"
    $null = Invoke-Incident @('comment', $script:number, 'rollback-policy') -InputText $text
    Write-Line "incident ${script:number}: rollback-proposed, waiting for a person (no grant for $incidentClass on $service)"
    return
  }
  $kept = @(Get-IncidentLabels | Where-Object { $_ -cne 'rollback-proposed' })
  $null = Invoke-Incident (@('set-labels', $script:number, 'rollback-approved') + $kept)
  $text = "Rollback to $good on $service approved under the standing grant ``$grant`` in ``workshop/demo/policy/rollback-policy.yml``. No person approved this rollback.`n"
  $null = Invoke-Incident @('comment', $script:number, 'rollback-policy') -InputText $text
  Write-Line "incident ${script:number}: rollback-proposed -> rollback-approved (standing grant for $incidentClass on $service)"
}

function Invoke-DecideInvestigate {
  Restore-State
  if ((Invoke-Script "$root/$operate/investigation/checks/read-live-telemetry.ps1" @($folder, 'revisions') -Silent).Code -ne 0) {
    Write-ErrorLine 'run-operate: could not read the telemetry again; the diagnosis check uses what open read'
  }
  $check = Invoke-Script "$root/$operate/investigation/checks/diagnosis-check.ps1" @($script:number, "$runs/$script:number-diagnosis.json")
  if ($check.Code -eq 2) { Write-ErrorLine 'run-operate: the diagnosis check changed nothing'; return $false }
  if (Test-OnLabel 'rollback-proposed') { Approve-ByPolicy }
  $true
}

function Invoke-DecideMitigate {
  foreach ($label in @('rollback-approved', 'rolled-back')) {
    if (-not (Test-OnLabel $label)) { continue }
    $missing = if ($label -ceq 'rollback-approved') { 'the rollback tool' } else { 'the recovery check' }
    $null = Invoke-Incident @('escalate', $script:number, 'incident-response', $label,
      "the incident-response agent ended its mitigation with the incident on ``$label``: it did not run $missing.",
      "the workflow ran the agent once with ``Mitigate incident $script:number.``, with the rollback tool and the recovery check as its only commands.",
      "restore the known-good revision with the Operate lab's commands and run the recovery check by hand.")
    Write-Line "incident ${script:number}: $label -> escalate to human (the agent stopped)"
  }
  $true
}

function Invoke-DecideHandOff {
  Restore-State
  $filed = Invoke-Script "$root/$operate/prevention-handoff/checks/file-follow-up.ps1" @($script:number, "$runs/$script:number-follow-up.json")
  if ($filed.Code -eq 2) { Write-ErrorLine 'run-operate: the tracker write action changed nothing'; return $false }
  $ticket = Get-IncidentField 'follow-up'
  if (-not $ticket) { return $true }
  $found = Invoke-Script $tracker @('path', $ticket) -Capture
  if ($found.Code -ne 0) { return $false }
  $path = Get-Trimmed $found.Output
  $title = ''
  foreach ($line in @(Get-Lines (Read-Text $path))) {
    if ($line.StartsWith('title: ', [StringComparison]::Ordinal)) { $title = $line.Substring(7); break }
  }
  # The approval came from the standing grant, not from a person relabelling.
  $grant = ''
  foreach ($line in @(Get-Comments (Get-IncidentPath))) {
    if ($line -cmatch '^Rollback to .* approved under the standing grant `(.*)` in .*') { $grant = $Matches[1] }
  }
  $body = @(Get-Body $path)
  if ($grant) {
    $from = 'The rollback was approved by relabelling the incident to `rollback-approved`.'
    $to = "The rollback was approved under the standing grant ``$grant`` in ``workshop/demo/policy/rollback-policy.yml``, with no person asked."
    $body = @($body | ForEach-Object {
        $at = $_.IndexOf($from, [StringComparison]::Ordinal)
        if ($at -ge 0) { $_.Substring(0, $at) + $to + $_.Substring($at + $from.Length) } else { $_ }
      })
  }
  Write-Text "$work/prevention.md" (Join-Text $body)
  $created = Invoke-Tool gh @('issue', 'create', '--title', $title, '--body-file', "$work/prevention.md", '--label', 'needs-triage') -Capture
  if ($created.Code -ne 0) { Write-ErrorLine 'run-operate: could not open the prevention issue'; return $false }
  $createdText = Get-Trimmed $created.Output
  $prevention = $createdText.Substring($createdText.LastIndexOf('/') + 1)
  $null = Invoke-Incident @('comment', $script:number, 'prevention-handoff') -InputText "Prevention issue: #$prevention, on ``needs-triage``. Intake starts on it.`n"
  Write-Line "incident ${script:number}: prevention issue #$prevention on needs-triage"
  $true
}

function Invoke-Apply {
  if (-not (Test-Eligible)) {
    Write-Line 'no incident; nothing to apply'
    return $true
  }
  $script:number = Read-Value "$work/incident"
  $trigger = Get-Trigger
  if ($phase -cin @('investigate', 'hand-off')) {
    $labels = @(Get-Lines (Read-Text "$work/labels"))
    if ($labels -cnotcontains $trigger -or $labels -ccontains 'escalate to human') {
      Write-Line "incident $script:number was not on $trigger; nothing to apply"
      return $true
    }
  }
  $decided = switch -CaseSensitive ($phase) {
    'investigate' { Invoke-DecideInvestigate }
    'mitigate' { Invoke-DecideMitigate }
    'hand-off' { Invoke-DecideHandOff }
  }
  if (-not $decided) { return $false }
  Save-State
  if (-not (Sync-Issue)) { return $false }
  if (Test-OnLabel 'follow-up-filed') {
    if ((Invoke-Tool gh @('issue', 'close', (Read-Value "$work/github-issue"), '--reason', 'completed') -Silent).Code -ne 0) {
      Write-ErrorLine 'run-operate: could not close the incident issue'
      return $false
    }
  }
  if (Test-OnLabel 'escalate to human') {
    Write-Line "::warning::incident $script:number was escalated to a human in $phase"
  }
  $true
}

switch -CaseSensitive ($step) {
  'open' { Invoke-Open; exit 0 }
  'agent' { Invoke-Agent; exit 0 }
  'apply' { if (Invoke-Apply) { exit 0 } else { exit 1 } }
}
