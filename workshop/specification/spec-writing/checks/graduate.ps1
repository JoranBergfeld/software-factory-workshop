#Requires -Version 7
# Graduation, the PowerShell version of graduate.sh: build-ready without approval, for a
# category of work a person has graduated.
# See workshop/specification/spec-writing/README.md#graduation.
#
#   pwsh workshop/specification/spec-writing/checks/graduate.ps1 <ticket number>
#
# It moves a ticket on ready-for-spec to ready-for-build with no person's approval when
# all of these hold:
#
#   - the ticket is not size:large and not cross-cutting: a Wayfinder map never graduates;
#   - the graduation policy grants graduation to the ticket's category, <type>/<size>;
#   - the ledger for that category is within the policy's thresholds (checks/ledger.ps1);
#   - the build-ready check passes on the spec;
#   - the newest spec-critic comment finds every acceptance criterion of the spec verifiable.
#
# Then it replaces ready-for-spec with ready-for-build, comments as spec-graduation and
# exits 0. Otherwise it prints one line per reason, changes nothing and exits 1: approval
# by a person is still required (checks/approve.ps1). Exit 2 when the command was wrong,
# the ticket is not on ready-for-spec, or the ledger or the policy cannot be read.
#
# SPEC_LEDGER and GRADUATION_POLICY pass through to ledger.ps1. TRACKER_DIR and
# TRACKER_NOW pass through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$tracker = Join-Path $PSScriptRoot '../../../tracker/tracker.ps1'

function Write-Line([string]$Text) { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text) { [Console]::Error.Write("$Text`n") }

# Runs another workshop script with PowerShell 7 in a process of its own, as the bash
# version runs it with bash. Its stdin is the given text, or empty. Its stderr goes to
# this script's stderr. Returns its exit code, and its stdout as text without the last
# newline and as lines.
function Invoke-Workshop([string]$Path, [string[]]$Arguments = @(), [string]$InputText = '') {
  $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Path) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.RedirectStandardInput = $true
  $start.StandardInputEncoding = $utf8
  $start.RedirectStandardOutput = $true
  $start.StandardOutputEncoding = $utf8
  $process = [Diagnostics.Process]::Start($start)
  $process.StandardInput.Write($InputText)
  $process.StandardInput.Close()
  $text = $process.StandardOutput.ReadToEnd().Replace("`r`n", "`n").TrimEnd("`n")
  $process.WaitForExit()
  [pscustomobject]@{ Code = $process.ExitCode; Text = $text; Lines = @(if ($text -ne '') { $text -split "`n" }) }
}

# Removes HTML comments, which is where the template keeps its guidance. A comment can
# span lines. Everything from its first <!-- to the last --> of the lines it joins goes.
function Remove-Comments([string[]]$Lines) {
  for ($i = 0; $i -lt $Lines.Count; $i++) {
    $chunk = $Lines[$i]
    if ($chunk.Contains('<!--')) {
      while (-not $chunk.Contains('-->') -and $i + 1 -lt $Lines.Count) { $i++; $chunk += "`n" + $Lines[$i] }
      if ($chunk.Contains('-->')) { $chunk = $chunk -replace '(?s)<!--.*-->', '' }
    }
    $chunk -split "`n"
  }
}

if ($args.Count -ne 1) {
  Write-ErrorLine 'usage: graduate.sh <ticket number>'
  exit 2
}
$ticket = [string]$args[0]
$found = Invoke-Workshop $tracker @('path', $ticket)
if ($found.Code -ne 0) { exit 2 }
$path = $found.Text

$current = (Invoke-Workshop $tracker @('labels', $ticket)).Lines
$type = ''
$size = ''
$wayfinder = ''
foreach ($label in $current) {
  if ($label.StartsWith('type:')) { $type = $label.Substring(5) }
  if ($label.StartsWith('size:')) { $size = $label.Substring(5) }
  if ($label -ceq 'size:large' -or $label -ceq 'cross-cutting') { $wayfinder = $label }
}
if ($current -cnotcontains 'ready-for-spec') {
  Write-ErrorLine "ticket $ticket is not on ready-for-spec. Nothing changed."
  exit 2
}

