#Requires -Version 7
# The merge gate. The PowerShell version of merge-gate.sh: the same arguments, decisions,
# output, exit codes and comments. merge-gate.sh describes the decisions in full.
#
#   pwsh workshop/review/review/checks/merge-gate.ps1 <ticket number> [--policy <file>]
#
# Exit 0: merged, and ready-for-review became ready-for-deploy.
# Exit 1: a check failed, a review finding blocks or the candidate does not merge
#   cleanly. The ticket goes back to ready-for-build, or to escalate to human once
#   Review's round limit is reached.
# Exit 3: held, and nothing changed: a result, the review findings or approvals are missing.
# Exit 2: a usage error, a ticket that is not eligible for review, a ticket with no
#   candidate or a policy the gate cannot use, and nothing changed.
# REVIEW_REPO and REVIEW_TARGET pass through to workshop/review/candidate.ps1. LIMITS_FILE
# passes through to workshop/escalation/limit.ps1. TRACKER_DIR and TRACKER_NOW pass
# through to the tracker.

. (Join-Path $PSScriptRoot ../../common.ps1)
$tracker = Join-Path $PSScriptRoot ../../../tracker/tracker.ps1
$repo = if ($env:REVIEW_REPO) { $env:REVIEW_REPO } else { (Get-Trimmed (Invoke-Git -Arguments @('-C', $PSScriptRoot, 'rev-parse', '--show-toplevel')).Output) }
$env:REVIEW_REPO = $repo
$target = if ($env:REVIEW_TARGET) { $env:REVIEW_TARGET } else { 'main' }

function Exit-Usage {
  Write-ErrorLine 'usage: merge-gate.sh <ticket number> [--policy <file>]'
  exit 2
}

if ($args.Count -lt 1) { Exit-Usage }
$ticket = [string]$args[0]
$policy = Join-Path $PSScriptRoot merge-policy.yml
for ($i = 1; $i -lt $args.Count) {
  if ($args[$i] -eq '--policy' -and $i + 1 -lt $args.Count) { $policy = [string]$args[$i + 1]; $i += 2 }
  else { Exit-Usage }
}
if ((Invoke-Workshop $tracker @('path', $ticket) -Silent).Code -ne 0) { exit 2 }
$eligible = Invoke-Workshop (Join-Path $PSScriptRoot ../../../escalation/eligible.ps1) @($ticket, 'review') -Capture
if ($eligible.Code -ne 0) { Write-ErrorLine "merge-gate: $(Get-Trimmed $eligible.Output)"; exit 2 }

# The policy: "required-checks: <name>, <name>" and "approvals: <number>".
if (-not (Test-Path -LiteralPath $policy -PathType Leaf)) { Write-ErrorLine "merge-gate: there is no policy file at $policy"; exit 2 }
$rules = @(Get-Lines ([IO.File]::ReadAllText($policy)) | ForEach-Object { ($_ -replace '#.*', '') -replace '\s+$', '' } | Where-Object { $_ -notmatch '^\s*$' })
if ($rules.Count -eq 0) {
  Write-ErrorLine "merge-gate: the policy $policy has no rules. Write the rules for a merge in it: see the lab guide, workshop/review/review/README.md."
  exit 2
}
$requiredChecks = @()
$approvalsNeeded = ''
$reviewRequired = $false
$autoCategory = ''
$autoRisk = ''
$problems = [Collections.Generic.List[string]]::new()
foreach ($rule in $rules) {
  $key = $rule -replace '^\s*([^:]*):?.*', '$1'
  $value = $rule -replace '^[^:]*:?\s*', ''
  switch -CaseSensitive ($key) {
    'required-checks' {
      $requiredChecks = @($value -split ',' | ForEach-Object { $_.Trim() } | Where-Object { $_ -ne '' } | ForEach-Object { $_ -split '\s+' })
    }
    'approvals' {
      if ($value -notmatch '^[0-9]+$') { $problems.Add("approvals is '$value': it must be a whole number of 1 or more") }
      elseif ([decimal]$value -ge 1) { $approvalsNeeded = $value }
      else { $problems.Add('approvals is 0: every merge needs at least one person to approve it') }
    }
    'review-findings' {
      if ($value -ceq 'required') { $reviewRequired = $true }
      elseif ($value -ceq 'optional') { $reviewRequired = $false }
      else { $problems.Add("review-findings is '$value': it must be required or optional") }
    }
    'auto-merge' {
      if ($value -cmatch '^[a-z0-9-]+/[a-z0-9-]+$') { $autoCategory = $value }
      else { $problems.Add("auto-merge is '$value': it names one category, <type>/<size>, such as bug/small") }
    }
    'auto-merge-risk' {
      if ($value -ceq 'low' -or $value -ceq 'medium') { $autoRisk = $value }
      elseif ($value -ceq 'high') { $problems.Add('auto-merge-risk is high: a high-risk candidate never merges without approval') }
      else { $problems.Add("auto-merge-risk is '$value': it must be low or medium") }
    }
    default { $problems.Add("'$key' is not a rule of the merge-gate policy: the rules are required-checks, review-findings, approvals, auto-merge and auto-merge-risk") }
  }
}
if ($approvalsNeeded -eq '' -and $problems.Count -eq 0) { $problems.Add('the policy has no approvals rule') }
if ($autoRisk -ne '' -and $autoCategory -eq '' -and $problems.Count -eq 0) {
  $problems.Add('auto-merge-risk needs an auto-merge rule that names the category')
}
if ($autoCategory -ne '' -and $autoRisk -eq '') { $autoRisk = 'low' }
if ($problems.Count -gt 0) {
  Write-ErrorLine "merge-gate: the policy $policy cannot be used, and nothing changed:"
  foreach ($problem in $problems) { Write-ErrorLine "  $problem" }
  exit 2
}
$policyDigest = Get-FileDigest $policy

