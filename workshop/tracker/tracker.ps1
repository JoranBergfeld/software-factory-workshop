#Requires -Version 7
# The local Markdown tracker. A ticket is one Markdown file in the tickets folder.
# See workshop/tracker/README.md.
#
#   pwsh workshop/tracker/tracker.ps1 create <bug|feature|chore> <title>   prints the new ticket's number
#   pwsh workshop/tracker/tracker.ps1 import <file>                        prints the new ticket's number
#   pwsh workshop/tracker/tracker.ps1 list
#   pwsh workshop/tracker/tracker.ps1 show <number>
#   pwsh workshop/tracker/tracker.ps1 path <number>
#   pwsh workshop/tracker/tracker.ps1 labels <number>                      one label per line
#   pwsh workshop/tracker/tracker.ps1 set-labels <number> [<label>...]     replaces every label
#   pwsh workshop/tracker/tracker.ps1 comment <number> <author>            reads the comment from stdin
#   pwsh workshop/tracker/tracker.ps1 probe                                hosted tracker: prints one ticket
#   pwsh workshop/tracker/tracker.ps1 state <number>                       prints open or closed
#   pwsh workshop/tracker/tracker.ps1 close <number>                       closes the ticket
#
# With a hosted tracker in the configuration (github, azure-devops or jira), labels,
# set-labels, comment, path and probe go to that tracker through hosted/<tracker>.ps1.
# TRACKER_DIR overrides the tickets folder. TRACKER_NOW overrides the time stamped on comments.
#
# Labels are read and written through the label mapping in the workshop configuration,
# workshop/config.yml, which workshop setup writes: the front matter field that holds the
# labels, and the value each state label is stored as. A label the mapping does not name
# is stored as it is. Without a configuration, or without a mapping in it, the field is
# labels and every label is stored as it is. WORKSHOP_CONFIG overrides the configuration file.
#
# The PowerShell version of tracker.sh: the same commands, output, exit codes and ticket
# files. It writes LF line endings and UTF-8 without a byte order mark, reads a CRLF line
# ending as LF, as Git Bash does. Like tracker.sh it needs gh for GitHub Issues and curl
# for Azure DevOps and Jira. It reads JSON with ConvertFrom-Json and does not need jq.

