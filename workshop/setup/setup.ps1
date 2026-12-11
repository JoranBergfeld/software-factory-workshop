#Requires -Version 7
# Workshop setup. The PowerShell version of setup.sh, with the same options, lines,
# files and exit codes. Records the participant's answers in workshop/config.yml, writes
# the repository-level MCP configuration in .github/mcp.json, and runs preflight last.
# The workshop-setup skill asks the questions and runs a setup script with the answers.
# See workshop/setup/README.md.
#
#   pwsh workshop/setup/setup.ps1 [--tracker <markdown|github|azure-devops|jira>]
#                                 [--repository <owner/name>]          for github
#                                 [--organization <name>] [--project <name>]   for azure-devops
#                                 [--site <name>.atlassian.net] [--project <key>]  for jira
#                                 [--remote <none|github|azure-repos|any other host>]
#                                 [--lanes <none|azure,playwright-mcp,hosted-review>]
#
# Every option has a default: markdown, none, none. A remote other than github or
# azure-repos is recorded as none. Writes no secret: a token is named by the
# environment variable that holds it.
#
# Exits with preflight's exit code: 0 when preflight passes, 1 when it fails.
# Exit 2 is a usage error and writes nothing.
#
# SETUP_ROOT overrides the folder the files are written into (the repository root).
# SETUP_PREFLIGHT overrides the preflight script: it names the bash version, and this
# script runs the .ps1 beside it. The tests use both.

function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())
$stderr = New-LineWriter ([Console]::OpenStandardError())

$repo = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../..'))
$root = if ($env:SETUP_ROOT) { $env:SETUP_ROOT } else { $repo }
$preflight = if ($env:SETUP_PREFLIGHT) { $env:SETUP_PREFLIGHT -replace '\.sh$', '.ps1' } else { Join-Path $repo 'workshop/preflight/preflight.ps1' }

# The state labels, in the order of the spec's table.
$stateLabels = @(
  'needs-triage'
  'needs-info'
  'ready-for-classification'
  'size:small'
  'size:medium'
  'size:large'
  'ready-for-spec'
  'ready-for-build'
  'ready-for-review'
  'ready-for-deploy'
  'escalate to human'
)

function Stop-Setup([string]$Message) {
  $stderr.WriteLine("setup: $Message")
  exit 2
}

$answers = @{ tracker = 'markdown'; organization = ''; repository = ''; project = ''; site = ''; remote = 'none'; lanes = 'none' }
$i = 0
while ($i -lt $args.Count) {
  $option = $args[$i]
  if ($i + 1 -ge $args.Count) { Stop-Setup "$option needs a value" }
  switch -CaseSensitive ($option) {
    '--tracker' { $answers.tracker = $args[$i + 1] }
    '--organization' { $answers.organization = $args[$i + 1] }
    '--repository' { $answers.repository = $args[$i + 1] }
    '--project' { $answers.project = $args[$i + 1] }
    '--site' { $answers.site = $args[$i + 1] }
    '--remote' { $answers.remote = $args[$i + 1] }
    '--lanes' { $answers.lanes = $args[$i + 1] }
    default { Stop-Setup "unknown option $option; the options are --tracker, --repository, --organization, --project, --site, --remote and --lanes" }
  }
  $i += 2
}
$tracker = $answers.tracker
$organization = $answers.organization
$repository = $answers.repository
$project = $answers.project
$site = $answers.site
$remote = $answers.remote
$lanes = $answers.lanes

if ($tracker -cnotin 'markdown', 'github', 'azure-devops', 'jira') {
  Stop-Setup "unknown tracker $tracker; the trackers are markdown, github, azure-devops and jira"
}