$shown = Invoke-Workshop (Join-Path $PSScriptRoot ../../candidate.ps1) @('show', $ticket) -Capture
if ($shown.Code -ne 0) { exit 2 }
$shownLines = @(Get-Lines $shown.Output)
$branch = Get-Field $shownLines branch
$revision = Get-Field $shownLines revision
$short = Get-Short $revision

function Get-Labels { @(Get-Lines (Invoke-Workshop $tracker @('labels', $ticket) -Capture).Output) }
$before = @(Get-Labels)
$kept = @($before | Where-Object { $_ -ne 'ready-for-review' })

# Every comment line of the ticket, as objects with Number, Author and Line.
# A heading inside a fenced block does not start a comment.
$shownTicket = @(Get-Lines (Invoke-Workshop $tracker @('show', $ticket) -Capture).Output)
$allComments = [Collections.Generic.List[object]]::new()
$started = $false
$fence = ''
$number = 0
$author = ''
foreach ($line in $shownTicket) {
  if ($line -ceq '## Comments' -and $fence -eq '') { $started = $true; continue }
  if (-not $started) { continue }
  if ($fence -eq '' -and $line.StartsWith('### ', [StringComparison]::Ordinal)) {
    $number++
    $author = $line.Substring(4) -replace ', [^,]*$', ''
    continue
  }
  if ($fence -eq '' -and $line -match '^`{3,}') { $fence = $Matches[0] }
  elseif ($fence -ne '' -and $line -ceq $fence) { $fence = '' }
  if ($number) { $allComments.Add([pscustomobject]@{ Number = $number; Author = $author; Line = $line }) }
}

# The lines of the last comment of an author, or nothing.
function Get-LastComment([string]$Of) {
  $last = 0
  foreach ($comment in $allComments) { if ($comment.Author -ceq $Of) { $last = $comment.Number } }
  , [string[]]@($allComments | Where-Object { $_.Number -eq $last } | ForEach-Object Line)
}

# The lines inside the first fenced block of a kind, such as checks.
function Get-Block([string[]]$Lines, [string]$Kind) {
  $inside = $false
  $block = [Collections.Generic.List[string]]::new()
  foreach ($line in $Lines) {
    if ($inside -and $line -ceq '```') { break }
    if ($inside) { $block.Add($line) }
    elseif ($line -ceq ('```' + $Kind)) { $inside = $true }
  }
  , [string[]]$block.ToArray()
}

# The last comment of the checks runner.
$runnerLines = Get-LastComment checks-runner
$checksBlock = Get-Block $runnerLines checks
# The failed checks' output, which follows the checks block in the same comment.
$runnerOutput = [Collections.Generic.List[string]]::new()
$inside = $false
$done = $false
foreach ($line in $runnerLines) {
  if ($done) { $runnerOutput.Add($line) }
  if ($line -ceq '```checks') { $inside = $true; continue }
  if ($inside -and $line -ceq '```') { $done = $true }
}
while ($runnerOutput.Count -gt 0 -and $runnerOutput[0] -eq '') { $runnerOutput.RemoveAt(0) }
while ($runnerOutput.Count -gt 0 -and $runnerOutput[$runnerOutput.Count - 1] -eq '') { $runnerOutput.RemoveAt($runnerOutput.Count - 1) }
$runnerText = $runnerOutput -join "`n"