function Exit-Refused([string[]]$Reasons) {
  Write-Line "ticket ${ticket}: approval is still required, it stays on ready-for-spec"
  foreach ($reason in $Reasons) { Write-Line "- $reason" }
  exit 1
}

if ($wayfinder) {
  Exit-Refused "the ticket is ${wayfinder}: it gets a Wayfinder map, and Wayfinder maps never graduate"
}
if (-not $type -or -not $size) { Exit-Refused 'the ticket has no type: or no size: label, so it is in no category' }
$category = "$type/$size"

# The value of the line of the ledger's report that starts with the given name.
function Get-Detail([string]$Name) {
  $details.Lines | Where-Object { $_.StartsWith("${Name}: ") } | ForEach-Object { $_.Substring($Name.Length + 2) }
}

$reasons = @()
$details = Invoke-Workshop (Join-Path $PSScriptRoot 'ledger.ps1') @($category)
if ($details.Code -eq 2) {
  if ($details.Text) { Write-ErrorLine $details.Text }
  exit 2
}
if ($details.Lines -cnotcontains 'grant: yes') {
  $reasons += "the graduation policy grants no graduation to $category"
}
if ($details.Code -ne 0) {
  $reasons += "the ledger for $category is outside the policy's thresholds: $(Get-Detail 'override rate'), $(Get-Detail thresholds)"
}

$check = Invoke-Workshop (Join-Path $PSScriptRoot 'build-ready.ps1') @($ticket)
if ($check.Code -ne 0) {
  $problems = $check.Lines | Where-Object { $_.StartsWith('- ') } | ForEach-Object { $_.Substring(2) }
  $reasons += "the build-ready check failed: $((@($problems) -join ';').Replace(';', '; '))"
}

$ticketLines = [IO.File]::ReadAllText($path).Replace("`r", '').Split("`n")

# The number of acceptance criteria in the spec, counted as the build-ready check counts them.
$spec = $false
$inside = $false
$section = @(foreach ($line in $ticketLines) {
    if ($line.StartsWith('## ')) { $spec = $line -ceq '## Spec'; continue }
    if ($spec -and $line.StartsWith('### ')) { $inside = $line -ceq '### Acceptance criteria'; continue }
    if ($spec -and $inside) { $line }
  })
$criteria = @(Remove-Comments $section |
    ForEach-Object { $_ -replace '^(\s*([-*]|[0-9]+\.)\s+)\[[ xX]?\]', '$1' } |
    Where-Object { $_ -match '^\s*([-*]|[0-9]+\.)\s+\S' }).Count

# The "Verifiable criteria:" line of the newest spec-critic comment.
$verdict = ''
$comments = $false
$critic = $false
foreach ($line in $ticketLines) {
  if ($line -ceq '## Comments') { $comments = $true; continue }
  if ($comments -and $line.StartsWith('### ')) { $critic = $line.StartsWith('### spec-critic, '); if ($critic) { $verdict = '' }; continue }
  if ($comments -and $critic -and $line.StartsWith('Verifiable criteria: ')) { $verdict = $line }
}
if ($verdict -eq '') {
  $reasons += 'spec-critic has not critiqued the spec'
}
elseif ($verdict -cne "Verifiable criteria: $criteria of $criteria" -or $criteria -eq 0) {
  $reasons += "the newest critique does not find all $criteria criteria verifiable: $verdict"
}

if ($reasons.Count -gt 0) { Exit-Refused $reasons }

$labels = @($current | ForEach-Object { if ($_ -ceq 'ready-for-spec') { 'ready-for-build' } else { $_ } })
[void](Invoke-Workshop $tracker (@('set-labels', $ticket) + $labels))
$summary = Get-Detail 'override rate'
$comment = "Graduated: $category. No person approved this spec. The build-ready check passed, spec-critic finds every criterion verifiable, the graduation policy grants $category, and the ledger is within its thresholds. Override rate: $summary. A person can still override this spec. Graduation does not set priority."
[void](Invoke-Workshop $tracker @('comment', $ticket, 'spec-graduation') -InputText "$comment`n")
Write-Line "ticket ${ticket}: ready-for-spec -> ready-for-build (graduated: $category)"
