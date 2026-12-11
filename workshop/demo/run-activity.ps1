#Requires -Version 7
# Runs one activity on one GitHub issue for the instructor demonstration.
# The PowerShell version of run-activity.sh, which describes the steps. See
# workshop/demo/README.md.
#
#   pwsh workshop/demo/run-activity.ps1 <step> <activity> <number>
#
# Exit 0 when the step did its work or had nothing to do, 1 when GitHub or a command
# failed in a way that left the issue's labels as they were, 2 for a usage error.
#
# Needs git, gh and, for agent, copilot. It does not need jq. The environment variables
# are those of run-activity.sh.

. (Join-Path $PSScriptRoot ../review/common.ps1)

$here = $PSScriptRoot -replace '\\', '/'
$root = ([IO.Path]::GetFullPath((Join-Path $PSScriptRoot ../..))) -replace '\\', '/'
$tracker = "$root/workshop/tracker/tracker.ps1"
$specChecks = "$root/workshop/specification/spec-writing/checks"
$reviewChecks = "$root/workshop/review/review/checks"

function Exit-Usage {
  Write-ErrorLine 'usage: run-activity.sh <mirror|agent|checks|apply> <triage|classification|spec-writing|implementation|review|deployment> <number>'
  exit 2
}

if ($args.Count -ne 3) { Exit-Usage }
$step = [string]$args[0]
$activity = [string]$args[1]
$number = [string]$args[2]
if ($step -cnotin @('mirror', 'agent', 'checks', 'apply')) { Exit-Usage }
if ($number -cnotmatch '\A[0-9]+\z') { Write-ErrorLine "run-activity: not a number: $number"; Exit-Usage }
$gate = $null
$prompt = $null
switch -CaseSensitive ($activity) {
  'triage' {
    $gate = "$root/workshop/intake/triage/checks/triage-gate.ps1"
    $prompt = "Triage ticket $number."
  }
  'classification' {
    $gate = "$root/workshop/intake/classification/checks/classification-gate.ps1"
    $prompt = "Classify ticket $number."
  }
  { $_ -cin @('spec-writing', 'implementation', 'review', 'deployment') } { }
  default {
    Write-ErrorLine "run-activity: the demonstration runs triage, classification, spec-writing, implementation, review and deployment, not $activity"
    Exit-Usage
  }
}