function Exit-Held([string]$Why) {
  Write-Line "ticket ${ticket}: held on ready-for-review: $Why"
  exit 3
}

if ($checksBlock.Count -eq 0) { Exit-Held "the checks have not run. Run bash workshop/review/review/checks/run-checks.sh $ticket." }
$checked = Get-Field $checksBlock revision
if ($checked -cne $revision) {
  Exit-Held "the checks ran on $(Get-Short $checked), and $branch is at $short now. Run bash workshop/review/review/checks/run-checks.sh $ticket."
}

$results = @($checksBlock | ForEach-Object { if ($_ -match '^check ([^:]*): (.*)$') { [pscustomobject]@{ Name = $Matches[1]; Status = $Matches[2] } } })
$failed = @($results | Where-Object { ($_.Status -split '\s+')[0] -cne 'passed' } | ForEach-Object { ($_.Name -split '\s+')[0] })
$checksSummary = (@($results | ForEach-Object { "$($_.Name) $($_.Status)" }) -join ', ')

foreach ($check in $requiredChecks) {
  if (-not ($results | Where-Object { ($_.Name -split '\s+')[0] -ceq $check })) {
    Exit-Held "the policy requires the check $check, and it did not run. Add checks/required/$check.sh and run the checks runner again."
  }
}

# The review findings: the last comment of the findings check, when it recorded
# findings for the current revision. A comment without a findings block, such as an
# escalation for malformed output, means no findings are recorded.
$reviewLines = Get-LastComment review-findings
$reviewBlock = Get-Block $reviewLines findings
$reviewSummary = 'not recorded'
$blockingFindings = ''
$otherFindings = ''
if ($reviewBlock.Count -gt 0 -and (Get-Field $reviewBlock revision) -ceq $revision) {
  $reviewAgent = Get-Field $reviewBlock agent
  $reviewTotal = Get-Field $reviewBlock findings
  $reviewBlocking = Get-Field $reviewBlock blocking
  $noun = if ($reviewTotal -eq '1') { 'finding' } else { 'findings' }
  $reviewSummary = "$reviewTotal $noun, $reviewBlocking blocking"
  $blockingFindings = (@($reviewLines | ForEach-Object {
        if ($_ -cmatch '^- Blocking, ([a-z]+): (.*)$') { "- The review agent ``$reviewAgent`` raised a blocking $($Matches[1]) finding on ``$short``: $($Matches[2])" }
      }) -join "`n")
  $otherFindings = (@($reviewLines | Where-Object { $_ -cmatch '^- Not blocking, ' }) -join "`n")
} elseif ($reviewRequired) {
  Exit-Held "the policy requires the review findings, and none are recorded for $branch at $short. Run the review agent, then bash workshop/review/review/checks/record-findings.sh $ticket <output file>."
}

$findings = ''
foreach ($check in $failed) { $findings += "- The check ``$check`` failed on ``$short``.`n" }
if ($blockingFindings -ne '') { $findings += "$blockingFindings`n" }
if ($failed.Count -eq 0 -and (Invoke-Git -Arguments @('-C', $repo, 'merge-tree', '--write-tree', $target, $revision) -Silent -NoErrors).Code -ne 0) {
  $findings += "- ``$branch`` at ``$short`` does not merge cleanly into ``$target``. Rebase it on ``$target`` and resolve the conflicts.`n"
}

# The approvals of this revision, one name per line.
$approvalLine = "Approved ``$branch`` at ``$revision``."
$seen = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
$approvers = @($allComments | Where-Object { $_.Line -ceq $approvalLine -and $_.Author -ne '' -and $seen.Add($_.Author) } | ForEach-Object Author)
$approverList = $approvers -join ', '

# The risk: the last comment of the risk assessment, when it assessed the current
# revision. It decides only whether the policy's auto-merge category may merge without
# approval.
$riskBlock = Get-Block (Get-LastComment risk-assessment) risk
$risk = 'not assessed'
if ($riskBlock.Count -gt 0 -and (Get-Field $riskBlock revision) -ceq $revision) {
  $risk = switch -CaseSensitive (Get-Field $riskBlock risk) { 'low' { 'low' } 'medium' { 'medium' } default { 'high' } }
}
$typeLabel = @($before | Where-Object { $_.StartsWith('type:', [StringComparison]::Ordinal) } | ForEach-Object { $_.Substring(5) }) | Select-Object -First 1
$sizeLabel = @($before | Where-Object { $_.StartsWith('size:', [StringComparison]::Ordinal) } | ForEach-Object { $_.Substring(5) }) | Select-Object -First 1
$category = if ($typeLabel -and $sizeLabel) { "$typeLabel/$sizeLabel" } else { '' }
$autoMerge = ''

