#Requires -Version 7
# The Foundry classifier tool, the PowerShell version of foundry-classify.sh. It sends one
# triaged ticket and the team's planning-poker examples to a decision model deployed in
# Microsoft Foundry, asks for the decision in the output schema of foundry-classify.tool.json,
# adds the route by the routing rule, and writes the classification output the schema
# check reads. See workshop/intake/classification/README.md, "Optional".
#
#   pwsh workshop/intake/classification/samples/foundry-classify.ps1 <ticket> [--out <file>]
#   pwsh workshop/intake/classification/samples/foundry-classify.ps1 <ticket> --request
#   pwsh workshop/intake/classification/samples/foundry-classify.ps1 <ticket> --recorded <response file> [--out <file>]
#
# The output goes to workshop/tracker/runs/<ticket>-classification.json unless --out
# names another file. --request prints the request body and sends nothing. --recorded
# reads a saved chat completions response in place of calling Foundry.
#
# Calling Foundry needs three environment variables:
#   FOUNDRY_ENDPOINT     the resource endpoint, such as https://<resource>.services.ai.azure.com
#   FOUNDRY_API_KEY      a key of the resource
#   FOUNDRY_DEPLOYMENT   the name of the model deployment
#
# Exit 0 when it wrote a decision. Exit 1 when the call failed, or when the model's
# answer is not a decision: the answer is then written as it is, and the schema check
# escalates it. Exit 2 is a usage error, a missing variable, or a ticket that is not
# eligible for classification, and writes nothing.
#
# Needs PowerShell 7 only: it calls Foundry with Invoke-WebRequest, not curl.
# TRACKER_DIR passes through to the tracker.

$ErrorActionPreference = 'Stop'
$utf8 = [Text.UTF8Encoding]::new($false)
[Console]::OutputEncoding = $utf8
$root = [IO.Path]::GetFullPath((Join-Path $PSScriptRoot '../../../..'))
$tracker = Join-Path $root 'workshop/tracker/tracker.ps1'
$eligible = Join-Path $root 'workshop/escalation/eligible.ps1'
$definition = Join-Path $PSScriptRoot 'foundry-classify.tool.json'
$examples = Join-Path $PSScriptRoot '../seed/planning-poker.md'

function Write-Line([string]$Text) { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text) { [Console]::Error.Write("$Text`n") }

# Runs another workshop script with PowerShell 7 in a process of its own, as the bash
# version runs it with bash. Its stdin is the given text, or empty. Its stderr goes to
# this script's stderr. Returns its exit code, and its stdout as text without the last
# newline and as lines.
function Invoke-Workshop([string]$Path, [string[]]$Arguments = @(), [string]$InputText = '') {
  $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', $Path) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.RedirectStandardInput = $true
  $start.StandardInputEncoding = $utf8
  $start.RedirectStandardOutput = $true
  $start.StandardOutputEncoding = $utf8
  $process = [Diagnostics.Process]::Start($start)
  $process.StandardInput.Write($InputText)
  $process.StandardInput.Close()
  $text = $process.StandardOutput.ReadToEnd().Replace("`r`n", "`n").TrimEnd("`n")
  $process.WaitForExit()
  [pscustomobject]@{ Code = $process.ExitCode; Text = $text; Lines = @(if ($text -ne '') { $text -split "`n" }) }
}

# A file's text without carriage returns or the last newlines.
function Read-Text([string]$Path) { [IO.File]::ReadAllText($Path).Replace("`r", '').TrimEnd("`n") }

# JSON as jq prints it: indented by two spaces, with a newline at the end.
function Format-Json([Text.Json.Nodes.JsonNode]$Node) {
  $options = [Text.Json.JsonSerializerOptions]::new()
  $options.WriteIndented = $true
  $options.Encoder = [Text.Encodings.Web.JavaScriptEncoder]::UnsafeRelaxedJsonEscaping
  $Node.ToJsonString($options).Replace("`r`n", "`n") + "`n"
}

# A JSON object from an ordered dictionary of strings, numbers, booleans, JSON nodes,
# dictionaries and lists of dictionaries. PowerShell would unroll a JSON object or list
# into its items on the pipeline, so the result is returned as one item and each value
# is assigned, never sent down the pipeline.
function New-JsonObject([Collections.Specialized.OrderedDictionary]$Fields) {
  $object = [Text.Json.Nodes.JsonObject]::new()
  foreach ($name in $Fields.Keys) {
    $value = $Fields[$name]
    if ($null -eq $value -or $value -is [Text.Json.Nodes.JsonNode]) { $object[$name] = $value }
    elseif ($value -is [Collections.Specialized.OrderedDictionary]) { $object[$name] = New-JsonObject $value }
    elseif ($value -is [array]) {
      $list = [Text.Json.Nodes.JsonArray]::new()
      foreach ($item in $value) { $list.Add((New-JsonObject $item)) }
      $object[$name] = $list
    }
    else { $object[$name] = [Text.Json.Nodes.JsonValue]::Create($value) }
  }
  , $object
}

function Exit-Usage {
  Write-ErrorLine 'usage: foundry-classify.sh <ticket> [--out <file> | --request | --recorded <response file>]'
  exit 2
}

if ($args.Count -lt 1) { Exit-Usage }
$ticket = [string]$args[0]
$out = Join-Path $root "workshop/tracker/runs/$ticket-classification.json"
$mode = 'call'
$recorded = ''
for ($i = 1; $i -lt $args.Count) {
  switch -CaseSensitive ($args[$i]) {
    '--out' { if ($i + 1 -ge $args.Count) { Exit-Usage }; $out = [string]$args[$i + 1]; $i += 2 }
    '--request' { $mode = 'request'; $i += 1 }
    '--recorded' { if ($i + 1 -ge $args.Count) { Exit-Usage }; $mode = 'recorded'; $recorded = [string]$args[$i + 1]; $i += 2 }
    default { Exit-Usage }
  }
}