$ErrorActionPreference = 'Stop'
$utf8 = [System.Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$OutputEncoding = $utf8

function Write-Line([string]$Text) { [Console]::Out.Write("$Text`n") }

function Stop-Tracker([string]$Message) {
  [Console]::Error.Write("tracker: $Message`n")
  exit 2
}

function Get-Setting([string]$Name, [string]$Default) {
  $value = [Environment]::GetEnvironmentVariable($Name)
  if ([string]::IsNullOrEmpty($value)) { $Default } else { $value }
}

# Splits text into lines the way awk does in Git Bash: on LF, with the CR of a CRLF line
# ending dropped, and without an empty last line when the text ends in LF.
function Split-Lines([string]$Text) {
  if ($Text -eq '') { return , @() }
  $lines = ($Text -replace "`r`n", "`n") -split "`n"
  if ($Text.EndsWith("`n")) { $lines = $lines[0..($lines.Count - 2)] }
  , [string[]]$lines
}

function Read-Utf8([string]$Path) { [System.IO.File]::ReadAllText($Path, $utf8) }
function Write-Utf8([string]$Path, [string]$Text) { [System.IO.File]::WriteAllText($Path, $Text, $utf8) }

# All of stdin, without its trailing newlines, as $(cat) gives it in Git Bash.
function Read-Stdin {
  $reader = [System.IO.StreamReader]::new([Console]::OpenStandardInput(), $utf8)
  ($reader.ReadToEnd() -replace "`r`n", "`n").TrimEnd("`n")
}

$here = $PSScriptRoot
$tickets = Get-Setting 'TRACKER_DIR' (Join-Path $here 'tickets')
$config = Get-Setting 'WORKSHOP_CONFIG' (Join-Path $here '../config.yml')

# The label mapping. $labelField is the front matter field; $storedAs maps a state label
# to the value in that field, and $stateLabel maps it back.
$labelField = 'labels'
$storedAs = @{}
$stateLabel = @{}
$setting = @{}
if (Test-Path -LiteralPath $config -PathType Leaf) {
  $inLabels = $false
  $inMap = $false
  foreach ($line in (Split-Lines ((Read-Utf8 $config) -replace "`r", ''))) {
    if ($line -cmatch '^[a-z-]+: [^\s]') {
      $key = $line.Substring(0, $line.IndexOf(':'))
      $setting[$key] = $line.Substring($key.Length + 2)
    }
    if ($line -cmatch '^[^\s#]') { $inLabels = ($line -ceq 'labels:'); $inMap = $false; continue }
    if (-not $inLabels) { continue }
    if ($line.StartsWith('  field: ', [StringComparison]::Ordinal)) {
      $field = $line.Substring(9)
      if ($field -cne 'none') { $labelField = $field }
      continue
    }
    if ($line -ceq '  map:') { $inMap = $true; continue }
    if ($line -cmatch '^  [^\s]') { $inMap = $false; continue }
    if ($inMap -and $line -cmatch '^    "([^"]*)": "([^"]*)"$') {
      $key = $Matches[1]
      $value = $Matches[2]
      if ($value.Contains(',')) { Stop-Tracker "$config maps $key to a value with a comma: $value" }
      $storedAs[$key] = $value
      $stateLabel[$value] = $key
    }
  }
}
$kind = if ($setting.ContainsKey('tracker') -and $setting['tracker'] -ne '') { $setting['tracker'] } else { 'markdown' }
switch -CaseSensitive ($kind) {
  'markdown' {
    if ($labelField -ceq 'id' -or $labelField -ceq 'title' -or $labelField -cnotmatch '^[A-Za-z0-9_-]+$') {
      Stop-Tracker "$config names a label field that cannot be used: $labelField"
    }
  }
  { $_ -in 'github', 'azure-devops', 'jira' } { }
  default { Stop-Tracker "$config names a tracker this script does not know: $kind" }
}

function Get-StoredValue([string]$Label) {
  if ($storedAs.ContainsKey($Label)) { $storedAs[$Label] } else { $Label }
}

# Turns stored label values into state labels, one per line.
function ConvertTo-StateLabels([string[]]$Values) {
  foreach ($value in $Values) {
    $value = $value.Trim()
    if ($value -eq '') { continue }
    if ($stateLabel.ContainsKey($value)) { $stateLabel[$value] } else { $value }
  }
}

# The labels in a stored field value, as state labels.
function Read-Labels([string]$Value) {
  ConvertTo-StateLabels ($Value -split ',')
}

function Show-Usage([string]$Command) {
  $lines = Split-Lines (Read-Utf8 $PSCommandPath)
  foreach ($line in $lines[1..18]) { Write-Line ($line -replace '^# ?', '') }
  if ($Command -ne '') { exit 2 }
  exit 0
}

$command = if ($args.Count -gt 0) { [string]$args[0] } else { '' }
[string[]]$rest = if ($args.Count -gt 1) { $args[1..($args.Count - 1)] } else { @() }

# A hosted tracker: GitHub Issues, Azure DevOps or Jira. hosted/<tracker>.ps1 talks to it.
# The commands here map labels and number tickets the same way for every tracker.
if ($kind -ne 'markdown') {
  $repository = $setting['repository']
  $organization = $setting['organization']
  $project = $setting['project']
  $site = $setting['site']
  $tokenVariable = $setting['tracker-token-variable']
  $token = ''

  # Runs a tool such as gh or curl, with the body on its stdin when one is given. Its
  # stderr goes straight through. Returns its exit code and its stdout.
  function Invoke-Tool([string]$Tool, [string[]]$Arguments, [string]$Body) {
    if ($PSBoundParameters.ContainsKey('Body')) { $out = $Body | & $Tool @Arguments } else { $out = & $Tool @Arguments }
    [pscustomobject]@{ Code = $LASTEXITCODE; Text = (@($out) -join "`n") }
  }
  function ConvertTo-JsonBody($Value) { ConvertTo-Json -InputObject $Value -Depth 10 -Compress }

  . (Join-Path $here "hosted/$kind.ps1")
  if (-not (Get-Command $hostedTool -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
    Stop-Tracker "the $kind tracker needs $hostedTool"
  }

  function Assert-Number([string]$Number) {
    if ($Number -notmatch '^[0-9]+$') { Stop-Tracker "not a ticket number: $Number" }
  }
  function Read-Token {
    if ([string]::IsNullOrEmpty($tokenVariable) -or $tokenVariable -eq 'none') {
      Stop-Tracker "$config names no tracker-token-variable; run workshop setup again"
    }
    $script:token = [Environment]::GetEnvironmentVariable($tokenVariable)
    if ([string]::IsNullOrEmpty($script:token)) {
      Stop-Tracker "the environment variable $tokenVariable is not set; it holds the $kind token. See workshop/setup/$kind.md."
    }
  }
  $first = if ($rest.Count -gt 0) { $rest[0] } else { '' }

  switch -CaseSensitive ($command) {
    'labels' {
      Assert-Number $first; Read-Token
      $stored = Read-HostedLabels $first
      if ($null -eq $stored) { Stop-Tracker "$kind has no ticket $first, or did not answer" }
      foreach ($label in (ConvertTo-StateLabels $stored)) { Write-Line $label }
      exit 0
    }
    'set-labels' {
      Assert-Number $first; Read-Token
      $labels = @($rest | Select-Object -Skip 1)
      foreach ($label in $labels) {
        if ($label.Contains(',')) { Stop-Tracker "a label cannot contain a comma: $label" }
      }
      $values = [string[]]@(foreach ($label in $labels) { Get-StoredValue $label })
      if (-not (Write-HostedLabels $first $values)) { Stop-Tracker "$kind did not replace the labels on ticket $first" }
    }
    'comment' {
      if ($rest.Count -ne 2) { Stop-Tracker 'usage: comment <number> <author>, with the comment on stdin' }
      Assert-Number $first; Read-Token
      $text = Read-Stdin
      if ($text -eq '') { Stop-Tracker 'the comment is empty' }
      $now = Get-Setting 'TRACKER_NOW' ([DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [cultureinfo]::InvariantCulture))
      if (-not (Add-HostedComment $first "### $($rest[1]), $now`n`n$text")) { Stop-Tracker "$kind did not take the comment on ticket $first" }
    }
    'path' {
      Assert-Number $first; Read-Token
      if (-not (Write-HostedUrl $first)) { Stop-Tracker "$kind has no ticket $first, or did not answer" }
    }
    'probe' {
      Read-Token
      $item = Get-HostedProbe
      if ($null -eq $item) { Stop-Tracker "the $kind token in $tokenVariable could not list a ticket" }
      if ($item -eq '') { Stop-Tracker "the $kind token in $tokenVariable lists no ticket; create one ticket first" }
      Write-Line $item
    }
    { $_ -in 'create', 'import', 'list', 'show', 'state', 'close' } {
      Stop-Tracker "$command is a command of the Markdown tracker. On the $kind tracker, create, read and close tickets in $kind itself. The tracker commands read labels, replace labels, add comments and probe."
    }
    default { Show-Usage $command }
  }
  exit 0
}

function Get-TicketPath([string]$Number) {
  if ($Number -notmatch '^[0-9]+$') { Stop-Tracker "not a ticket number: $Number" }
  if (Test-Path -LiteralPath $tickets -PathType Container) {
    $match = Get-ChildItem -LiteralPath $tickets -File | Where-Object Name -Like "$Number-*.md" |
      Sort-Object Name -Culture ([cultureinfo]::InvariantCulture) | Select-Object -First 1
    if ($match) { return (Join-Path $tickets $match.Name) }
  }
  Stop-Tracker "no ticket $Number in $tickets"
}

# The ticket files, in the order bash lists them.
function Get-TicketFiles {
  if (-not (Test-Path -LiteralPath $tickets -PathType Container)) { return }
  Get-ChildItem -LiteralPath $tickets -File -Filter '*.md' | Where-Object Name -Like '*.md' |
    Sort-Object Name -Culture ([cultureinfo]::InvariantCulture) | ForEach-Object { Join-Path $tickets $_.Name }
}

function Get-NextNumber {
  $highest = 0
  foreach ($file in (Get-TicketFiles)) {
    $number = (Split-Path -Leaf $file) -replace '-.*$', ''
    if ($number -notmatch '^[0-9]+$') { continue }
    if ([long]$number -gt $highest) { $highest = [long]$number }
  }
  $highest + 1
}

function Get-Slug([string]$Title) {
  $slug = [regex]::Replace($Title, '[A-Z]', { param($m) $m.Value.ToLowerInvariant() })
  $slug = ($slug -creplace '[^a-z0-9]+', '-') -replace '^-+', '' -replace '-+$', ''
  if ($slug.Length -gt 60) { $slug = $slug.Substring(0, 60) }
  $slug
}

# Writes a new ticket: number, title, the needs-triage label and the body.
function Write-Ticket([long]$Number, [string]$Title, [string]$Body) {
  [void](New-Item -ItemType Directory -Force -Path $tickets)
  $path = Join-Path $tickets "$Number-$(Get-Slug $Title).md"
  Write-Utf8 $path "---`nid: $Number`ntitle: $Title`n${labelField}: $(Get-StoredValue 'needs-triage')`n---`n`n$Body"
  Write-Line $Number
}

# The value of a front matter field.
function Get-Field([string]$Path, [string]$Name) {
  $lines = Split-Lines (Read-Utf8 $Path)
  if ($lines.Count -eq 0 -or $lines[0] -cne '---') { return '' }
  foreach ($line in ($lines | Select-Object -Skip 1)) {
    if ($line -ceq '---') { break }
    if ($line.StartsWith("${Name}: ", [StringComparison]::Ordinal)) { return $line.Substring($Name.Length + 2) }
    if ($line -ceq "${Name}:") { break }
  }
  ''
}

# Rewrites a ticket file line by line, as awk does: every line ends in LF.
function Set-TicketLines([string]$Path, [string[]]$Lines) {
  $text = if ($Lines.Count -gt 0) { ($Lines -join "`n") + "`n" } else { '' }
  Write-Utf8 "$Path.new" $text
  Move-Item -LiteralPath "$Path.new" -Destination $Path -Force
}

$first = if ($rest.Count -gt 0) { $rest[0] } else { '' }
switch -CaseSensitive ($command) {
  'create' {
    if ($rest.Count -ne 2) { Stop-Tracker 'usage: create <bug|feature|chore> <title>' }
    $form = Join-Path $here "forms/$first.md"
    if (-not (Test-Path -LiteralPath $form -PathType Leaf)) { Stop-Tracker "no issue form named $first; the forms are bug, feature and chore" }
    Write-Ticket (Get-NextNumber) $rest[1] (Read-Utf8 $form)
  }
  'import' {
    if ($rest.Count -ne 1 -or $first -eq '' -or -not (Test-Path -LiteralPath $first -PathType Leaf)) { Stop-Tracker 'usage: import <file>' }
    $title = Get-Field $first 'title'
    if ($title -eq '') { Stop-Tracker "$first has no title in its front matter" }
    # The body is everything after the front matter, without the blank lines that open it.
    $part = 0
    $started = $false
    $body = [System.Text.StringBuilder]::new()
    $lines = Split-Lines (Read-Utf8 $first)
    for ($i = 0; $i -lt $lines.Count; $i++) {
      $line = $lines[$i]
      if ($i -eq 0 -and $line -ceq '---') { $part = 1; continue }
      if ($part -eq 1 -and $line -ceq '---') { $part = 2; continue }
      if ($part -eq 2) {
        if (-not $started -and $line -eq '') { continue }
        $started = $true
        [void]$body.Append("$line`n")
      }
    }
    Write-Ticket (Get-NextNumber) $title $body.ToString()
  }
  'list' {
    $rows = foreach ($file in (Get-TicketFiles)) {
      $labels = (Read-Labels (Get-Field $file $labelField)) -join ', '
      "$(Get-Field $file 'id')  $labels  $(Get-Field $file 'title')"
    }
    # sort -n: by the number the line starts with, then by the whole line.
    $rows | Sort-Object { if ($_ -match '^\s*([0-9]+)') { [long]$Matches[1] } else { 0 } }, { $_ } -CaseSensitive |
      ForEach-Object { Write-Line $_ }
  }
  'show' {
    $path = Get-TicketPath $first
    [Console]::Out.Flush()
    $stdout = [Console]::OpenStandardOutput()
    $bytes = [System.IO.File]::ReadAllBytes($path)
    $stdout.Write($bytes, 0, $bytes.Length)
    $stdout.Flush()
  }
  'path' {
    Write-Line (Get-TicketPath $first)
  }
  'labels' {
    $path = Get-TicketPath $first
    foreach ($label in (Read-Labels (Get-Field $path $labelField))) { Write-Line $label }
    exit 0
  }
  'set-labels' {
    $path = Get-TicketPath $first
    $labels = @($rest | Select-Object -Skip 1)
    foreach ($label in $labels) {
      if ($label.Contains(',')) { Stop-Tracker "a label cannot contain a comma: $label" }
    }
    $stored = foreach ($label in $labels) { Get-StoredValue $label }
    $joined = @($stored) -join ', '
    $inside = $false
    $lines = Split-Lines (Read-Utf8 $path)
    $out = for ($i = 0; $i -lt $lines.Count; $i++) {
      $line = $lines[$i]
      if ($i -eq 0 -and $line -ceq '---') { $inside = $true; $line; continue }
      if ($inside -and $line -ceq '---') { $inside = $false }
      if ($inside -and ($line -ceq "${labelField}:" -or $line.StartsWith("${labelField}: ", [StringComparison]::Ordinal))) {
        if ($joined -eq '') { "${labelField}:" } else { "${labelField}: $joined" }
        continue
      }
      $line
    }
    Set-TicketLines $path @($out)
  }
  'comment' {
    if ($rest.Count -ne 2) { Stop-Tracker 'usage: comment <number> <author>, with the comment on stdin' }
    $path = Get-TicketPath $first
    $text = Read-Stdin
    if ($text -eq '') { Stop-Tracker 'the comment is empty' }
    $now = Get-Setting 'TRACKER_NOW' ([DateTime]::UtcNow.ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", [cultureinfo]::InvariantCulture))
    $add = ''
    if ((Split-Lines (Read-Utf8 $path)) -cnotcontains '## Comments') { $add = "`n## Comments`n" }
    $add += "`n### $($rest[1]), $now`n`n$text`n"
    [System.IO.File]::AppendAllText($path, $add, $utf8)
  }
  'state' {
    $path = Get-TicketPath $first
    $state = Get-Field $path 'state'
    Write-Line $(if ($state -eq '') { 'open' } else { $state })
  }
  'close' {
    $path = Get-TicketPath $first
    # A closed ticket has the line state: closed after its labels.
    $inside = $false
    $written = $false
    $lines = Split-Lines (Read-Utf8 $path)
    $out = for ($i = 0; $i -lt $lines.Count; $i++) {
      $line = $lines[$i]
      if ($i -eq 0 -and $line -ceq '---') { $inside = $true; $line; continue }
      if ($inside -and $line.StartsWith('state:', [StringComparison]::Ordinal)) { continue }
      if ($inside -and $line -ceq '---') {
        if (-not $written) { 'state: closed' }
        $inside = $false
        $line
        continue
      }
      $line
      if ($inside -and ($line -ceq 'labels:' -or $line.StartsWith('labels: ', [StringComparison]::Ordinal))) {
        'state: closed'
        $written = $true
      }
    }
    Set-TicketLines $path @($out)
  }
  default { Show-Usage $command }
}
