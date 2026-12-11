#Requires -Version 7
# The GitHub Issues tracker, through the gh CLI and GitHub's REST API. The PowerShell version of github.sh.
# Dot-sourced by tracker.ps1, which sets $repository and $token. gh reads the token from GH_TOKEN.
# A ticket number is the issue number. State labels are issue labels.
# Each function returns $null, or $false, when gh fails or answers with something that is not JSON.

$hostedTool = 'gh'

function Invoke-GhApi([string[]]$Arguments, [string]$Body) {
  $saved = $env:GH_TOKEN
  $env:GH_TOKEN = $token
  try {
    if ($PSBoundParameters.ContainsKey('Body')) { Invoke-Tool 'gh' (@('api') + $Arguments) $Body } else { Invoke-Tool 'gh' (@('api') + $Arguments) }
  } finally {
    $env:GH_TOKEN = $saved
  }
}

# The issue's labels.
function Read-HostedLabels([string]$Number) {
  $answer = Invoke-GhApi @("repos/$repository/issues/$Number")
  if ($answer.Code -ne 0) { return $null }
  try { $issue = ConvertFrom-Json -InputObject $answer.Text -NoEnumerate } catch { return $null }
  if ($null -eq $issue.labels) { return $null }
  , [string[]]@($issue.labels | ForEach-Object { $_.name })
}

# Replaces every label on the issue. GitHub creates a label the repository does not have yet.
function Write-HostedLabels([string]$Number, [string[]]$Values) {
  $body = ConvertTo-JsonBody ([ordered]@{ labels = [string[]]@($Values | Where-Object { $_ -ne '' }) })
  (Invoke-GhApi @('--method', 'PUT', '--input', '-', "repos/$repository/issues/$Number/labels") $body).Code -eq 0
}

function Add-HostedComment([string]$Number, [string]$Text) {
  $body = ConvertTo-JsonBody ([ordered]@{ body = $Text })
  (Invoke-GhApi @('--method', 'POST', '--input', '-', "repos/$repository/issues/$Number/comments") $body).Code -eq 0
}

# Prints the issue's address.
function Write-HostedUrl([string]$Number) {
  $answer = Invoke-GhApi @("repos/$repository/issues/$Number")
  try { $issue = ConvertFrom-Json -InputObject $answer.Text -NoEnumerate } catch { return $false }
  Write-Line $(if ($null -eq $issue.html_url) { 'null' } else { "$($issue.html_url)" -replace "`r", '' })
  $answer.Code -eq 0
}

# The number of one issue in the repository, '' when it has none.
function Get-HostedProbe {
  $answer = Invoke-GhApi @('repos/' + $repository + '/issues?state=all&per_page=1')
  if ($answer.Code -ne 0) { return $null }
  try { $issues = ConvertFrom-Json -InputObject $answer.Text -NoEnumerate } catch { return $null }
  if ($issues -isnot [array]) { return $null }
  if ($issues.Count -eq 0 -or $null -eq $issues[0].number) { return '' }
  "$($issues[0].number)" -replace "`r", ''
}
