#Requires -Version 7
# The lint on the demonstration's workflows. See workshop/demo/README.md.
# The PowerShell version of workflow-lint.sh.
#
#   pwsh workshop/demo/workflow-lint.ps1 <workflow file>...
#
# Fails a workflow that
# - names issue, comment or pull request text (github.event.issue.title and the like)
#   anywhere: the runner reads that text with gh and gives it to the agent as a file,
# - has a ${{ }} expression inside a run block: a value reaches a step through env
#   and is read as "$NAME", so it is never pasted into the script,
# - does not declare permissions at its top level.
#
# Prints one line per problem. Exit 0 when every file passes, 1 when any fails, 2 for
# a usage error.

. (Join-Path $PSScriptRoot ../review/common.ps1)

if ($args.Count -eq 0) {
  Write-ErrorLine 'usage: workflow-lint.sh <workflow file>...'
  exit 2
}

$script:problems = 0
function Add-Problem([string]$Text) {
  Write-Line $Text
  $script:problems++
}

# The event fields that carry text someone outside the factory wrote.
$untrusted = 'github\.event\.(issue\.(title|body)|comment\.body|pull_request\.(title|body)|review\.body|review_comment\.body|discussion\.(title|body)|head_commit\.message|commits)|github\.head_ref'

function Get-Indent([string]$Line) {
  $Line.Length - $Line.TrimStart(' ').Length
}

foreach ($file in @($args | ForEach-Object { [string]$_ })) {
  if (-not (Test-Path -LiteralPath $file -PathType Leaf)) { Add-Problem "${file}: no such file"; continue }
  $content = Get-Trimmed ([IO.File]::ReadAllText((Resolve-Path -LiteralPath $file).ProviderPath).Replace("`r", ''))
  $lines = $content.Split("`n")

  for ($i = 0; $i -lt $lines.Count; $i++) {
    $match = [regex]::Match($lines[$i], $untrusted)
    if ($match.Success) { Add-Problem "${file}:$($i + 1): names untrusted text: $($match.Value)" }
  }

  $inside = $false
  $key = 0
  for ($i = 0; $i -lt $lines.Count; $i++) {
    $line = $lines[$i]
    if ($inside) {
      if ($line -cmatch '^ *$' -or (Get-Indent $line) -gt $key) {
        if ($line.Contains('${{')) { Add-Problem "${file}:$($i + 1): has a `${{ }} expression in a run block; pass it through env" }
        continue
      }
      $inside = $false
    }
    if ($line -cmatch '^ *(- )?run:') {
      $key = Get-Indent $line
      if ($line -cmatch '^ *- ') { $key += 2 }
      $rest = $line -replace '^ *(- )?run:[ ]*', ''
      if ($rest.Contains('${{')) { Add-Problem "${file}:$($i + 1): has a `${{ }} expression in a run block; pass it through env" }
      if ($rest -cmatch '^[|>][-+0-9]*[ ]*$' -or $rest -eq '') { $inside = $true }
    }
  }

  if (-not ($lines | Where-Object { $_ -cmatch '^permissions:' })) {
    Add-Problem "${file}: declares no permissions at its top level"
  }
}

if ($script:problems -ne 0) { exit 1 }
exit 0
