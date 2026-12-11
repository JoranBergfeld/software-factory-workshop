#Requires -Version 7
# Reads the spec ledger against the graduation policy, the PowerShell version of ledger.sh.
# See workshop/specification/spec-writing/README.md#the-ledger.
#
#   pwsh workshop/specification/spec-writing/checks/ledger.ps1                  every category in the ledger
#   pwsh workshop/specification/spec-writing/checks/ledger.ps1 <type>/<size>    one category, such as bug/small
#
# The ledger has one line per past draft of to-spec: the date, the ticket, its type and
# size, and what a person did to the draft: approved (as drafted), edited or overridden.
# The policy has one entry per category: the grant, the fewest drafts the ledger must
# hold, the highest override rate it allows, and whether an edit counts as an override.
#
# With no category it prints one line per category and exits 0. With a category it
# prints the counts, the override rate, the policy's thresholds and the grant, and exits
# 0 when the ledger is within the thresholds and 1 when it is outside them or the policy
# has no entry for the category. Large work never graduates: its grant is always no.
# Exit 2 on a usage error. It changes nothing.
#
# SPEC_LEDGER overrides the ledger, GRADUATION_POLICY the policy.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$ledger = if ($env:SPEC_LEDGER) { $env:SPEC_LEDGER } else { Join-Path $PSScriptRoot '../seed/spec-ledger.tsv' }
$policy = if ($env:GRADUATION_POLICY) { $env:GRADUATION_POLICY } else { Join-Path $PSScriptRoot '../graduation-policy.yml' }

function Write-Line([string]$Text) { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text) { [Console]::Error.Write("$Text`n") }

function Exit-Usage {
  Write-ErrorLine 'usage: ledger.sh [<bug|feature|chore>/<small|medium|large>]'
  exit 2
}
if ($args.Count -gt 1) { Exit-Usage }
if (-not (Test-Path -LiteralPath $ledger -PathType Leaf)) { Write-ErrorLine "ledger.sh: no ledger at $ledger"; exit 2 }
if (-not (Test-Path -LiteralPath $policy -PathType Leaf)) { Write-ErrorLine "ledger.sh: no policy at $policy"; exit 2 }

function Read-Lines([string]$Path) { [IO.File]::ReadAllText($Path).Replace("`r", '').Split("`n") }

# One policy value of a category, or '' when the policy does not say.
function Get-PolicyValue([string]$Category, [string]$Key) {
  $inside = $false
  foreach ($line in Read-Lines $policy) {
    $line = $line -replace '\s*#.*$', ''
    $words = @($line.Trim() -split '\s+')
    if ($line -match '^\S') { $inside = $words[0] -ceq "${Category}:"; continue }
    if ($inside -and $words[0] -ceq "${Key}:") { return $(if ($words.Count -gt 1) { $words[1] } else { '' }) }
  }
  ''
}

# The drafts of the ledger: one record per line that is not a comment and has five fields.
$drafts = @(foreach ($line in Read-Lines $ledger) {
    $fields = $line.Split("`t")
    if ($line.StartsWith('#') -or $fields.Count -lt 5) { continue }
    [pscustomobject]@{ Category = "$($fields[2])/$($fields[3])"; Outcome = $fields[4] }
  })

# The counts, the rate, the policy's values and whether the ledger is within them, for one category.
function Read-Category([string]$Category) {
  $mine = @($drafts | Where-Object { $_.Category -ceq $Category })
  $c = [ordered]@{
    drafts = $mine.Count
    approved = @($mine | Where-Object { $_.Outcome -ceq 'approved' }).Count
    edited = @($mine | Where-Object { $_.Outcome -ceq 'edited' }).Count
    overridden = @($mine | Where-Object { $_.Outcome -ceq 'overridden' }).Count
    minimum = Get-PolicyValue $Category minimum-drafts
    maximum = Get-PolicyValue $Category maximum-override-percent
    edits = Get-PolicyValue $Category edits-count-as-overrides
    grant = Get-PolicyValue $Category grant
  }
  if ($c.grant -cne 'yes' -or $Category.EndsWith('/large')) { $c.grant = 'no' }
  $c.counted = if ($c.edits -ceq 'yes') { $c.overridden + $c.edited } else { $c.overridden }
  $c.rate = if ($c.drafts -gt 0) { "$([Math]::Floor(($c.counted * 100 + [Math]::Floor($c.drafts / 2)) / $c.drafts))%" } else { '-' }
  $minimum = 0
  $maximum = 0
  $c.within = if ([int]::TryParse($c.minimum, [ref]$minimum) -and [int]::TryParse($c.maximum, [ref]$maximum) -and
    $c.drafts -gt 0 -and $c.drafts -ge $minimum -and $c.counted * 100 -le $maximum * $c.drafts) { 'yes' } else { 'no' }
  [pscustomobject]$c
}

function Format-Row([string[]]$Values) {
  $widths = @(-16, 6, 9, 7, 11, 14, 8, 6)
  (@(for ($i = 0; $i -lt $Values.Count; $i++) {
        if ($widths[$i] -lt 0) { $Values[$i].PadRight(-$widths[$i]) } else { $Values[$i].PadLeft($widths[$i]) }
      }) -join ' ')
}

if ($args.Count -eq 0) {
  Write-Line (Format-Row @('category', 'drafts', 'approved', 'edited', 'overridden', 'override rate', 'within', 'grant'))
  $categories = [string[]]@($drafts | ForEach-Object Category | Select-Object -Unique)
  [Array]::Sort($categories, [StringComparer]::Ordinal)
  foreach ($category in ($categories | Get-Unique)) {
    $c = Read-Category $category
    Write-Line (Format-Row @($category, $c.drafts, $c.approved, $c.edited, $c.overridden, $c.rate, $c.within, $c.grant))
  }
  exit 0
}

$category = [string]$args[0]
if ($category -cnotmatch '^(bug|feature|chore)/(small|medium|large)$') { Exit-Usage }
$c = Read-Category $category
Write-Line "${category}: $($c.drafts) drafts, $($c.approved) approved as drafted, $($c.edited) edited, $($c.overridden) overridden"
$counting = if ($c.edits -ceq 'yes') { 'overridden and edited drafts' } else { 'overridden drafts only' }
Write-Line "override rate: $($c.rate) ($($c.counted) of $($c.drafts)), counting $counting"
if ($c.minimum -eq '' -or $c.maximum -eq '') {
  Write-Line "thresholds: the policy has no thresholds for $category"
}
else {
  Write-Line "thresholds: $($c.minimum) drafts or more, $($c.maximum)% or less: $(if ($c.within -eq 'yes') { 'within' } else { 'outside' })"
}
if ($category.EndsWith('/large')) { Write-Line 'grant: no, large work gets a Wayfinder map and never graduates' }
else { Write-Line "grant: $($c.grant)" }
if ($c.within -ne 'yes') { exit 1 }
