#Requires -Version 7
# Sample rollout command for the Azure walkthrough (workshop/deploy/README.md).
#
# Takes a deployed revision of ordering-api through the canary steps for one work
# ticket on ready-for-deploy. At each step it proposes the traffic change, applies
# it once approved, collects health evidence for the revision
# (rollout-verification/samples/collect-evidence.ps1) and asks the release policy
# (release-control/samples/release-policy.ps1) what to do:
#   WIDEN      go on to the next step. After the last step the ticket is closed
#              with the final exposure and the health evidence.
#   HOLD       keep the current exposure and record why. Run the command again later.
#   ROLL BACK  propose the rollback, apply it once approved, and record the
#              outcome. The ticket stays with Deploy on ready-for-deploy.
# A traffic change or rollback that still fails after Deploy's retry limit in
# workshop/escalation/limits.yml escalates (workshop/escalation/README.md): escalate to human replaces
# ready-for-deploy, with a record of what happened, what was tried and the
# decision needed.
#
# Every traffic change waits for a person to type y, unless a standing grant
# covers it: --auto rollback applies rollbacks, --auto widen applies widening.
# The two are separate grants.
#
# Usage:
#   pwsh workshop/deploy/release-control/samples/rollout.ps1 --ticket <number> --revision <name>
#        [--steps <weights>] [--auto <grants>] [--evidence-dir <dir>]
#        [--probes <n>] [--settle <seconds>] [--resource-group <name>] [--subscription <id>]
#
#   --steps <weights>     the traffic weights in percent, rising (default 10,50,100)
#   --auto <grants>       widen, rollback or widen,rollback (default none)
#   --evidence-dir <dir>  where the evidence files go (default workshop/tracker/runs)
#   --probes, --settle, --resource-group, --subscription
#                         passed to the evidence collector and the deployment script
#
# Prints one result line:
#   ROLLED OUT   the revision has the last step's traffic and the ticket is closed. Exit code 0.
#   HELD         the exposure stays where it is. Exit code 1.
#   ROLLED BACK  the revision has no traffic and is deactivated. Exit code 2.
#   ESCALATED    a traffic change failed; the ticket waits for a person. Exit code 3.
#   NOT STARTED  the ticket is not on ready-for-deploy. Exit code 5.
# A usage error exits 64.
#
# TRACKER_DIR and TRACKER_NOW pass through to the tracker. DEPLOY_APP and DEPLOY_PROBE
# pass through to the deployment script and the evidence collector.
# The PowerShell version of rollout.sh: same arguments, output, tracker changes and exit
# codes. It runs the PowerShell versions of the scripts it calls and needs no jq.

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
# -MergeError (with -Capture) also captures the script's error output, as 2>&1 does. Two
# pipes cannot keep the order of the lines between them, so its error lines come first.
function Invoke-Workshop {
  param([string]$Path, [string[]]$Arguments = @(), [string]$Stdin, [switch]$Capture, [switch]$MergeError)
  $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-File', $Path) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.RedirectStandardOutput = $Capture.IsPresent
  $start.RedirectStandardError = $MergeError.IsPresent
  $start.RedirectStandardInput = $PSBoundParameters.ContainsKey('Stdin')
  if ($Capture) { $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false) }
  if ($MergeError) { $start.StandardErrorEncoding = [Text.UTF8Encoding]::new($false) }
  if ($start.RedirectStandardInput) { $start.StandardInputEncoding = [Text.UTF8Encoding]::new($false) }
  $process = [Diagnostics.Process]::Start($start)
  if ($start.RedirectStandardInput) { $process.StandardInput.Write($Stdin); $process.StandardInput.Close() }
  $errors = if ($MergeError) { $process.StandardError.ReadToEndAsync() }
  $output = if ($Capture) { $process.StandardOutput.ReadToEnd() }
  $process.WaitForExit()
  $global:LASTEXITCODE = $process.ExitCode
  if ($MergeError) { $output = $errors.GetAwaiter().GetResult() + $output }
  if ($Capture) { $output.TrimEnd("`n") }
}

