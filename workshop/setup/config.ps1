#Requires -Version 7
# Reads workshop/config.yml, the file workshop setup writes (see workshop/setup/README.md).
# The PowerShell version of config.sh. The scripts that read the configuration dot-source
# this file and do not parse it themselves:
#   . (Join-Path $PSScriptRoot ../setup/config.ps1)
#
# Get-WorkshopConfigEntries <file> returns one string per entry, its parts separated by tabs:
#   setting <key> <value>     a top-level "key: value" line, such as tracker or remote
#   lane <name> <value>       a line under lanes:, such as "azure: true"
#   field <name>              labels: field, unless it is none
#   map <label> <value>       a line under labels: map:, the state label and its stored value
# It returns nothing when the file does not exist. CR line endings are dropped.
#
# Get-WorkshopConfigSetting <file> <key> returns a top-level setting, or nothing.
# Test-WorkshopConfigLane <file> <lane> returns $true when the lane is true.

function Get-WorkshopConfigEntries([string]$Path) {
  if (-not (Test-Path -LiteralPath $Path -PathType Leaf)) { return }
  $text = [IO.File]::ReadAllText($Path, [Text.UTF8Encoding]::new($false)).Replace("`r", '')
  $lines = $text -split "`n"
  if ($text.EndsWith("`n")) { $lines = $lines[0..($lines.Count - 2)] }
  $section = ''
  $inMap = $false
  foreach ($line in $lines) {
    if ($line -cmatch '^[a-z-]+: [^\s]') {
      $key = $line.Substring(0, $line.IndexOf(':'))
      "setting`t$key`t$($line.Substring($key.Length + 2))"
    }
    if ($line -cmatch '^[^\s#]') {
      $section = ($line -split ':', 2)[0]
      $inMap = $false
      continue
    }
    if ($section -ceq 'lanes' -and $line -cmatch '^  ([a-z-]+): (.*)$') {
      "lane`t$($Matches[1])`t$($Matches[2] -replace '\s', '')"
      continue
    }
    if ($section -cne 'labels') { continue }
    if ($line.StartsWith('  field: ', [StringComparison]::Ordinal)) {
      $field = $line.Substring(9)
      if ($field -cne 'none') { "field`t$field`t" }
      continue
    }
    if ($line -ceq '  map:') { $inMap = $true; continue }
    if ($line -cmatch '^  [^\s]') { $inMap = $false; continue }
    if ($inMap -and $line -cmatch '^    "([^"]*)": "([^"]*)"$') { "map`t$($Matches[1])`t$($Matches[2])" }
  }
}

function Get-WorkshopConfigSetting([string]$Path, [string]$Key) {
  foreach ($entry in (Get-WorkshopConfigEntries $Path)) {
    $parts = $entry -split "`t", 3
    if ($parts[0] -ceq 'setting' -and $parts[1] -ceq $Key) { return $parts[2] }
  }
}

function Test-WorkshopConfigLane([string]$Path, [string]$Lane) {
  foreach ($entry in (Get-WorkshopConfigEntries $Path)) {
    $parts = $entry -split "`t", 3
    if ($parts[0] -ceq 'lane' -and $parts[1] -ceq $Lane -and $parts[2] -ceq 'true') { return $true }
  }
  $false
}
