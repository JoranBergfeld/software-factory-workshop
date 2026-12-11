#Requires -Version 7
# The Azure rollback tool: the Azure variant of rollback.ps1, for the Azure walkthrough
# in workshop/operate/README.md (section Optional). It restores the known-good revision
# that the diagnosis check recorded on an incident, and only when a person has approved it.
#
#   pwsh workshop/operate/mitigation/checks/rollback-azure.ps1 <incident number> [--timeout <seconds>]
#
# On Azure Container Apps the known-good revision still exists after the faulty one
# took its traffic. The rollback sends all traffic of ordering-api back to it, with
# workshop/azure/checkout-revision.ps1 deploy, and builds or creates nothing.
#
# Needs rollback-approved on the incident. The approval is the relabel from
# rollback-proposed to rollback-approved, done by a person.
#   Exit 0  the revision takes all traffic. rollback-approved becomes rolled-back.
#   Exit 1  the revision does not exist in Azure, the service is not ordering-api, or the
#           traffic change failed. rollback-approved becomes escalate to human, with the record.
#   Exit 2  no approval, or a usage error. Nothing changes.
#
# AZURE_RESOURCE_GROUP and AZURE_SUBSCRIPTION_ID choose the environment.
# INCIDENTS_DIR and TRACKER_NOW pass through to the incident record.
#
# The PowerShell version of rollback-azure.sh: same arguments, output, exit codes and incident changes.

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
$incident = Join-Path $operate incident.ps1
$deploy = [IO.Path]::GetFullPath((Join-Path $operate '../azure/checkout-revision.ps1'))
$resource_group = if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }
$subscription = if ($env:AZURE_SUBSCRIPTION_ID) { $env:AZURE_SUBSCRIPTION_ID } else { '' }

$number = if ($args.Count -gt 0) { [string]$args[0] } else { '' }
$rest = @($args | Select-Object -Skip 1 | ForEach-Object { [string]$_ })
if (-not $number) { Write-ErrorLine 'usage: rollback-azure.ps1 <incident number> [--timeout <seconds>]'; exit 2 }
$null = Invoke-Workshop $incident path, $number -Capture
if ($LASTEXITCODE -ne 0) { exit 2 }

$labels = @((Invoke-Workshop $incident labels, $number -Capture) -split "`n" | Where-Object { $_ })
if ($labels -cnotcontains 'rollback-approved') {
  Write-Line "REFUSED: incident $number has no rollback-approved label. A person approves the proposed rollback by replacing rollback-proposed with rollback-approved."
  exit 2
}

$revision = Invoke-Workshop $incident field, $number, known-good-revision -Capture
$service = Invoke-Workshop $incident field, $number, service -Capture
if (-not $service) { $service = 'ordering-api' }
$name = "$service--$revision"
$scope = @('--resource-group', $resource_group)
if ($subscription) { $scope += @('--subscription', $subscription) }

if ($service -cne 'ordering-api') {
  Invoke-Workshop $incident escalate, $number, rollback, rollback-approved,
  "the rollback was approved for the service '$service', and the Azure rollback tool restores revisions of ordering-api only.",
  'the Azure rollback tool read the incident and moved no traffic.',
  "choose the recovery action for $service. To try the rollback again, replace ``escalate to human`` with ``rollback-approved``."
  Write-Line "incident ${number}: rollback-approved -> escalate to human (service $service)"
  exit 1
}

$found = $false
if ($revision) {
  if (-not (Get-Command az -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
    Write-ErrorLine 'az: command not found'
    exit 127
  }
  az containerapp revision show --name $service --revision $name @scope --query name --output none 2>&1 | Out-Null
  $found = $LASTEXITCODE -eq 0
}
if (-not $found) {
  Invoke-Workshop $incident escalate, $number, rollback, rollback-approved,
  "the rollback was approved, but the known-good revision recorded on the incident, '$revision', is not a revision of $service in ${resource_group}: Azure has no $name.",
  "the Azure rollback tool looked up ``$name`` with ``az containerapp revision show`` and moved no traffic.",
  "choose the revision to restore. Set the known-good-revision field of the incident and replace ``escalate to human`` with ``rollback-approved``, or with ``ready-for-investigation`` to investigate again."
  Write-Line "incident ${number}: rollback-approved -> escalate to human (no revision $name)"
  exit 1
}

Write-Line "restoring $revision on $service in $resource_group"
$arguments = @('deploy', $revision, '--resource-group', $resource_group)
if ($subscription) { $arguments += @('--subscription', $subscription) }
$lines = & ([Environment]::ProcessPath) -NoLogo -NoProfile -File $deploy @arguments @rest 2>&1 | ForEach-Object { "$_" }
$code = $LASTEXITCODE
$output = (@($lines) -join "`n").TrimEnd("`n")
Write-Line $output
$result = ($output -split "`n")[-1]

if ($code -ne 0) {
  Invoke-Workshop $incident escalate, $number, rollback, rollback-approved,
  "the approved rollback to $revision on $service did not go live. The traffic change exited ${code}: $result",
  "the Azure rollback tool ran ``bash workshop/azure/checkout-revision.sh deploy $revision`` once.",
  "find out why the traffic did not move and decide how to recover. To try the rollback again, replace ``escalate to human`` with ``rollback-approved``."
  Write-Line "incident ${number}: rollback-approved -> escalate to human (traffic change exited $code)"
  exit 1
}

$kept = @((Invoke-Workshop $incident labels, $number -Capture) -split "`n" | Where-Object { $_ -and $_ -cne 'rollback-approved' })
Invoke-Workshop $incident (@('set-labels', $number, 'rolled-back') + $kept)
Invoke-Workshop $incident set-field, $number, active-revision, $revision
$comment = @(
  "Restored $revision on $service in Azure Container Apps: $name takes all traffic again."
  ''
  '```'
  $result
  '```'
  ''
  "Next: the recovery check against the Azure address, ``ORDERING_API_URL=`$(bash workshop/azure/checkout-probe.sh --print-url) bash workshop/operate/mitigation/checks/recovery-check.sh $number``."
) -join "`n"
Invoke-Workshop $incident comment, $number, rollback -Stdin "$comment`n"
Write-Line "incident ${number}: rollback-approved -> rolled-back ($revision on $service)"