$found = Invoke-Workshop $tracker @('path', $ticket)
if ($found.Code -ne 0) { exit 2 }
$path = $found.Text
$check = Invoke-Workshop $eligible @($ticket, 'classification')
if ($check.Code -ne 0) {
  Write-ErrorLine "foundry-classify: $($check.Text)"
  exit 2
}

if ($mode -eq 'call') {
  $missing = @('FOUNDRY_ENDPOINT', 'FOUNDRY_API_KEY', 'FOUNDRY_DEPLOYMENT' | Where-Object { -not [Environment]::GetEnvironmentVariable($_) })
  if ($missing.Count -gt 0) {
    Write-ErrorLine "foundry-classify: set $($missing -join ' ') to call Foundry. Nothing was written."
    exit 2
  }
}

$ticketLabels = (Invoke-Workshop $tracker @('labels', $ticket)).Lines
$labels = $ticketLabels -join ', '
$crossCutting = $ticketLabels -ccontains 'cross-cutting'

$instructions = 'You size one software ticket for a team that works on eShop, a .NET sample shop of several services. Compare the ticket with the team''s planning-poker examples: the same type, the same services, the same kind of change. Predict its size as small, medium or large, in the sizes the team used. A change to a contract between services, or to code every service shares, is rarely small. List the ids of the examples you compared with, and give one or two sentences on why, naming what changes. Do not decide priority or route.'

function Get-Request {
  $schema = [Text.Json.Nodes.JsonNode]::Parse([IO.File]::ReadAllText($definition))['outputSchema'].DeepClone()
  $deployment = if ($env:FOUNDRY_DEPLOYMENT) { $env:FOUNDRY_DEPLOYMENT } else { '' }
  , (New-JsonObject ([ordered]@{
      model = $deployment
      temperature = 0
      messages = @(
        [ordered]@{ role = 'system'; content = $instructions + "`n`n" + (Read-Text $examples) }
        [ordered]@{ role = 'user'; content = "Labels: $labels`n`n" + (Read-Text $path) }
      )
      response_format = [ordered]@{
        type = 'json_schema'
        json_schema = [ordered]@{ name = 'classification_decision'; strict = $true; schema = $schema }
      }
    }))
}

if ($mode -eq 'request') {
  [Console]::Out.Write((Format-Json (Get-Request)))
  exit 0
}

if ($mode -eq 'recorded') {
  if (-not (Test-Path -LiteralPath $recorded -PathType Leaf)) {
    Write-ErrorLine "foundry-classify: no recorded response at $recorded"
    exit 2
  }
  $response = Read-Text $recorded
}
else {
  $uri = ($env:FOUNDRY_ENDPOINT -replace '/$', '') + '/openai/v1/chat/completions'
  $failed = $false
  try {
    $answer = Invoke-WebRequest -Method Post -Uri $uri -ContentType 'application/json' -SkipHttpErrorCheck `
      -Headers @{ 'api-key' = $env:FOUNDRY_API_KEY } -Body $utf8.GetBytes((Format-Json (Get-Request)))
    $response = [string]$answer.Content
    $failed = $answer.StatusCode -ge 400
  }
  catch {
    $response = $_.Exception.Message
    $failed = $true
  }
  if ($failed) {
    Write-ErrorLine 'foundry-classify: the call to Foundry failed. Nothing was written.'
    Write-ErrorLine $response
    exit 1
  }
}

# The message content, as jq -r prints .choices[0].message.content, or nothing.
$content = ''
try {
  $node = [Text.Json.Nodes.JsonNode]::Parse($response)['choices'][0]['message']['content']
  if ($null -ne $node) {
    $content = if ($node.GetValueKind() -eq 'String') { $node.GetValue[string]() } elseif ($node.GetValueKind() -ne 'False') { $node.ToJsonString() } else { '' }
  }
}
catch { }
$content = $content.TrimEnd("`n")
if ($content -eq '') {
  Write-ErrorLine 'foundry-classify: the response has no message content. Nothing was written.'
  exit 1
}

[void][IO.Directory]::CreateDirectory([IO.Path]::GetDirectoryName([IO.Path]::GetFullPath($out)))
# The route is the routing rule's, not the model's: build for small work that is not
# cross-cutting, spec for every other ticket.
$answer = $null
try { $answer = [Text.Json.Nodes.JsonNode]::Parse($content) } catch { }
if ($answer -is [Text.Json.Nodes.JsonObject] -and $null -ne $answer['size'] -and $answer['size'].GetValueKind() -eq 'String') {
  $size = $answer['size'].GetValue[string]()
  $route = if ($size -ceq 'small' -and -not $crossCutting) { 'build' } else { 'spec' }
  $decision = [ordered]@{ size = $answer['size'].DeepClone(); route = $route }
  if ($answer.ContainsKey('examples')) {
    $decision['examples'] = $null
    if ($null -ne $answer['examples']) { $decision['examples'] = $answer['examples'].DeepClone() }
  }
  $decision['rationale'] = $null
  if ($null -ne $answer['rationale']) { $decision['rationale'] = $answer['rationale'].DeepClone() }
  [IO.File]::WriteAllText($out, (Format-Json (New-JsonObject $decision)), $utf8)
  Write-Line "ticket ${ticket}: Foundry predicted size:$size, route $route. Wrote $out"
  exit 0
}

[IO.File]::WriteAllText($out, "$content`n", $utf8)
Write-ErrorLine "foundry-classify: the model's answer is not a decision. Wrote it as it is to $out for the schema check."
exit 1