$root = (Resolve-Path (Join-Path $PSScriptRoot '../../../..')).ProviderPath
Set-Location $root
# The bash version's path, for the records it writes, which name the command to run.
$deployCommand = 'workshop/deploy/deployment/samples/deploy-revision.sh'
$deploy = Join-Path $root workshop/deploy/deployment/samples/deploy-revision.ps1
$collect = Join-Path $root workshop/deploy/rollout-verification/samples/collect-evidence.ps1
$policy = Join-Path $root workshop/deploy/release-control/samples/release-policy.ps1
$tracker = Join-Path $root workshop/tracker/tracker.ps1
$limit = Join-Path $root workshop/escalation/limit.ps1
$author = 'rollout'
$app = if ($env:DEPLOY_APP) { $env:DEPLOY_APP } else { 'ordering-api' }

$ticket = ''
$revision = ''
$steps = '10,50,100'
$grants = ''
$evidenceDir = 'workshop/tracker/runs'
$collectOptions = @()
$azureOptions = @()

function Show-Usage {
  Write-ErrorLine 'usage: pwsh workshop/deploy/release-control/samples/rollout.ps1 --ticket <number> --revision <name> [--steps <weights>] [--auto <grants>] [--evidence-dir <dir>] [--probes <n>] [--settle <seconds>] [--resource-group <name>] [--subscription <id>]'
  exit 64
}

$rest = @($args | ForEach-Object { [string]$_ })
while ($rest.Count -gt 0) {
  $flag = $rest[0]
  if ($flag -cnotin '--ticket', '--revision', '--steps', '--auto', '--evidence-dir', '--probes', '--settle', '--resource-group', '--subscription') { Show-Usage }
  if ($rest.Count -lt 2) { Show-Usage }
  $value = $rest[1]
  switch -CaseSensitive ($flag) {
    '--ticket' { $ticket = $value }
    '--revision' { $revision = $value }
    '--steps' { $steps = $value }
    '--auto' { $grants = $value }
    '--evidence-dir' { $evidenceDir = $value }
    { $_ -cin '--probes', '--settle' } { $collectOptions += @($flag, $value) }
    { $_ -cin '--resource-group', '--subscription' } { $azureOptions += @($flag, $value) }
  }
  $rest = @($rest | Select-Object -Skip 2)
}
if (-not $ticket -or -not $revision) { Show-Usage }

# The words of a comma-separated list, as bash splits ${list//,/ }.
function Split-List([string]$List) { @($List -split '[,\s]+' | Where-Object { $_ }) }

$weights = @()
$previous = 0
foreach ($weight in Split-List $steps) {
  if ($weight -notmatch '^[0-9]+$') { Show-Usage }
  if (-not ([long]$weight -gt $previous -and [long]$weight -le 100)) { Show-Usage }
  $weights += [long]$weight
  $previous = [long]$weight
}
if ($weights.Count -eq 0) { Show-Usage }

$autoWiden = $false
$autoRollback = $false
foreach ($grant in Split-List $grants) {
  switch -CaseSensitive ($grant) {
    'widen' { $autoWiden = $true }
    'rollback' { $autoRollback = $true }
    default { Show-Usage }
  }
}

# The scripts this one runs get no standard input: the answers to the prompts are for this one.
function Invoke-Tracker([string[]]$Arguments, [switch]$Capture) {
  Invoke-Workshop $tracker $Arguments -Stdin '' -Capture:$Capture
}
function Get-Labels { @((Invoke-Tracker labels, $ticket -Capture) -split "`n" | Where-Object { $_ }) }

$null = Invoke-Tracker path, $ticket -Capture
if ($LASTEXITCODE -ne 0) { exit 64 }
$labels = Get-Labels
if ($labels -cnotcontains 'ready-for-deploy') {
  Write-Line "NOT STARTED: ticket $ticket is not on ready-for-deploy. Its labels: $($labels -join ',')"
  exit 5
}
New-Item -ItemType Directory -Force $evidenceDir | Out-Null

