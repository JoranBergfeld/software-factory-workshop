#Requires -Version 7
# The handoff command. It ends Build on a contract: it sets ready-for-review only when
# the ticket has a candidate that holds a change and its tests.
# See workshop/build/implementation/README.md. The PowerShell version of handoff.sh.
#
#   pwsh workshop/build/implementation/checks/handoff.ps1 <ticket number> [--agent <name>]
#
# Candidate found: ready-for-build becomes ready-for-review, the other labels stay, and
#   a comment records the candidate, its revision and its base. Exit 0.
# Refused, and nothing changed: the ticket has no candidate (no branch candidate/<n>),
#   the candidate has no commit of its own, it changes no file under tests/, or it
#   changes workshop/review/coverage.yml, the diff-coverage threshold. Exit 1.
# Exit 2 is a usage error, or a ticket that is not eligible for implementation (see
#   workshop/escalation/eligible.sh), and changes nothing.
#
# REVIEW_REPO, REVIEW_TARGET, TRACKER_DIR and TRACKER_NOW pass through.

. (Join-Path $PSScriptRoot ../../../review/common.ps1)
$tracker = Join-Path $PSScriptRoot ../../../tracker/tracker.ps1
$candidate = Join-Path $PSScriptRoot ../../../review/candidate.ps1
$repo = if ($env:REVIEW_REPO) { $env:REVIEW_REPO } else { (Get-Trimmed (Invoke-Git -Arguments @('-C', $PSScriptRoot, 'rev-parse', '--show-toplevel')).Output) }

function Exit-Usage {
  Write-ErrorLine 'usage: handoff.sh <ticket number> [--agent <name>]'
  exit 2
}

if ($args.Count -lt 1) { Exit-Usage }
$ticket = [string]$args[0]
$agent = 'implementation'
for ($i = 1; $i -lt $args.Count) {
  if ($args[$i] -eq '--agent' -and $i + 1 -lt $args.Count -and [string]$args[$i + 1] -ne '') { $agent = [string]$args[$i + 1]; $i += 2 }
  else { Exit-Usage }
}
if ((Invoke-Workshop $tracker @('path', $ticket) -Silent).Code -ne 0) { exit 2 }
$eligible = Invoke-Workshop (Join-Path $PSScriptRoot ../../../escalation/eligible.ps1) @($ticket, 'implementation') -Capture
if ($eligible.Code -ne 0) { Write-ErrorLine "handoff: $(Get-Trimmed $eligible.Output)"; exit 2 }

function Exit-Refused([string]$Why) {
  Write-Line "ticket ${ticket}: handoff refused, ready-for-review not set: $Why"
  exit 1
}

$shown = Invoke-Workshop $candidate @('show', $ticket) -Capture -NoErrors
if ($shown.Code -ne 0) {
  Exit-Refused "there is no candidate. Commit the change and its tests to the branch candidate/$ticket first."
}
$shownLines = @(Get-Lines $shown.Output)
$branch = Get-Field $shownLines branch
$revision = Get-Field $shownLines revision
$base = Get-Field $shownLines base

if ($revision -ceq $base) { Exit-Refused "$branch has no commit of its own." }
$changed = @(Get-Lines (Invoke-Git -Arguments @('-C', $repo, 'diff', '--name-only', $base, $revision)).Output)
if (-not ($changed | Where-Object { $_.StartsWith('tests/', [StringComparison]::Ordinal) })) {
  Exit-Refused "$branch changes no file under tests/. Build hands over a change with its tests."
}
# The diff-coverage threshold belongs to a person. Review's coverage check fails a
# candidate that changes it too.
if ($changed -ccontains 'workshop/review/coverage.yml') {
  Exit-Refused "$branch changes workshop/review/coverage.yml, the diff-coverage threshold. A person owns that file: write the missing tests instead."
}

$before = @(Get-Lines (Invoke-Workshop $tracker @('labels', $ticket) -Capture).Output)
$after = @('ready-for-review') + @($before | Where-Object { $_ -ne 'ready-for-build' })
if ((Invoke-Workshop $tracker (@('set-labels', $ticket) + $after)).Code -ne 0) { exit 2 }

$text = @(
  'Handed over to Review.'
  ''
  '```handoff'
  "candidate: $branch"
  "revision: $revision"
  "base: $base"
  "labels-before: $(Join-Labels $before)"
  "labels-after: $(Join-Labels $after)"
  "at: $(Get-Now)"
  '```'
) -join "`n"
$null = Invoke-Workshop $tracker @('comment', $ticket, $agent) -InputText ($text + "`n")

Write-Line "ticket ${ticket}: ready-for-build -> ready-for-review ($branch at $(Get-Short $revision))"