# The times the gate has returned the ticket to Build since it last escalated it.
$rounds = 0
$insideProvenance = $false
$activity = ''
$decision = ''
foreach ($comment in $allComments) {
  $text = $comment.Line.Split("`t")[0]
  if ($text -ceq '```provenance') { $insideProvenance = $true; $activity = ''; $decision = ''; continue }
  if ($insideProvenance -and $text -ceq '```') {
    $insideProvenance = $false
    if ($activity -ceq 'review' -and $decision -ceq 'escalated') { $rounds = 0 }
    if ($activity -ceq 'review' -and $decision -ceq 'ready-for-build') { $rounds++ }
    continue
  }
  if ($insideProvenance -and $text.StartsWith('activity: ', [StringComparison]::Ordinal)) { $activity = $text.Substring(10) }
  if ($insideProvenance -and $text.StartsWith('decision: ', [StringComparison]::Ordinal)) { $decision = $text.Substring(10) }
}

function Add-Provenance([string]$Decision, [string]$Merge = '') {
  $after = @(Get-Labels)
  $lines = @(
    'Review provenance.'
    ''
    '```provenance'
    'activity: review'
    "decision: $Decision"
    "candidate: $branch"
    "revision: $revision"
    "checks: $checksSummary"
    "approvals: $(if ($approverList) { $approverList } else { 'none' })"
    "review: $reviewSummary"
    "risk: $risk"
    $(if ($autoMerge) { "auto-merge: $autoMerge" })
    "policy: $policyDigest"
    "round: $rounds of $limit"
    "labels-before: $(Join-Labels $before)"
    "labels-after: $(Join-Labels $after)"
    $(if ($Merge) { "merge: $Merge" })
    "at: $(Get-Now)"
    '```'
  ) | Where-Object { $null -ne $_ }
  $null = Invoke-Workshop $tracker @('comment', $ticket, 'merge-gate') -InputText (($lines -join "`n") + "`n")
}

$limitRun = Invoke-Workshop (Join-Path $PSScriptRoot ../../../escalation/limit.ps1) @('review') -Capture
if ($limitRun.Code -ne 0) { exit 2 }
$limit = Get-Trimmed $limitRun.Output

function Write-Indented([string]$Text) {
  foreach ($line in (Get-Lines $Text)) { Write-Line "  $line" }
}

if ($findings -ne '') {
  if ($rounds -ge [int]$limit) {
    $null = Invoke-Workshop $tracker (@('set-labels', $ticket, 'escalate to human') + $kept)
    $text = "Escalated to a human by the merge gate.`n`n"
    $text += "What happened: the merge gate found problems with ``$branch`` at ``$short`` again, after returning the ticket to Build $rounds times. Review's round limit is $limit, in ``workshop/escalation/limits.yml``.`n`n"
    $text += $findings
    if ($runnerText -ne '') { $text += "`n$runnerText`n" }
    $text += "`nWhat was tried: the checks runner ran the checks on ``$short``, and the merge gate returned the ticket to ``ready-for-build`` with findings $rounds times before this run. No state label advanced: ``ready-for-review`` was replaced by ``escalate to human``.`n"
    $text += "`nDecision needed: decide how this change goes on. Fix it on ``$branch`` and replace ``escalate to human`` with ``ready-for-review``, send it back to Build with ``ready-for-build``, or close the ticket. The round count starts again after the relabel.`n"
    $null = Invoke-Workshop $tracker @('comment', $ticket, 'merge-gate') -InputText $text
    Add-Provenance escalated
    Write-Line "ticket ${ticket}: ready-for-review -> escalate to human (round limit $limit reached)"
    Write-Indented $findings
    exit 1
  }
  $rounds++
  $null = Invoke-Workshop $tracker (@('set-labels', $ticket, 'ready-for-build') + $kept)
  $text = "Returned to Build by the merge gate, round $rounds of $limit.`n`nFindings:`n`n"
  $text += $findings
  if ($runnerText -ne '') { $text += "`n$runnerText`n" }
  if ($otherFindings -ne '') { $text += "`nFindings that do not block:`n`n$otherFindings`n" }
  $text += "`nFix the findings on ``$branch``, then set ``ready-for-review`` again. No approval or policy merges a candidate with a failed check or a blocking finding.`n"
  $null = Invoke-Workshop $tracker @('comment', $ticket, 'merge-gate') -InputText $text
  Add-Provenance ready-for-build
  Write-Line "ticket ${ticket}: ready-for-review -> ready-for-build (round $rounds of $limit)"
  Write-Indented $findings
  exit 1
}