# Each hosted tracker needs to know where its tickets are, and takes no answer meant for another tracker.
$needed = switch ($tracker) {
  'markdown' { @() }
  'github' { @('repository') }
  'azure-devops' { @('organization', 'project') }
  'jira' { @('site', 'project') }
}
foreach ($answer in 'repository', 'organization', 'project', 'site') {
  $value = $answers[$answer]
  if ($answer -cin $needed) {
    if (-not $value) { Stop-Setup "the $tracker tracker needs --$answer" }
  } elseif ($value) {
    Stop-Setup "--$answer is not an answer for the $tracker tracker"
  }
}
switch ($tracker) {
  'github' {
    if ($repository -cnotmatch '^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+\z') { Stop-Setup "a GitHub repository is written owner/name: $repository" }
  }
  'azure-devops' {
    if ($organization -cmatch '[^A-Za-z0-9-]') { Stop-Setup "an Azure DevOps organization name has only letters, digits and hyphens: $organization" }
    if ($project -cmatch '[^A-Za-z0-9._-]') { Stop-Setup "write the Azure DevOps project name with letters, digits, dots, underscores and hyphens: $project" }
  }
  'jira' {
    if ($site -cnotmatch '^[a-z0-9-]+\.atlassian\.net\z') { Stop-Setup "a Jira Cloud site is written <name>.atlassian.net: $site" }
    if ($project -cnotmatch '^[A-Z][A-Z0-9_]+\z') { Stop-Setup "a Jira project key is capital letters and digits, such as ESHOP: $project" }
  }
}

$remoteNote = ''
if ($remote -cnotin 'none', 'github', 'azure-repos') {
  $remoteNote = "The remote $remote is not github or azure-repos, so it is recorded as none."
  $remote = 'none'
}

$azure = 'false'
$playwright = 'false'
$hostedReview = 'false'
if ($lanes -cne 'none') {
  $chosen = [Collections.Generic.List[string]]$lanes.Split(',')
  # Like bash's read -a, a trailing comma adds no lane.
  if ($chosen.Count -gt 0 -and $chosen[$chosen.Count - 1] -eq '') { $chosen.RemoveAt($chosen.Count - 1) }
  foreach ($lane in $chosen) {
    switch -CaseSensitive ($lane) {
      'azure' { $azure = 'true' }
      'playwright-mcp' { $playwright = 'true' }
      'hosted-review' { $hostedReview = 'true' }
      default { Stop-Setup "unknown optional lane $lane; the lanes are azure, playwright-mcp and hosted-review" }
    }
  }
}
if ($hostedReview -eq 'true' -and $remote -cne 'github') {
  Stop-Setup 'hosted review runs on a GitHub repository; choose --remote github or leave hosted-review out'
}

# The environment variable that holds the tracker's token. The name is written, never the value.
$tokenVariable = switch ($tracker) {
  'markdown' { 'none' }
  'github' { 'GITHUB_MCP_TOKEN' }
  'azure-devops' { 'ADO_MCP_PAT' }
  'jira' { 'JIRA_MCP_AUTH' }
}

# The field of a ticket that holds the state labels, and the value a state label is stored as.
# GitHub Issues and Jira have labels. Azure DevOps has tags, in the System.Tags field.
# A Jira label cannot contain a space, so a space becomes a hyphen there.
$labelField = if ($tracker -eq 'azure-devops') { 'System.Tags' } else { 'labels' }
function Get-StoredValue([string]$Label) {
  if ($tracker -eq 'jira') { $Label.Replace(' ', '-') } else { $Label }
}

function Get-Config {
  '# Workshop configuration, written by workshop setup: bash workshop/setup/setup.sh'
  '# Run setup again to change it. workshop/setup/README.md describes every field.'
  '# No secret belongs in this file.'
  "tracker: $tracker"
  if ($repository) { "repository: $repository" }
  if ($organization) { "organization: $organization" }
  if ($site) { "site: $site" }
  if ($project) { "project: $project" }
  "tracker-token-variable: $tokenVariable"
  "remote: $remote"
  'lanes:'
  "  azure: $azure"
  "  playwright-mcp: $playwright"
  "  hosted-review: $hostedReview"
  'labels:'
  "  field: $labelField"
  '  map:'
  foreach ($label in $stateLabels) {
    "    `"$label`": `"$(Get-StoredValue $label)`""
  }
}

