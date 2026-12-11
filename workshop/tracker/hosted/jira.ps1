#Requires -Version 7
# The Jira Cloud tracker, through the Jira REST API with curl. The PowerShell version of jira.sh.
# Dot-sourced by tracker.ps1, which sets $site, $project and $token. The token is the base64 of
# email:api-token, which Jira takes as Basic authentication.
# A ticket number is the number in the issue key: ticket 12 in project ESHOP is ESHOP-12.
# State labels are issue labels. A Jira label cannot contain a space.
# Each function returns $null, or $false, when curl fails or the answer is not JSON.

$hostedTool = 'curl'

function Invoke-Jira([string]$Method, [string]$Url, [string]$Type, [string]$Body) {
  $arguments = @('-sS', '-f', '-X', $Method, '-H', "Authorization: Basic $token", '-H', 'Accept: application/json')
  if ($Type) {
    Invoke-Tool 'curl' ($arguments + @('-H', "Content-Type: $Type", '--data-binary', '@-', $Url)) $Body
  } else {
    Invoke-Tool 'curl' ($arguments + @($Url))
  }
}

# The issue's labels.
function Read-HostedLabels([string]$Number) {
  $answer = Invoke-Jira 'GET' "https://$site/rest/api/3/issue/$project-$($Number)?fields=labels"
  if ($answer.Code -ne 0) { return $null }
  try { $issue = ConvertFrom-Json -InputObject $answer.Text -NoEnumerate } catch { return $null }
  if ($null -eq $issue.fields.labels) { return $null }
  , [string[]]@($issue.fields.labels)
}

# Replaces every label on the issue.
function Write-HostedLabels([string]$Number, [string[]]$Values) {
  foreach ($value in $Values) {
    if ($value.Contains(' ')) { Stop-Tracker "a Jira label cannot contain a space: $value" }
  }
  $body = ConvertTo-JsonBody ([ordered]@{ fields = [ordered]@{ labels = [string[]]@($Values | Where-Object { $_ -ne '' }) } })
  (Invoke-Jira 'PUT' "https://$site/rest/api/3/issue/$project-$Number" 'application/json' $body).Code -eq 0
}

# Version 2 of the API takes a comment as plain text. Version 3 needs Atlassian Document Format.
function Add-HostedComment([string]$Number, [string]$Text) {
  $body = ConvertTo-JsonBody ([ordered]@{ body = $Text })
  (Invoke-Jira 'POST' "https://$site/rest/api/2/issue/$project-$Number/comment" 'application/json' $body).Code -eq 0
}

# Prints the issue's address.
function Write-HostedUrl([string]$Number) {
  if ((Invoke-Jira 'GET' "https://$site/rest/api/3/issue/$project-$($Number)?fields=labels").Code -ne 0) { return $false }
  Write-Line "https://$site/browse/$project-$Number"
  $true
}

# The key of one issue in the project, '' when it has none.
function Get-HostedProbe {
  $answer = Invoke-Jira 'GET' "https://$site/rest/api/3/search/jql?jql=project%3D$project&maxResults=1&fields=summary"
  if ($answer.Code -ne 0) { return $null }
  try { $result = ConvertFrom-Json -InputObject $answer.Text -NoEnumerate } catch { return $null }
  $issues = @($result.issues)
  if ($issues.Count -eq 0 -or $null -eq $issues[0].key) { return '' }
  "$($issues[0].key)" -replace "`r", ''
}