$approvals = $approvers.Count
if ($approvals -lt [decimal]$approvalsNeeded) {
  # The one category the policy lets merge without approval, when its risk is within
  # the policy. High risk never merges without approval.
  $whyNot = ''
  if ($autoCategory) {
    if ($category -cne $autoCategory) {
      $whyNot = " Only $autoCategory merges without approval, and this ticket is $(if ($category) { $category } else { 'in no category' })."
    } elseif ($risk -eq 'not assessed') {
      $whyNot = " $autoCategory merges without approval once its risk is assessed for ${short}: run bash workshop/review/review/checks/assess-risk.sh $ticket."
    } elseif ($risk -eq 'high' -or ($risk -eq 'medium' -and $autoRisk -eq 'low')) {
      $whyNot = " $autoCategory merges without approval up to risk $autoRisk, and $branch at $short is risk $risk."
    } else {
      $autoMerge = "$autoCategory, risk $risk"
    }
  }
  if (-not $autoMerge) {
    $noun = if ([decimal]$approvalsNeeded -gt 1) { 'approvals' } else { 'approval' }
    Exit-Held "every check passed, and the gate is waiting for $approvalsNeeded $noun of $branch at $short; it has $approvals. Approve with bash workshop/review/review/checks/approve.sh $ticket <your name>.$whyNot"
  }
}

# Merge where the target branch is checked out, or in a temporary checkout of it.
$title = ''
for ($i = 1; $i -lt $shownTicket.Count; $i++) {
  if ($shownTicket[$i] -eq '---') { break }
  if ($shownTicket[$i].StartsWith('title: ', [StringComparison]::Ordinal)) { $title = $shownTicket[$i].Substring(7); break }
}
$tree = ''
$path = ''
foreach ($line in (Get-Lines (Invoke-Git -Arguments @('-C', $repo, 'worktree', 'list', '--porcelain')).Output)) {
  if ($line.StartsWith('worktree ', [StringComparison]::Ordinal)) { $path = $line.Substring(9) }
  if ($line -ceq "branch refs/heads/$target") { $tree = $path; break }
}
$temporary = ''
if (-not $tree) {
  $temporary = New-TemporaryPath
  if ((Invoke-Git -Arguments @('-C', $repo, 'worktree', 'add', '-q', $temporary, $target)).Code -ne 0) { exit 2 }
  $tree = $temporary
}
$merging = Invoke-Program -Program git -Arguments @('-C', $tree, 'merge', '--no-ff', '-m', "Merge ${branch}: ticket $ticket, $title", $revision) -Capture -NoErrors
if ($merging.Code -ne 0) {
  $null = Invoke-Git -Arguments @('-C', $tree, 'merge', '--abort') -Silent -NoErrors
  if ($temporary) { $null = Invoke-Git -Arguments @('-C', $repo, 'worktree', 'remove', '--force', $temporary) }
  Write-ErrorLine "merge-gate: git could not merge $branch into $target, and nothing changed on the ticket:"
  foreach ($line in (Get-Lines $merging.Output)) { Write-ErrorLine "  $line" }
  exit 2
}
$merge = Get-Trimmed (Invoke-Git -Arguments @('-C', $tree, 'rev-parse', 'HEAD')).Output
if ($temporary) { $null = Invoke-Git -Arguments @('-C', $repo, 'worktree', 'remove', '--force', $temporary) }

$null = Invoke-Workshop $tracker (@('set-labels', $ticket, 'ready-for-deploy') + $kept)
Add-Provenance ready-for-deploy $merge
if ($autoMerge) {
  Write-Line "ticket ${ticket}: ready-for-review -> ready-for-deploy (merged $branch at $short into $target as $(Get-Short $merge), without approval: $autoMerge)"
} else {
  Write-Line "ticket ${ticket}: ready-for-review -> ready-for-deploy (merged $branch at $short into $target as $(Get-Short $merge))"
}
