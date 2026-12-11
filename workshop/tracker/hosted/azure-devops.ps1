#Requires -Version 7
# The Azure DevOps tracker, through the Azure DevOps REST API with curl. The PowerShell version of azure-devops.sh.
# Dot-sourced by tracker.ps1, which sets $organization, $project and $token. The token is the
# base64 of email:pat, which Azure DevOps takes as Basic authentication.
# A ticket number is the work item id. State labels are tags, which Azure DevOps keeps
# in the System.Tags field as one string joined with "; ".
# Each function returns $null, or $false, when curl fails or the answer is not JSON.

$hostedTool = 'curl'

function Invoke-Ado([string]$Method, [string]$Url, [string]$Type, [string]$Body) {
  $arguments = @('-sS', '-f', '-X', $Method, '-H', "Authorization: Basic $token", '-H', 'Accept: application/json')
  if ($Type) {
    Invoke-Tool 'curl' ($arguments + @('-H', "Content-Type: $Type", '--data-binary', '@-', $Url)) $Body
  } else {
    Invoke-Tool 'curl' ($arguments + @($Url))
  }
}

# The work item's tags.
function Read-HostedLabels([string]$Number) {
  $answer = Invoke-Ado 'GET' "https://dev.azure.com/$organization/_apis/wit/workitems/$($Number)?api-version=7.1"
  if ($answer.Code -ne 0) { return $null }
  try { $item = ConvertFrom-Json -InputObject $answer.Text -NoEnumerate } catch { return $null }
  $tags = "$($item.fields.'System.Tags')"
  , [string[]]@($tags -split ';' | ForEach-Object { $_ -replace '^ +| +$', '' } | Where-Object { $_ -ne '' })
}

# Replaces every tag on the work item. Setting System.Tags replaces the whole string.
function Write-HostedLabels([string]$Number, [string[]]$Values) {
  foreach ($value in $Values) {
    if ($value.Contains(';')) { Stop-Tracker "an Azure DevOps tag cannot contain a semicolon: $value" }
  }
  $tags = @($Values | Where-Object { $_ -ne '' }) -join '; '
  $body = ConvertTo-JsonBody @([ordered]@{ op = 'add'; path = '/fields/System.Tags'; value = $tags })
  (Invoke-Ado 'PATCH' "https://dev.azure.com/$organization/_apis/wit/workitems/$($Number)?api-version=7.1" 'application/json-patch+json' $body).Code -eq 0
}

function Add-HostedComment([string]$Number, [string]$Text) {
  $body = ConvertTo-JsonBody ([ordered]@{ text = $Text })
  (Invoke-Ado 'POST' "https://dev.azure.com/$organization/$project/_apis/wit/workItems/$Number/comments?format=markdown&api-version=7.1-preview.4" 'application/json' $body).Code -eq 0
}

# Prints the work item's address.
function Write-HostedUrl([string]$Number) {
  if ((Invoke-Ado 'GET' "https://dev.azure.com/$organization/_apis/wit/workitems/$($Number)?api-version=7.1").Code -ne 0) { return $false }
  Write-Line "https://dev.azure.com/$organization/$project/_workitems/edit/$Number"
  $true
}

# The id of one work item in the project, '' when it has none.
function Get-HostedProbe {
  $body = ConvertTo-JsonBody ([ordered]@{ query = 'SELECT [System.Id] FROM WorkItems WHERE [System.TeamProject] = @project' })
  $answer = Invoke-Ado 'POST' "https://dev.azure.com/$organization/$project/_apis/wit/wiql?`$top=1&api-version=7.1" 'application/json' $body
  if ($answer.Code -ne 0) { return $null }
  try { $result = ConvertFrom-Json -InputObject $answer.Text -NoEnumerate } catch { return $null }
  $items = @($result.workItems)
  if ($items.Count -eq 0 -or $null -eq $items[0].id) { return '' }
  "$($items[0].id)" -replace "`r", ''
}
