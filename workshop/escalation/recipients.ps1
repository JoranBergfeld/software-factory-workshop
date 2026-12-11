#Requires -Version 7
# Prints the escalation recipients from codeowners.md at the repository root,
# as one comma-separated line. The PowerShell version of recipients.sh.
# See workshop/escalation/README.md.
#
#   pwsh workshop/escalation/recipients.ps1
#
# Exit 0 with the addresses. Exit 1 when the file lists no address.
# CODEOWNERS_FILE overrides the file.

$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8

$owners = $env:CODEOWNERS_FILE
if ([string]::IsNullOrEmpty($owners)) { $owners = Join-Path $PSScriptRoot '../../codeowners.md' }

if (-not (Test-Path -LiteralPath $owners -PathType Leaf)) {
  [Console]::Error.Write("recipients.ps1: no file at $owners`n")
  exit 1
}

# An address is a list item: "- name@example.com".
$pattern = '^[-*]\s+<?([^\s<>@]+@[^\s<>@]+\.[^\s<>]+)>?\s*$'
$addresses = foreach ($line in ([System.IO.File]::ReadAllText($owners, $utf8) -replace "`r", '') -split "`n") {
  if ($line -match $pattern) { $Matches[1] }
}

if (@($addresses).Count -eq 0) {
  [Console]::Error.Write("recipients.ps1: $owners lists no address`n")
  exit 1
}
[Console]::Out.Write((@($addresses) -join ',') + "`n")