$decisions = ''
$lastEvidence = ''
$authorized = ''
function Add-Decision([string]$Weight, [string]$Decision, [string]$Evidence) {
  $script:decisions += "| $Weight% | $Decision | ``$Evidence`` |`n"
}

# Asks the person at the terminal, unless the standing grant covers the change.
# Sets $authorized to how the change was authorized. Returns $false when it was declined.
function Approve-Change([bool]$Granted, [string]$GrantName, [string]$Question) {
  if ($Granted) {
    Write-Line "PROPOSED: $Question Applied under the standing grant --auto $GrantName."
    $script:authorized = "under the standing grant --auto $GrantName"
    return $true
  }
  [Console]::Out.Write("PROPOSED: $Question Approve? [y/N] ")
  $answer = [Console]::In.ReadLine()
  if ($null -eq $answer) { $answer = '' }
  if ([Console]::IsInputRedirected) { Write-Line $answer }
  if ($answer -cin 'y', 'Y', 'yes') {
    $script:authorized = 'approved at the terminal'
    return $true
  }
  $false
}

function Get-EvidenceBlock([string]$Path) {
  "``````json`n" + [IO.File]::ReadAllText([IO.Path]::GetFullPath($Path, $root)) + "```````n"
}

function Get-DecisionTable {
  "| Step | Decision | Evidence |`n| --- | --- | --- |`n$decisions"
}

function Send-Comment([string]$Text) {
  Invoke-Workshop $tracker comment, $ticket, $author -Stdin $Text
}

function Stop-Hold([string]$Weight, [string]$Reason) {
  $text = "Held at $Weight%. $revision keeps $Weight% of the traffic.`n`n$Reason`n`n"
  if ($decisions) { $text += (Get-DecisionTable) + "`n" }
  if ($lastEvidence) { $text += Get-EvidenceBlock $lastEvidence }
  $text += "`nThe ticket stays on ``ready-for-deploy``. Run the rollout command again to collect new evidence.`n"
  Send-Comment $text
  Write-Line "HELD: $revision stays at $Weight%. Ticket $ticket stays on ready-for-deploy."
  exit 1
}

function Stop-Escalated([string]$Happened, [string]$Tried) {
  $kept = @(Get-Labels | Where-Object { $_ -cne 'ready-for-deploy' })
  Invoke-Tracker (@('set-labels', $ticket, 'escalate to human') + $kept)
  Send-Comment (@(
      'Escalated to a human by the rollout command.'
      ''
      "What happened: $Happened"
      ''
      "What was tried: $Tried"
      ''
      "Decision needed: check the traffic of $app with ``az containerapp ingress traffic show --name $app`` and set it by hand, or fix the cause. To run the rollout command again, replace ``escalate to human`` with ``ready-for-deploy``."
    ) -join "`n")
  Write-Line "ESCALATED: $Happened Ticket $ticket is on escalate to human."
  exit 3
}

# Runs the deployment script, and again up to Deploy's retry limit in
# workshop/escalation/limits.yml while it fails. Leaves its output in $output and
# the number of tries in $tries. Returns $true when it succeeded.
function Invoke-DeployWithRetries([string[]]$Arguments) {
  $retries = 0
  $limitOutput = (& ([Environment]::ProcessPath) -NoLogo -NoProfile -File $limit deploy 2> $null) -join "`n"
  if ($LASTEXITCODE -eq 0 -and $limitOutput -match '^[0-9]+$') { $retries = [long]$limitOutput }
  $script:tries = 0
  while ($true) {
    $script:tries++
    $script:output = Invoke-Workshop $deploy ($Arguments + $azureOptions) -Stdin '' -Capture -MergeError
    if ($LASTEXITCODE -eq 0) { return $true }
    if ($script:tries -gt $retries) { return $false }
  }
}
function Get-LastLine([string]$Text) { @($Text -split "`n")[-1] }

