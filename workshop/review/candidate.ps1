#Requires -Version 7
# The candidate: the local equivalent of a pull request. A candidate is the branch
# candidate/<ticket number> in the local repository. Its tip is the revision Review
# judges, and its base is where it leaves the target branch. See workshop/review/README.md.
# The PowerShell version of candidate.sh: the same arguments, output and exit codes.
#
#   pwsh workshop/review/candidate.ps1 show <ticket number>
#       Prints three lines, "branch: ", "revision: " and "base: ". Exit 1 when the
#       ticket has no candidate.
#   pwsh workshop/review/candidate.ps1 create <ticket number> <patch file>
#       Creates candidate/<ticket number> from the target branch with the patch as one
#       commit, without touching the working tree. Exit 1 when the candidate exists.
#
# Exit 2 is a usage error. REVIEW_REPO overrides the repository (the default is the
# one this file is in). REVIEW_TARGET overrides the target branch (the default is main).
# TRACKER_DIR passes through to the tracker.

. (Join-Path $PSScriptRoot common.ps1)
$tracker = Join-Path $PSScriptRoot ../tracker/tracker.ps1
$repo = if ($env:REVIEW_REPO) { $env:REVIEW_REPO } else { (Get-Trimmed (Invoke-Git -Arguments @('-C', $PSScriptRoot, 'rev-parse', '--show-toplevel')).Output) }
$target = if ($env:REVIEW_TARGET) { $env:REVIEW_TARGET } else { 'main' }

function Exit-Usage {
  Write-ErrorLine 'usage: candidate.sh show <ticket number> | candidate.sh create <ticket number> <patch file>'
  exit 2
}

$command = if ($args.Count -ge 1) { [string]$args[0] } else { '' }
$ticket = if ($args.Count -ge 2) { [string]$args[1] } else { '' }
if ($ticket -notmatch '^[0-9]+$') { Exit-Usage }
$branch = "candidate/$ticket"

function Test-Branch([string]$Name) {
  (Invoke-Git -Arguments @('-C', $repo, 'show-ref', '--verify', '--quiet', "refs/heads/$Name") -Silent).Code -eq 0
}

switch ($command) {
  'show' {
    if ($args.Count -ne 2) { Exit-Usage }
    if (-not (Test-Branch $branch)) {
      Write-ErrorLine "ticket $ticket has no candidate: there is no branch $branch in $repo"
      exit 1
    }
    if (-not (Test-Branch $target)) {
      Write-ErrorLine "candidate.sh: there is no target branch $target in $repo"
      exit 2
    }
    Write-Line "branch: $branch"
    Write-Line "revision: $(Get-Trimmed (Invoke-Git -Arguments @('-C', $repo, 'rev-parse', $branch)).Output)"
    Write-Line "base: $(Get-Trimmed (Invoke-Git -Arguments @('-C', $repo, 'merge-base', $target, $branch)).Output)"
  }
  'create' {
    if ($args.Count -ne 3 -or -not (Test-Path -LiteralPath $args[2] -PathType Leaf)) { Exit-Usage }
    $patch = (Resolve-Path -LiteralPath $args[2]).Path
    if (Test-Branch $branch) {
      Write-ErrorLine "ticket $ticket already has a candidate: $branch"
      exit 1
    }
    $shown = @(Get-Lines (Invoke-Workshop $tracker @('show', $ticket) -Capture).Output)
    $title = ''
    for ($i = 1; $i -lt $shown.Count; $i++) {
      if ($shown[$i] -eq '---') { break }
      if ($shown[$i].StartsWith('title: ', [StringComparison]::Ordinal)) { $title = $shown[$i].Substring(7); break }
    }
    $tree = New-TemporaryPath
    if ((Invoke-Git -Arguments @('-C', $repo, 'worktree', 'add', '-q', '-b', $branch, $tree, $target)).Code -ne 0) { exit 2 }
    $applied = (Invoke-Git -Arguments @('-C', $tree, 'apply', $patch)).Code -eq 0 -and
      (Invoke-Git -Arguments @('-C', $tree, 'add', '-A')).Code -eq 0 -and
      (Invoke-Git -Arguments @('-C', $tree, 'commit', '-q', '-m', "Ticket ${ticket}: $title")).Code -eq 0
    $null = Invoke-Git -Arguments @('-C', $repo, 'worktree', 'remove', '--force', $tree)
    if ($applied) {
      Write-Line "created $branch at $(Get-Trimmed (Invoke-Git -Arguments @('-C', $repo, 'rev-parse', '--short', $branch)).Output)"
    } else {
      $null = Invoke-Git -Arguments @('-C', $repo, 'branch', '-q', '-D', $branch)
      Write-ErrorLine "candidate.sh: the patch $($args[2]) does not apply to $target"
      exit 2
    }
  }
  default { Exit-Usage }
}