$repo = if ($env:REVIEW_REPO) { $env:REVIEW_REPO } else { $root }
$env:REVIEW_REPO = $repo
$tickets = if ($env:TRACKER_DIR) { $env:TRACKER_DIR } else { "$root/workshop/tracker/tickets" }
$runs = if ($env:DEMO_RUNS_DIR) { $env:DEMO_RUNS_DIR } else { "$root/workshop/tracker/runs" }
$temporary = if ($env:RUNNER_TEMP) { $env:RUNNER_TEMP } elseif ($env:TMPDIR) { $env:TMPDIR } else { [IO.Path]::GetTempPath().TrimEnd('\', '/') }
$work = if ($env:DEMO_WORK_DIR) { $env:DEMO_WORK_DIR } else { "$temporary/demo-$activity-$number" }
$env:GRADUATION_POLICY = if ($env:DEMO_GRADUATION_POLICY) { $env:DEMO_GRADUATION_POLICY } else { "$here/policy/graduation-policy.yml" }
$mergePolicy = if ($env:DEMO_MERGE_POLICY) { $env:DEMO_MERGE_POLICY } else { "$here/policy/merge-policy.yml" }
$buildPolicy = if ($env:DEMO_BUILD_POLICY) { $env:DEMO_BUILD_POLICY } else { "$here/policy/build-policy.yml" }
$deployPolicy = if ($env:DEMO_DEPLOY_POLICY) { $env:DEMO_DEPLOY_POLICY } else { "$here/policy/deploy-policy.yml" }

# What the demonstration rolls out: the Catalog API, which the prepared issue changes,
# probed with the request its acceptance criteria name. DEPLOY_PROBE names the bash
# version; the PowerShell versions of the Deploy samples run the .ps1 beside it.
if (-not $env:DEPLOY_APP) { $env:DEPLOY_APP = 'catalog-api' }
if (-not $env:DEPLOY_PROBE) { $env:DEPLOY_PROBE = 'workshop/demo/catalog-probe.sh' }
$deployProject = 'src/Catalog.API/Catalog.API.csproj'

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

# The lines after "## Comments" in a ticket file.
function Get-Comments([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
  $found = $false
  foreach ($line in @(Get-Lines (Read-Text $Path))) {
    if ($found) { $line }
    if ($line -ceq '## Comments') { $found = $true }
  }
}

# Lines without the blank lines at their start and their end.
function Get-Stripped([string[]]$Lines) {
  $lines = @($Lines)
  $first = 0
  while ($first -lt $lines.Count -and $lines[$first] -eq '') { $first++ }
  $last = $lines.Count - 1
  while ($last -ge $first -and $lines[$last] -eq '') { $last-- }
  if ($last -lt $first) { return }
  for ($i = $first; $i -le $last; $i++) { $lines[$i] }
}

# Lines without the blank lines at their start.
function Get-FromFirstText([string[]]$Lines) {
  $lines = @($Lines)
  $first = 0
  while ($first -lt $lines.Count -and $lines[$first] -eq '') { $first++ }
  for ($i = $first; $i -lt $lines.Count; $i++) { $lines[$i] }
}

# The lines that start with "- ", without it, joined by "; ".
function Join-Items([string]$Text) {
  ((@(Get-Lines $Text | Where-Object { $_.StartsWith('- ', [StringComparison]::Ordinal) } | ForEach-Object { $_.Substring(2) })) -join ';').Replace(';', '; ')
}

function Get-Value($Object, [string[]]$Keys) {
  foreach ($key in $Keys) {
    if ($null -eq $Object -or $Object -isnot [Collections.IDictionary] -or -not $Object.Contains($key)) { return $null }
    $Object = $Object[$key]
  }
  $Object
}

function Get-Ticket { "$tickets/$issue-issue.md" }

function Get-TicketFiles {
  if (-not (Test-Path -LiteralPath $tickets -PathType Container)) { return }
  Get-ChildItem -LiteralPath $tickets -File -Filter "$issue-*.md" | Sort-Object -Property Name -Culture ([cultureinfo]::InvariantCulture) | ForEach-Object { $_.FullName }
}

# The issue the activity works on: the number given, or for review the one mirror found.
$issue = $number
if ($activity -eq 'review' -and (Test-Path -LiteralPath "$work/issue" -PathType Leaf)) {
  $issue = Get-Trimmed (Read-Text "$work/issue")
}

# ---------------------------------------------------------------------------
# Programs.

# Runs a workshop script, given as the path of its .ps1. Its standard output and error
# go where this script's go, unless:
#   -Capture   returns standard output, as $(...) does
#   -Merge     returns standard output followed by standard error, as $(... 2>&1) does
#   -Silent    drops standard output
#   -ErrorFile writes standard error to that file
# Returns an object with Code and Output.
function Invoke-Script {
  param(
    [Parameter(Mandatory)][string]$Script,
    [string[]]$Arguments = @(),
    [string]$InputText,
    [switch]$Capture,
    [switch]$Merge,
    [switch]$Silent,
    [string]$ErrorFile
  )
  $start = [Diagnostics.ProcessStartInfo]::new((Get-Process -Id $PID).Path)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-File', $Script) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $utf8 = [Text.UTF8Encoding]::new($false)
  $giveInput = $PSBoundParameters.ContainsKey('InputText')
  if ($giveInput) { $start.RedirectStandardInput = $true; $start.StandardInputEncoding = $utf8 }
  if ($Capture -or $Merge -or $Silent) { $start.RedirectStandardOutput = $true; $start.StandardOutputEncoding = $utf8 }
  if ($Merge -or $ErrorFile) { $start.RedirectStandardError = $true; $start.StandardErrorEncoding = $utf8 }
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
    # Standard output, then standard error.
    $text = $output.Result
    if ($text -ne '' -and -not $text.EndsWith("`n")) { $text += "`n" }
    $text += $errors.Result
  } elseif ($Capture) {
    $text = $output.Result
  } elseif ($output) {
    $null = $output.Result
  }
  if ($ErrorFile) { Write-Text $ErrorFile $errors.Result }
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
    if (-not $NoErrors) { Write-ErrorLine "run-activity: ${Name}: $_" }
    return [pscustomobject]@{ Code = 127; Output = '' }
  }
  $lines = @($lines | ForEach-Object { "$_" })
  if (-not $Capture -and -not $Silent) { foreach ($line in $lines) { Write-Line $line } }
  [pscustomobject]@{ Code = $code; Output = $(if ($Capture) { Join-Text $lines } else { '' }) }
}

function Invoke-Gh {
  param([string[]]$Arguments, [switch]$Capture, [switch]$Silent, [switch]$NoErrors)
  Invoke-Tool -Name gh -Arguments $Arguments -Capture:$Capture -Silent:$Silent -NoErrors:$NoErrors
}

# git on the repository, signed in to origin with gh's token (GH_TOKEN), so that the
# checkout keeps no credentials on disk.
function Invoke-RemoteGit([string[]]$Arguments, [switch]$Quiet) {
  $all = @('-C', $repo, '-c', 'credential.helper=', '-c', 'credential.helper=!gh auth git-credential') + $Arguments
  if ($Quiet) { Invoke-Program -Program git -Arguments $all -Silent -NoErrors } else { Invoke-Program -Program git -Arguments $all }
}

function Get-TrackerLabels {
  @(Get-Lines (Invoke-Script $tracker @('labels', $issue) -Capture).Output)
}

# ---------------------------------------------------------------------------
# Steps.

function Test-Eligible {
  $path = "$work/eligible"
  (Test-Path -LiteralPath $path -PathType Leaf) -and (Get-Trimmed (Read-Text $path)) -eq 'yes'
}

function Exit-NotEligible([string]$Why) {
  Write-Text "$work/eligible" "no`n"
  Write-Line $Why
  exit 0
}

function Invoke-Mirror {
  if (Test-Path -LiteralPath $work) { Remove-Item -LiteralPath $work -Recurse -Force }
  $null = New-Item -ItemType Directory -Force -Path $work, $tickets

  $pr = $null
  if ($activity -eq 'review') {
    $view = Invoke-Gh @('pr', 'view', $number, '--json', 'number,headRefName,baseRefName,state,headRefOid,reviews') -Capture
    Write-Text "$work/pr.json" $view.Output
    if ($view.Code -ne 0) { Write-ErrorLine "run-activity: could not read pull request $number"; exit 1 }
    $pr = ConvertFrom-JsonText $view.Output
    $head = "$(Get-Value $pr 'headRefName')".Replace("`r", '')
    $base = "$(Get-Value $pr 'baseRefName')".Replace("`r", '')
    $state = "$(Get-Value $pr 'state')".Replace("`r", '')
    if ($head -cnotmatch '\Acandidate/[0-9]+\z' -or $base -cne 'main' -or $state -cne 'OPEN') {
      Exit-NotEligible "pull request $number is not an open pull request from a candidate branch into main: nothing to review"
    }
    $script:issue = $head.Substring('candidate/'.Length)
    Write-Text "$work/issue" "$script:issue`n"
  }

  $view = Invoke-Gh @('issue', 'view', $script:issue, '--json', 'number,title,body,labels,comments') -Capture
  Write-Text "$work/issue.json" $view.Output
  if ($view.Code -ne 0) { Write-ErrorLine "run-activity: could not read issue $script:issue"; exit 1 }
  $data = ConvertFrom-JsonText $view.Output

  foreach ($old in @(Get-TicketFiles)) { Remove-Item -LiteralPath $old -Force }
  # The title, body and comments are data. They are written to the ticket file and
  # never reach a command line. A comment the factory posted starts with the tracker's
  # own "### <author>, <time>" heading and is kept as it is; any other gets one.
  $path = Get-Ticket
  $approvals = @()
  if ($activity -eq 'review') {
    # An approving review of a commit is the approval of that revision, as approve.sh writes it.
    foreach ($review in @(Get-Value $pr 'reviews')) {
      if ($null -eq $review) { continue }
      $oid = "$(Get-Value $review 'commit','oid')"
      $login = "$(Get-Value $review 'author','login')"
      if ("$(Get-Value $review 'state')" -cne 'APPROVED' -or $oid -eq '') { continue }
      if ($login -cnotmatch '\A[A-Za-z0-9-]+\z') { continue }
      $approvals += @('', "### $login, $(Get-Value $review 'submittedAt')", '', "Approved ``candidate/$script:issue`` at ``$oid``.")
    }
  }
  $title = "$(Get-Value $data 'title')"
  if ($null -eq (Get-Value $data 'title')) { $title = 'null' }
  $body = "$(Get-Value $data 'body')"
  $comments = @(Get-Value $data 'comments' | Where-Object { $null -ne $_ })
  $text = [Text.StringBuilder]::new()
  [void]$text.Append("---`nid: $script:issue`ntitle: $($title.Replace("`r", '').Replace("`n", ''))`nlabels: `n---`n`n")
  [void]$text.Append($body + "`n")
  if ($comments.Count -gt 0) {
    [void]$text.Append("`n## Comments`n")
    foreach ($comment in $comments) {
      $commentBody = "$(Get-Value $comment 'body')".Replace("`r", '')
      if ($commentBody.StartsWith('### ', [StringComparison]::Ordinal)) {
        [void]$text.Append("`n$commentBody`n")
      } else {
        $author = Get-Value $comment 'author','login'
        if ($null -eq $author) { $author = 'someone' }
        [void]$text.Append("`n### $author, $(Get-Value $comment 'createdAt')`n`n$commentBody`n")
      }
    }
  }
  if ($approvals.Count -gt 0) {
    if ($comments.Count -eq 0) { [void]$text.Append("`n## Comments`n") }
    [void]$text.Append((Join-Text $approvals))
  }
  Write-Text "$path.new" $text.ToString().Replace("`r", '')
  Move-Item -LiteralPath "$path.new" -Destination $path -Force

  $labels = @()
  foreach ($label in @(Get-Value $data 'labels')) {
    $name = "$(Get-Value $label 'name')".Replace("`r", '')
    if ($name.Contains(',')) { Write-ErrorLine "run-activity: label '$name' has a comma; the tracker cannot hold it, and it is left out" }
    else { $labels += $name }
  }
  if ((Invoke-Script $tracker (@('set-labels', $script:issue) + $labels) -Silent).Code -ne 0) { exit 1 }
  Write-Text "$work/labels-before" $(if ($labels.Count -gt 0) { Join-Text $labels } else { "`n" })
  Copy-Item -LiteralPath $path -Destination "$work/ticket.md" -Force
  Copy-Item -LiteralPath $path -Destination "$work/mirrored.md" -Force

  $eligible = Invoke-Script "$root/workshop/escalation/eligible.ps1" @($script:issue, $activity) -Capture
  $reason = Get-Trimmed $eligible.Output
  if ($eligible.Code -ne 0) { Exit-NotEligible "issue ${script:issue}: $reason" }

  if ($activity -eq 'implementation' -or $activity -eq 'deployment') {
    # The state label starts the activity only for a category a person authorized.
    $policy = $buildPolicy
    $key = 'auto-trigger'
    $what = 'triggers the implementation agent'
    $who = 'A developer runs it.'
    if ($activity -eq 'deployment') {
      $policy = $deployPolicy
      $key = 'auto-deploy'
      $what = 'rolls out'
      $who = 'A developer runs the rollout command.'
    }
    $type = @($labels | Where-Object { $_.StartsWith('type:', [StringComparison]::Ordinal) } | ForEach-Object { $_.Substring(5) } | Select-Object -First 1)
    $size = @($labels | Where-Object { $_.StartsWith('size:', [StringComparison]::Ordinal) } | ForEach-Object { $_.Substring(5) } | Select-Object -First 1)
    $category = "$($type -join '')/$($size -join '')"
    $authorized = @(Get-Lines (Read-Text $policy) | ForEach-Object {
        $match = [regex]::Match($_, "^${key}:\s*([^\s#]+)")
        if ($match.Success) { $match.Groups[1].Value }
      })
    if ($authorized -cnotcontains $category) {
      Exit-NotEligible "issue $script:issue is $category. The demonstration $what by itself only for $($authorized -join ', ') ($policy). $who"
    }
  }

  if ($activity -eq 'implementation' -or $activity -eq 'review') {
    if ((Invoke-Program -Program git -Arguments @('-C', $repo, 'show-ref', '--verify', '--quiet', 'refs/heads/main')).Code -ne 0) {
      Write-ErrorLine "run-activity: there is no branch main in $repo"
      exit 1
    }
    if ((Invoke-RemoteGit @('ls-remote', '--exit-code', '--heads', 'origin', "candidate/$script:issue") -Quiet).Code -eq 0) {
      if ((Invoke-RemoteGit @('fetch', '-q', 'origin', "+refs/heads/candidate/$($script:issue):refs/heads/candidate/$script:issue")).Code -ne 0) {
        Write-ErrorLine "run-activity: could not fetch candidate/$script:issue"
        exit 1
      }
    } elseif ($activity -eq 'review') {
      Write-ErrorLine "run-activity: origin has no branch candidate/$script:issue"
      exit 1
    }
  }

  Write-Text "$work/eligible" "yes`n"
  Write-Line "issue ${script:issue}: $reason"
}

# The flags every agent run gets. Shell commands are allowed one by one.
$copilotFlags = @('-s', '--no-ask-user', '--no-auto-update', '--disable-builtin-mcps', '--disallow-temp-dir',
  '--deny-tool=url', '--secret-env-vars=GH_TOKEN,COPILOT_GITHUB_TOKEN')

function Invoke-Agent {
  if (-not (Test-Eligible)) {
    Write-Line "issue ${issue}: not eligible for $activity; no agent runs"
    return 0
  }
  $null = New-Item -ItemType Directory -Force -Path $runs
  $status = 0
  switch ($activity) {
    { $_ -in 'triage', 'classification' } {
      Remove-Item -LiteralPath "$runs/$issue-$activity.json" -Force -ErrorAction Ignore
      $status = (Invoke-Tool copilot @('-p', $prompt, '--agent', $activity, '-s', '--no-ask-user', '--no-auto-update',
          '--disable-builtin-mcps', '--disallow-temp-dir',
          '--allow-tool=read', '--allow-tool=write', '--deny-tool=shell', '--deny-tool=url',
          '--secret-env-vars=GH_TOKEN,COPILOT_GITHUB_TOKEN')).Code
    }
    'spec-writing' {
      $status = (Invoke-Tool copilot (@('-p', "Draft the spec of ticket $issue with the to-spec skill.") + $copilotFlags + @(
            '--allow-tool=read',
            '--allow-tool=shell(bash workshop/tracker/tracker.sh show:*)',
            '--allow-tool=shell(bash workshop/tracker/tracker.sh labels:*)',
            '--allow-tool=shell(bash workshop/specification/spec-writing/checks/write-spec.sh:*)'))).Code
      $critic = (Invoke-Tool copilot (@('-p', "Critique the spec of ticket $issue.", '--agent', 'spec-critic') + $copilotFlags + @(
            '--allow-tool=read',
            '--allow-tool=shell(bash workshop/tracker/tracker.sh show:*)',
            '--allow-tool=shell(bash workshop/tracker/tracker.sh comment:*)'))).Code
      if ($critic -ne 0) { $status = $critic }
    }
    'implementation' {
      Remove-Item -LiteralPath "$runs/$issue-implementation-escalation.md" -Force -ErrorAction Ignore
      # The Build lab's own invocation, with its allow and deny lists. It adds --no-ask-user itself.
      $saved = $env:IMPLEMENT_COPILOT
      if (-not $env:IMPLEMENT_COPILOT) {
        $env:IMPLEMENT_COPILOT = 'copilot ' + (($copilotFlags | ForEach-Object { if ($_ -ceq '--no-ask-user') { '' } else { $_ } }) -join ' ')
      }
      $status = (Invoke-Script "$root/workshop/build/implementation/samples/implement.ps1" @($issue)).Code
      $env:IMPLEMENT_COPILOT = $saved
    }
    'deployment' {
      Write-Line "issue ${issue}: deployment runs no agent; the apply step deploys and rolls out"
      return 0
    }
    'review' {
      Remove-Item -LiteralPath "$runs/$issue-review.json" -Force -ErrorAction Ignore
      $status = (Invoke-Tool copilot (@('-p', "Review the candidate of ticket $issue.", '--agent', 'candidate-review') + $copilotFlags + @(
            '--allow-tool=read', '--allow-tool=write',
            '--allow-tool=shell(git diff:*)', '--allow-tool=shell(git show:*)',
            '--allow-tool=shell(bash workshop/review/candidate.sh show:*)',
            '--allow-tool=shell(bash workshop/tracker/tracker.sh show:*)',
            '--allow-tool=shell(bash workshop/escalation/eligible.sh:*)'))).Code
    }
  }
  Write-Text "$work/agent-status" "$status`n"
  if ($status -ne 0) { Write-Line "issue ${issue}: copilot exited $status; what the agent left decides what happens next" }
  return 0
}

# Puts the mirrored ticket back, or the one the checks step saved, and keeps what the
# agents left in $work/agent.md.
function Restore-Ticket {
  Remove-Item -LiteralPath "$work/agent.md" -Force -ErrorAction Ignore
  foreach ($path in @(Get-TicketFiles)) {
    if (-not (Test-Path -LiteralPath "$work/agent.md")) { Copy-Item -LiteralPath $path -Destination "$work/agent.md" }
    Remove-Item -LiteralPath $path -Force
  }
  Copy-Item -LiteralPath "$work/ticket.md" -Destination "$tickets/$issue-issue.md" -Force
}

function Invoke-Checks {
  if ($activity -ne 'review') {
    Write-ErrorLine 'run-activity: only review has a checks step'
    exit 2
  }
  if (-not (Test-Eligible)) {
    Write-Line "issue ${issue}: not eligible for review; no check runs"
    return 0
  }
  Restore-Ticket
  if ((Invoke-Script "$reviewChecks/run-checks.ps1" @($issue)).Code -eq 2) {
    Write-ErrorLine 'run-activity: the checks runner changed nothing'
    return 1
  }
  # The results stay on the ticket that apply starts from.
  Copy-Item -LiteralPath "$tickets/$issue-issue.md" -Destination "$work/ticket.md" -Force
  return 0
}

# Replaces the trigger label with escalate to human and writes the three-part record.
function Invoke-Escalate([string]$Author, [string]$Trigger, [string]$What, [string]$Tried, [string]$Decision) {
  $record = "What happened: $What`n`nWhat was tried: $Tried`n`nDecision needed: $Decision`n"
  $null = Invoke-Script "$root/workshop/escalation/escalate.ps1" @($issue, $Trigger, $Author, '--by', "the $activity workflow of the demonstration") -InputText $record -Silent
  Write-Line "issue ${issue}: $Trigger -> escalate to human"
}

function Get-CritiqueCount([string]$Path) {
  @(Get-Comments $Path | Where-Object { $_.StartsWith('### spec-critic, ', [StringComparison]::Ordinal) }).Count
}

# Specification: the draft goes into the ticket with the lab's command, the newest
# critique of this run is kept, and graduation decides.
function Invoke-DecideSpec {
  $tried = 'the workflow ran to-spec and then spec-critic, once each. The demonstration runs one round between them. No label moved before this escalation.'
  $decision = 'edit the spec in the issue body and approve it by replacing `escalate to human` with `ready-for-build`, or replace it with `ready-for-spec` to have to-spec draft again.'
  $spec = @()
  if (Test-Path -LiteralPath "$work/agent.md") {
    $inside = $false
    foreach ($line in @(Get-Lines (Read-Text "$work/agent.md"))) {
      if ($line.StartsWith('## ', [StringComparison]::Ordinal)) { $inside = $line -ceq '## Spec' }
      if ($inside) { $spec += $line }
    }
    # As $(...) keeps it: without the blank lines at its end.
    $spec = @(Get-Lines (Get-Trimmed (Join-Text $spec)))
  }
  if ($spec.Count -eq 0) {
    Invoke-Escalate spec-writing ready-for-spec 'to-spec wrote no spec into the ticket.' $tried $decision
    return 0
  }
  $written = Invoke-Script "$specChecks/write-spec.ps1" @($issue) -InputText (Join-Text $spec) -Merge
  # Exit 1: the round limit was reached, and the command escalated the ticket itself.
  if ($written.Code -eq 1) {
    Write-Line (Get-Trimmed $written.Output)
    return 0
  }
  if ($written.Code -ne 0) {
    Invoke-Escalate spec-writing ready-for-spec "the spec could not be written into the ticket: $(Get-Trimmed $written.Output)" $tried $decision
    return 0
  }

  # The critiques in the ticket before the agents ran, and after.
  $before = Get-CritiqueCount "$work/ticket.md"
  $after = Get-CritiqueCount "$work/agent.md"
  if ($after -le $before) {
    Invoke-Escalate spec-writing ready-for-spec 'spec-critic did not critique this draft.' $tried $decision
    return 0
  }
  $n = 0
  $inside = $false
  $critique = foreach ($line in @(Get-Comments "$work/agent.md")) {
    if ($line.StartsWith('### spec-critic, ', [StringComparison]::Ordinal)) {
      $n++
      if ($n -eq $after) { $inside = $true; continue }
    }
    if ($inside -and $line.StartsWith('### ', [StringComparison]::Ordinal)) { $inside = $false }
    if ($inside) { $line }
  }
  $null = Invoke-Script $tracker @('comment', $issue, 'spec-critic') -InputText (Join-Text @(Get-Stripped @($critique)))

  $graduation = Invoke-Script "$specChecks/graduate.ps1" @($issue) -Merge
  $text = Get-Trimmed $graduation.Output
  Write-Line $text
  switch ($graduation.Code) {
    0 { }
    1 {
      Invoke-Escalate spec-writing ready-for-spec "the spec did not graduate, so a person approves it. $(Join-Items $text)." $tried $decision
    }
    default { Write-ErrorLine 'run-activity: graduation changed nothing'; return 1 }
  }
  return 0
}

# Build: the agent's own escalation record wins. Without one the handoff command
# decides, and a refusal escalates with the runner's record.
function Invoke-DecideBuild {
  $record = "$runs/$issue-implementation-escalation.md"
  $problems = ''
  $escalate = "$root/workshop/build/implementation/checks/escalate.ps1"
  if (Test-Path -LiteralPath $record -PathType Leaf) {
    if ((Invoke-Script $escalate @($issue, $record) -ErrorFile "$work/escalate.err").Code -eq 0) { return 0 }
    $problems = " It wrote an escalation record without the three parts: $(Join-Items (Read-Text "$work/escalate.err"))."
  } else {
    $handoff = Invoke-Script "$root/workshop/build/implementation/checks/handoff.ps1" @($issue) -Merge
    $text = Get-Trimmed $handoff.Output
    if ($handoff.Code -eq 0) {
      Write-Line $text
      Write-Text "$work/decision" "handed-over`n"
      return 0
    }
    $refusal = (@(Get-Lines $text | ForEach-Object { $_ -replace '^ticket [0-9]*: ', '' })) -join ' '
    $problems = " The handoff command refused: $refusal"
  }
  $agentStatus = if (Test-Path -LiteralPath "$work/agent-status") { Get-Trimmed (Read-Text "$work/agent-status") } else { 'unknown' }
  Write-Text "$work/record.md" (Join-Text @(
      "What happened: the implementation agent ended without a candidate that the handoff command accepts.$problems"
      "What was tried: the workflow ran the implementation agent once with headless Copilot CLI (exit code $agentStatus), then the handoff command. Nothing was pushed."
      "Decision needed: read the workflow run's log, then implement the ticket by hand on candidate/$issue, or replace ``escalate to human`` with ``ready-for-build`` to run the agent again."
    ))
  if ((Invoke-Script $escalate @($issue, "$work/record.md")).Code -ne 0) { return 1 }
  return 0
}

# Review: the findings check, the risk assessment and the merge check with the
# demonstration's policy. A merge the merge check decides is made on GitHub.
function Invoke-DecideReview {
  $status = (Invoke-Script "$reviewChecks/record-findings.ps1" @($issue, "$runs/$issue-review.json")).Code
  if ($status -eq 1) { return 0 }
  if ($status -ne 0) { Write-ErrorLine 'run-activity: the findings check changed nothing'; return 1 }
  if ((Invoke-Script "$root/workshop/review/review/samples/assess-risk.ps1" @($issue)).Code -ne 0) { return 1 }
  $status = (Invoke-Script "$reviewChecks/merge-gate.ps1" @($issue, '--policy', $mergePolicy)).Code
  switch ($status) {
    0 {
      $revision = ''
      $inside = $false
      foreach ($line in @(Get-Lines (Read-Text (Get-Ticket)))) {
        if ($line -ceq '```provenance') { $inside = $true; continue }
        if ($inside -and $line -ceq '```') { $inside = $false }
        if ($inside -and $line.StartsWith('revision: ', [StringComparison]::Ordinal)) { $revision = $line.Substring(10) }
      }
      if ((Invoke-Gh @('pr', 'merge', $number, '--merge', '--match-head-commit', $revision)).Code -ne 0) {
        Write-ErrorLine "run-activity: GitHub did not merge pull request $number; no label moved"
        return 1
      }
      $null = Invoke-Script $tracker @('comment', $issue, 'demo-runner') -InputText "Accepted revision ``$revision`` of ``candidate/$issue``: pull request #$number merged into ``main``.`n"
    }
    { $_ -in 1, 3 } { }
    default { Write-ErrorLine 'run-activity: the merge check changed nothing'; return 1 }
  }
  return 0
}

# Deploy: the accepted revision is the one in the merge check's last provenance block
# with decision: ready-for-deploy. It is built and deployed as a new revision of the
# Catalog API with no traffic, and the rollout command takes it through the steps in
# the deploy policy, under the grants there. A revision that exists is not deployed
# again: the rollout goes on from its exposure, as the rollout command does after a hold.
function Invoke-DecideDeploy {
  $decision = "check the accepted revision and the environment, then replace ``escalate to human`` with ``ready-for-deploy`` to run the rollout again, or roll out by hand with the Deploy lab's commands."
  $accepted = ''
  $inside = $false
  $revision = ''
  $decided = ''
  foreach ($line in @(Get-Comments (Get-Ticket))) {
    if ($line -ceq '```provenance') { $inside = $true; $revision = ''; $decided = ''; continue }
    if ($inside -and $line -ceq '```') {
      $inside = $false
      if ($decided -ceq 'ready-for-deploy') { $accepted = $revision }
      continue
    }
    if ($inside -and $line.StartsWith('revision: ', [StringComparison]::Ordinal)) { $revision = $line.Substring(10) }
    if ($inside -and $line.StartsWith('decision: ', [StringComparison]::Ordinal)) { $decided = $line.Substring(10) }
  }
  if ($accepted -cnotmatch '\A[0-9a-f]{40}\z') {
    Invoke-Escalate deployment ready-for-deploy "the issue names no accepted revision: no comment holds a provenance block with ``decision: ready-for-deploy`` and a full commit id." `
      "the workflow read the issue's comments and deployed nothing." $decision
    return 0
  }
  if ((Invoke-Program -Program git -Arguments @('-C', $repo, 'merge-base', '--is-ancestor', $accepted, 'main') -Silent -NoErrors).Code -ne 0) {
    Invoke-Escalate deployment ready-for-deploy "the accepted revision ``$accepted`` is not on ``main``." `
      "the workflow looked for it in the history of ``main`` and deployed nothing." $decision
    return 0
  }

  # The first value of a rule of the deploy policy, without spaces.
  $policyLines = @(Get-Lines (Read-Text $deployPolicy))
  $ruleOf = {
    param([string]$Key)
    foreach ($line in $policyLines) {
      $match = [regex]::Match($line, "^${Key}:\s*([^#]*)")
      if ($match.Success) { return $match.Groups[1].Value.Replace(' ', '') }
    }
    ''
  }
  $grants = & $ruleOf 'grants'
  $steps = & $ruleOf 'steps'
  $settle = if ($env:DEMO_ROLLOUT_SETTLE) { $env:DEMO_ROLLOUT_SETTLE } else { '120' }
  $scope = @('--resource-group', $(if ($env:AZURE_RESOURCE_GROUP) { $env:AZURE_RESOURCE_GROUP } else { 'rg-software-factory-workshop' }))
  if ($env:AZURE_SUBSCRIPTION_ID) { $scope += @('--subscription', $env:AZURE_SUBSCRIPTION_ID) }

  $suffix = "t$issue-$(Get-Short $accepted)"
  $name = "$($env:DEPLOY_APP)--$suffix"
  $shown = Invoke-Tool az (@('containerapp', 'revision', 'show', '--name', $env:DEPLOY_APP, '--revision', $name) + $scope +
    @('--query', 'properties.active', '--output', 'tsv')) -Capture -NoErrors
  $active = (Get-Trimmed $shown.Output).Replace("`r", '')
  if ($active -ne '') {
    if ($active -cin 'true', 'True') {
      Write-Line "issue ${issue}: $name exists; the rollout goes on from its exposure"
    } else {
      Write-Line "issue ${issue}: $name was rolled back by an earlier run and is not deployed again. The change needs a new accepted revision."
      return 0
    }
  } else {
    $limit = Invoke-Script "$root/workshop/escalation/limit.ps1" @('deploy') -Capture -ErrorFile "$work/limit.err"
    $retries = 0
    if ($limit.Code -eq 0 -and (Get-Trimmed $limit.Output) -match '\A[0-9]+\z') { $retries = [int](Get-Trimmed $limit.Output) }
    $tries = 0
    $saved = $env:DEPLOY_REPOSITORY
    $env:DEPLOY_REPOSITORY = $repo
    while ($true) {
      $tries++
      $deployed = Invoke-Script "$root/workshop/deploy/deployment/samples/deploy-revision.ps1" (@('deploy',
          '--suffix', $suffix, '--source', $accepted, '--project', $deployProject) + $scope) -Merge
      $output = Get-Trimmed $deployed.Output
      if ($deployed.Code -eq 0) { break }
      if ($tries -gt $retries) {
        $env:DEPLOY_REPOSITORY = $saved
        Write-Line $output
        $lastLine = @(Get-Lines $output) | Select-Object -Last 1
        Invoke-Escalate deployment ready-for-deploy "the deployment of ``$accepted`` as $name failed: $lastLine" `
          "``deploy-revision.sh deploy --suffix $suffix --source $accepted``, $tries times, as Deploy's limit in ``workshop/escalation/limits.yml`` allows. No traffic moved." $decision
        return 0
      }
    }
    $env:DEPLOY_REPOSITORY = $saved
    Write-Line $output
    $lastLine = @(Get-Lines $output) | Select-Object -Last 1
    $comment = "Deployed the accepted revision ``$accepted`` as ``$name``, with no traffic.`n`n" + '```' + "`n$lastLine`n" + '```' + "`n"
    $null = Invoke-Script $tracker @('comment', $issue, 'deployment') -InputText $comment
  }
  $null = Invoke-Script $tracker @('comment', $issue, 'deployment') -InputText ("Rollout of ``$name`` in steps of $($steps.Replace(',', ', '))%, under the standing grants ``$grants`` in ``workshop/demo/policy/deploy-policy.yml``. No person approves a traffic change. Missing or inconclusive evidence holds.`n")

  $rollout = Invoke-Script "$root/workshop/deploy/release-control/samples/rollout.ps1" (@('--ticket', $issue, '--revision', $name,
      '--steps', $steps, '--auto', $grants, '--evidence-dir', $runs, '--settle', $settle) + $scope) -InputText ''
  if ($rollout.Code -in 0, 1, 2, 3) { return 0 }
  Write-ErrorLine 'run-activity: the rollout command did not run'
  return 1
}

# Sets a commit status on the pull request's head for each check the runner ran.
function Set-Statuses {
  $block = @()
  $last = @()
  $inside = $false
  foreach ($line in @(Get-Comments (Get-Ticket))) {
    if ($line -ceq '```checks') { $inside = $true; $block = @(); continue }
    if ($inside -and $line -ceq '```') { $inside = $false; $last = $block; continue }
    if ($inside) { $block += $line }
  }
  $revision = (@($last | Where-Object { $_.StartsWith('revision: ', [StringComparison]::Ordinal) } | ForEach-Object { $_.Substring(10) })) -join "`n"
  if ($revision -eq '') { return }
  foreach ($line in $last) {
    $match = [regex]::Match($line, '^check ([^:]*): .*')
    if (-not $match.Success) { continue }
    $name = $match.Groups[1].Value
    $at = $line.LastIndexOf(': ', [StringComparison]::Ordinal)
    $result = $line.Substring($at + 2)
    $state = if ($result -ceq 'passed') { 'success' } else { 'failure' }
    $short = $revision.Substring(0, [Math]::Min(7, $revision.Length))
    $set = Invoke-Gh @('api', '--method', 'POST', "repos/{owner}/{repo}/statuses/$revision",
      '-f', "state=$state", '-f', "context=factory/$name", '-f', "description=The $name check $result on $short") -Silent
    if ($set.Code -ne 0) { Write-ErrorLine "run-activity: could not set the status of $name" }
  }
}

function Invoke-Apply {
  if (-not (Test-Eligible)) {
    Write-Line "issue ${issue}: not eligible for $activity; nothing to apply"
    return 0
  }
  # Whatever the agents did to the mirrored ticket is undone. Only the lab's commands change it.
  Restore-Ticket
  $path = Get-Ticket

  switch ($activity) {
    { $_ -in 'triage', 'classification' } {
      $result = Invoke-Script $gate @($issue, "$runs/$issue-$activity.json", '--agent', $activity) -Merge
      Write-Line (Get-Trimmed $result.Output)
      if ($result.Code -eq 2) {
        Write-ErrorLine 'run-activity: the schema check changed nothing'
        return 1
      }
    }
    'spec-writing' { if ((Invoke-DecideSpec) -ne 0) { return 1 } }
    'implementation' { if ((Invoke-DecideBuild) -ne 0) { return 1 } }
    'deployment' { if ((Invoke-DecideDeploy) -ne 0) { return 1 } }
    'review' {
      # The statuses go first: a ruleset that requires them would refuse the merge otherwise.
      Set-Statuses
      if ((Invoke-DecideReview) -ne 0) { return 1 }
    }
  }

  # The spec goes into the issue body: the ticket's body without its comments.
  $lines = @(Get-Lines (Read-Text $path))
  if ($activity -eq 'spec-writing' -and $lines -ccontains '## Spec') {
    $front = $false
    $inBody = $false
    $body = for ($i = 0; $i -lt $lines.Count; $i++) {
      $line = $lines[$i]
      if ($i -eq 0 -and $line -ceq '---') { $front = $true; continue }
      if ($front) { if ($line -ceq '---') { $front = $false; $inBody = $true }; continue }
      if ($line -ceq '## Comments') { break }
      if ($inBody) { $line }
    }
    Write-Text "$work/body.md" (Join-Text @(Get-Stripped @($body)))
    if ((Invoke-Gh @('issue', 'edit', $issue, '--body-file', "$work/body.md") -Silent).Code -ne 0) {
      Write-ErrorLine "run-activity: could not write the spec into issue $issue; no label moved"
      return 1
    }
  }

  # The comments the commands added, without the heading the tracker puts above the first one.
  $skip = @(Get-Comments "$work/mirrored.md").Count
  $added = @(Get-FromFirstText @(Get-Comments $path | Select-Object -Skip $skip))
  Write-Text "$work/comment.md" (Join-Text $added)
  if ($added.Count -gt 0) {
    if ((Invoke-Gh @('issue', 'comment', $issue, '--body-file', "$work/comment.md") -Silent).Code -ne 0) {
      Write-ErrorLine "run-activity: could not comment on issue $issue; no label moved"
      return 1
    }
    if ($activity -eq 'review') {
      if ((Invoke-Gh @('pr', 'comment', $number, '--body-file', "$work/comment.md") -Silent).Code -ne 0) {
        Write-ErrorLine "run-activity: could not comment on pull request $number"
      }
    }
  }

  $before = @(Get-Lines (Read-Text "$work/labels-before") | Where-Object { $_ -ne '' })
  $after = @(Get-TrackerLabels | Where-Object { $_ -ne '' })
  $edit = @()
  foreach ($label in $after) { if ($before -cnotcontains $label) { $edit += @('--add-label', $label) } }
  foreach ($label in $before) { if ($after -cnotcontains $label) { $edit += @('--remove-label', $label) } }
  if ($edit.Count -gt 0) {
    if ((Invoke-Gh (@('issue', 'edit', $issue) + $edit) -Silent).Code -ne 0) {
      Write-ErrorLine "run-activity: could not move the labels of issue $issue"
      return 1
    }
  }

  # Build hands over a pull request. Its event starts Review, so it comes after the labels.
  $decided = if (Test-Path -LiteralPath "$work/decision") { Get-Trimmed (Read-Text "$work/decision") } else { '' }
  if ($activity -eq 'implementation' -and $decided -eq 'handed-over') {
    if ((Invoke-RemoteGit @('push', '-q', 'origin', "+refs/heads/candidate/$($issue):refs/heads/candidate/$issue")).Code -ne 0) {
      Write-ErrorLine "run-activity: could not push candidate/$issue"
      return 1
    }
    $open = ''
    $list = Invoke-Gh @('pr', 'list', '--head', "candidate/$issue", '--base', 'main', '--state', 'open', '--json', 'number') -Capture -NoErrors
    try {
      if ($list.Output.Trim() -ne '') {
        $first = @(ConvertFrom-JsonText $list.Output)[0]
        if ($first -is [Collections.IList]) { $first = $first[0] }
        $value = Get-Value $first 'number'
        if ($null -ne $value) { $open = "$value" }
      }
    } catch { $open = '' }
    if ($open -eq '') {
      $data = ConvertFrom-JsonText (Read-Text "$work/issue.json")
      $title = "$(Get-Value $data 'title')".Replace("`r", '').Replace("`n", '')
      Write-Text "$work/pr-body.md" "Implements #$issue. The implementation agent made this change, and the handoff command handed it to Review.`n"
      if ((Invoke-Gh @('pr', 'create', '--base', 'main', '--head', "candidate/$issue", '--title', "Ticket ${issue}: $title", '--body-file', "$work/pr-body.md")).Code -ne 0) {
        Write-ErrorLine "run-activity: could not open the pull request of candidate/$issue"
        return 1
      }
    } else {
      Write-Line "issue ${issue}: pull request #$open has the new commits"
    }
  }

  # A verified rollout closed the ticket: the issue closes last, with the evidence on it.
  if ($activity -eq 'deployment' -and (Get-Trimmed (Invoke-Script $tracker @('state', $issue) -Capture).Output) -ceq 'closed') {
    if ((Invoke-Gh @('issue', 'close', $issue, '--reason', 'completed') -Silent).Code -ne 0) {
      Write-ErrorLine "run-activity: could not close issue $issue"
      return 1
    }
  }

  if ((Get-TrackerLabels) -ccontains 'escalate to human' -and $before -cnotcontains 'escalate to human') {
    Write-Line "::warning::issue $issue was escalated to a human by $activity"
  }
  return 0
}

$code = switch ($step) {
  'mirror' { Invoke-Mirror; 0 }
  'agent' { Invoke-Agent }
  'checks' { Invoke-Checks }
  'apply' { Invoke-Apply }
}
exit ([int]@($code)[-1])