# One MCP server entry per line, joined with commas by Get-Mcp.
function Get-McpServers {
  switch ($tracker) {
    'github' {
      '    "github-issues": { "type": "http", "url": "https://api.githubcopilot.com/mcp/", "headers": { "Authorization": "Bearer ${GITHUB_MCP_TOKEN}" }, "tools": ["*"] }'
    }
    'azure-devops' {
      "    `"azure-devops`": { `"type`": `"local`", `"command`": `"mcp-server-azuredevops`", `"args`": [`"$organization`", `"-a`", `"pat`", `"-d`", `"core`", `"work`", `"work-items`"], `"env`": { `"PERSONAL_ACCESS_TOKEN`": `"`${ADO_MCP_PAT}`" }, `"tools`": [`"*`"] }"
    }
    'jira' {
      '    "jira": { "type": "http", "url": "https://mcp.atlassian.com/v2/mcp", "headers": { "Authorization": "Basic ${JIRA_MCP_AUTH}" }, "tools": ["*"] }'
    }
  }
  if ($azure -eq 'true') {
    '    "azure": { "type": "local", "command": "azmcp", "args": ["server", "start"], "env": { "AZURE_TOKEN_CREDENTIALS": "AzureCliCredential" }, "tools": ["*"] }'
  }
  if ($playwright -eq 'true') {
    '    "playwright": { "type": "local", "command": "playwright-mcp", "args": ["--headless", "--isolated", "--browser", "chromium"], "tools": ["*"] }'
  }
}

function Get-Mcp {
  $servers = @(Get-McpServers)
  if ($servers.Count -eq 0) {
    '{ "mcpServers": {} }'
  } else {
    '{'
    '  "mcpServers": {'
    for ($n = 0; $n -lt $servers.Count; $n++) {
      if ($n -lt $servers.Count - 1) { $servers[$n] + ',' } else { $servers[$n] }
    }
    '  }'
    '}'
  }
}

# Writes lines to a file as UTF-8 without a byte order mark, each ending in LF.
function Write-Lines([string]$Path, [string[]]$Lines) {
  [IO.File]::WriteAllText($Path, (($Lines | ForEach-Object { "$_`n" }) -join ''), [Text.UTF8Encoding]::new($false))
}

$null = New-Item -ItemType Directory -Force -Path (Join-Path $root 'workshop'), (Join-Path $root '.github')
Write-Lines (Join-Path $root 'workshop/config.yml') @(Get-Config)
Write-Lines (Join-Path $root '.github/mcp.json') @(Get-Mcp)

$stdout.WriteLine("Wrote workshop/config.yml: tracker $tracker, remote $remote, optional lanes $lanes.")
$stdout.WriteLine('Wrote .github/mcp.json.')
if ($remoteNote) { $stdout.WriteLine($remoteNote) }
if ($tracker -ne 'markdown') {
  $stdout.WriteLine("State labels are stored in $tracker's $labelField field. workshop/setup/$tracker.md describes the tracker.")
  $stdout.WriteLine("Set the environment variable $tokenVariable to the tracker's token before you start Copilot. workshop/setup/README.md says what it holds.")
}

$stdout.WriteLine('Running preflight: pwsh workshop/preflight/preflight.ps1')
& ([Environment]::ProcessPath) -NoLogo -NoProfile -ExecutionPolicy Bypass -File $preflight | ForEach-Object { $stdout.WriteLine($_) }
$result = $LASTEXITCODE
if ($result -eq 0) {
  $stdout.WriteLine('Preflight passed. Setup is done.')
} else {
  $stdout.WriteLine('Preflight failed. Setup wrote the configuration; fix the FAIL lines above and run preflight again.')
}
exit $result