# A second run picks up where the last one stopped and never lowers the exposure.
$current = (az containerapp revision show --name $app --revision $revision @azureOptions `
    --query properties.trafficWeight --output tsv 2> $null) -join "`n"
$current = if ($current -match '^[0-9]+$') { [long]$current } else { 0 }

Write-Line "rollout of $revision for ticket $ticket, in steps of $($steps -replace ',', ', ')%"
foreach ($weight in $weights) {
  if ($weight -lt $current) { continue }

  if ($weight -gt $current) {
    if (-not (Approve-Change $autoWiden widen "give $revision $weight% of the traffic.")) {
      Stop-Hold $current "The change to $weight% was proposed and declined."
    }
    if (-not (Invoke-DeployWithRetries traffic, --revision, $revision, --weight, $weight)) {
      Write-Line $output
      Stop-Escalated "the traffic change to $weight% for $revision failed: $(Get-LastLine $output)" `
        "``$deployCommand traffic --revision $revision --weight $weight``, $tries times, as Deploy's limit in ``workshop/escalation/limits.yml`` allows. $revision kept the exposure it had."
    }
    Write-Line $output
    $current = $weight
  }

  $evidence = "$evidenceDir/$ticket-$revision-$weight.json"
  Invoke-Workshop $collect (@('--revision', $revision, '--output', $evidence) + $collectOptions + $azureOptions) -Stdin ''
  $lastEvidence = $evidence
  $decision = Invoke-Workshop $policy --revision, $revision, $evidence -Stdin '' -Capture -MergeError
  $policyCode = $LASTEXITCODE
  Write-Line $decision
  Add-Decision $weight $decision $evidence

  switch ($policyCode) {
    0 { }
    2 {
      if (-not (Approve-Change $autoRollback rollback "roll back ${revision}: give the revision that served before it all the traffic and deactivate $revision.")) {
        Stop-Hold $weight "The release policy said: $decision. The rollback was proposed and declined."
      }
      if (-not (Invoke-DeployWithRetries rollback, --revision, $revision)) {
        Write-Line $output
        Stop-Escalated "the rollback of $revision at $weight% failed: $(Get-LastLine $output)" `
          "``$deployCommand rollback --revision $revision``, $tries times, as Deploy's limit allows, after the release policy said: $decision"
      }
      Write-Line $output
      $text = "Rolled back. $revision had $weight% of the traffic when the release policy decided.`n`n$decision`n`n"
      $text += "The rollback was $authorized. Outcome: $(Get-LastLine $output)`n`n"
      $text += (Get-DecisionTable) + "`n" + (Get-EvidenceBlock $evidence)
      $text += "`nThe ticket stays with Deploy on ``ready-for-deploy``. $revision is not deployed again; the change needs a new accepted revision.`n"
      Send-Comment $text
      Write-Line "ROLLED BACK: $revision has no traffic and is deactivated. Ticket $ticket stays with Deploy."
      exit 2
    }
    default { Stop-Hold $weight "The release policy said: $decision" }
  }
}

# Every step widened: close the ticket with the final exposure and its evidence.
$final = $weights[-1]
$others = @(foreach ($line in @(az containerapp revision list --name $app @azureOptions `
        --query '[?properties.active].[name, properties.trafficWeight]' --output tsv 2> $null)) {
    $fields = "$line" -split "`t"
    if ($fields[0] -cne $revision -and $fields[0] -ne '') { "$($fields[0]) has $(if ($fields.Count -gt 1) { $fields[1] })%" }
  }) -join ', '
$kept = @(Get-Labels | Where-Object { $_ -cne 'ready-for-deploy' })
$text = "Rolled out. $revision has $final% of the traffic.$(if ($others) { " $others and stays active as the revision to recover to." })`n`n"
$text += (Get-DecisionTable) + "`nHealth evidence at $final%:`n`n" + (Get-EvidenceBlock $lastEvidence)
Send-Comment $text
Invoke-Tracker (@('set-labels', $ticket) + $kept)
Invoke-Tracker close, $ticket
Write-Line "ROLLED OUT: $revision has $final% of the traffic. Ticket $ticket is closed."
