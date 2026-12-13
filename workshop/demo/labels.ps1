#Requires -Version 7
# Creates the labels the demonstration's workflows read and set in the demo repository:
# the state labels of the work issue, and the incident labels of Operate's incident issue.
# The PowerShell version of labels.sh. Run it once from the demo repository's checkout:
#   pwsh workshop/demo/labels.ps1
# It uses gh, so GH_REPO or the checkout's remote decides the repository. A label that
# exists already is updated, so running it again is safe.

. (Join-Path $PSScriptRoot ../review/common.ps1)

if (-not (Get-Command -Name gh -ErrorAction Ignore)) {
  Write-ErrorLine 'labels: gh is not installed or not on the PATH'
  exit 1
}

# name, colour, description
$labels = @(
  'needs-triage|d4c5f9|Starts triage'
  'needs-info|fbca04|Waits on the reporter'
  'ready-for-classification|c5def5|Starts classification'
  'size:small|bfdadc|Predicted size: small'
  'size:medium|7fc8c4|Predicted size: medium'
  'size:large|3d9a96|Predicted size: large'
  'ready-for-spec|0e8a16|Starts Specification'
  'ready-for-build|0e8a16|Starts Build'
  'ready-for-review|0e8a16|Starts Review'
  'ready-for-deploy|0e8a16|Starts Deploy'
  'escalate to human|b60205|Paused until a person replaces it with the trigger label'
  'cross-cutting|e99695|Reaches beyond one shop capability'
  'type:bug|d73a4a|Type set by triage'
  'type:feature|a2eeef|Type set by triage'
  'type:chore|cfd3d7|Type set by triage'
  'incident|b60205|An incident Operate opened from a failed checkout probe'
  'ready-for-investigation|fef2c0|Incident: starts investigation'
  'rollback-proposed|fef2c0|Incident: the diagnosis check proposes a rollback'
  'rollback-approved|fef2c0|Incident: starts mitigation'
  'rolled-back|fef2c0|Incident: starts the recovery check'
  'recovered|fef2c0|Incident: the probe passed; starts the prevention handoff'
  'follow-up-filed|fef2c0|Incident: the prevention issue is filed'
)

$failed = 0
foreach ($line in $labels) {
  $name, $colour, $description = $line.Split('|', 3)
  & gh label create $name --color $colour --description $description --force | ForEach-Object { Write-Line "$_" }
  if ($LASTEXITCODE -ne 0) {
    Write-ErrorLine "labels: could not create $name"
    $failed = 1
  }
}
exit $failed
