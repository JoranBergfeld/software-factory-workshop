#Requires -Version 7
# The security scan. Copy it to checks/required/, with security.sh, to make it a
# required check. The checks runner runs it in a checkout of the candidate's revision,
# with CANDIDATE_BASE set. See workshop/review/review/README.md.
# The PowerShell version of security.sh. It reads SARIF with ConvertFrom-Json and needs
# no jq.
#
# It runs the CodeQL CLI on the checkout while dotnet builds the Catalog API, runs the
# default C# queries and reads the results, written as SARIF. The check fails when a
# result is on a line the candidate added or changed since its base. A result on a line
# the candidate did not touch was already on the target branch: the check counts it and
# does not fail for it.
#
# REVIEW_SCAN_COMMAND replaces the scan. Here it is a PowerShell command. It runs with
# SCAN_OUTPUT set and must write one SARIF file there. Another scanner that writes
# SARIF, such as Semgrep, fits here. CODEQL names the CodeQL CLI (the default is codeql
# on the PATH).

. (Join-Path $PSScriptRoot ../../../common.ps1)
if (-not $env:CANDIDATE_BASE) {
  Write-ErrorLine 'CANDIDATE_BASE: security.sh runs from the checks runner, which sets CANDIDATE_BASE'
  exit 127
}
$base = $env:CANDIDATE_BASE

$scratch = New-TemporaryPath
$null = New-Item -ItemType Directory -Path $scratch
try {
  $env:SCAN_OUTPUT = Join-Path $scratch scan.sarif
  $env:SCAN_DATABASE = Join-Path $scratch database
  $command = $env:REVIEW_SCAN_COMMAND
  if (-not $command) {
    $codeql = if ($env:CODEQL) { $env:CODEQL } else { 'codeql' }
    if (-not (Get-Command -Name $codeql -ErrorAction Ignore)) {
      Write-Line "The security scan needs the CodeQL CLI, and $codeql is not installed. Install it, or set CODEQL to its path."
      exit 1
    }
    $command = '$codeql = if ($env:CODEQL) { $env:CODEQL } else { ''codeql'' }; ' +
      '& $codeql database create $env:SCAN_DATABASE --language=csharp --build-mode=manual --source-root . --command ''dotnet build src/Catalog.API/Catalog.API.csproj'' | Out-Null; ' +
      'if ($LASTEXITCODE -eq 0) { & $codeql database analyze $env:SCAN_DATABASE codeql/csharp-queries --format=sarif-latest --output=$env:SCAN_OUTPUT }'
  }
  Write-Line "running: $command"
  $started = [DateTime]::UtcNow
  if (-not (Invoke-CommandText $command)) { Write-Line 'The scan failed.'; exit 1 }
  Write-Line "the scan took $([int][Math]::Floor(([DateTime]::UtcNow - $started).TotalSeconds)) seconds"
  if (-not (Test-Path -LiteralPath $env:SCAN_OUTPUT -PathType Leaf) -or (Get-Item -LiteralPath $env:SCAN_OUTPUT).Length -eq 0) {
    Write-Line 'The scan wrote no SARIF file.'
    exit 1
  }

  # Every result as file:line, rule, level and message. A result without a level has its
  # rule's default level, which CodeQL leaves on the rule.
  try { $sarif = ConvertFrom-JsonText ([IO.File]::ReadAllText($env:SCAN_OUTPUT)) }
  catch { Write-Line "The scan's output is not SARIF that the check can read."; exit 1 }
  function Get-Value($Object, [string[]]$Path) {
    foreach ($key in $Path) {
      if ($Object -is [Collections.IDictionary] -and $Object.Contains($key)) { $Object = $Object[$key] }
      elseif ($Object -is [array] -and $key -match '^[0-9]+$' -and [int]$key -lt $Object.Count) { $Object = $Object[[int]$key] }
      else { return $null }
    }
    $Object
  }
  # jq's a // b: b when a is null or false.
  function Get-Either($Value, $Default) { if ($null -eq $Value -or $Value -is [bool] -and -not $Value) { $Default } else { $Value } }
  $results = [Collections.Generic.List[object]]::new()
  foreach ($run in @(Get-Value $sarif runs)) {
    if ($run -isnot [Collections.IDictionary]) { continue }
    $levels = @{}
    foreach ($rule in @(Get-Value $run tool, driver, rules)) {
      if ($rule -is [Collections.IDictionary]) { $levels["$(Get-Value $rule id)"] = Get-Either (Get-Value $rule defaultConfiguration, level) 'warning' }
    }
    foreach ($result in @(Get-Value $run results)) {
      if ($result -isnot [Collections.IDictionary]) { continue }
      $where = Get-Either (Get-Value $result locations, 0, physicalLocation) @{}
      $ruleId = Get-Either (Get-Value $result ruleId) (Get-Either (Get-Value $result rule, id) 'unknown')
      $level = Get-Either (Get-Value $result level) (Get-Either $levels["$ruleId"] 'warning')
      $message = ("$(Get-Either (Get-Value $result message, text) '')" -split "`n")[0].Replace("`r", '')
      $results.Add([pscustomobject]@{
          At = "$(Get-Either (Get-Value $where artifactLocation, uri) 'unknown'):$(Get-Either (Get-Value $where region, startLine) 0)"
          Rule = "$ruleId"; Level = "$level"; Message = $message
        })
    }
  }

  # Every line the candidate added or changed, as file:line.
  $changed = [Collections.Generic.HashSet[string]]::new([StringComparer]::Ordinal)
  $file = ''
  foreach ($line in (Get-Lines (Invoke-Git -Arguments @('diff', '-U0', '--no-color', '--no-renames', $base, 'HEAD')).Output)) {
    if ($line.StartsWith('+++ ', [StringComparison]::Ordinal)) { $file = $line.Substring(4) -replace '^b/', ''; continue }
    if ($line -match '^@@ \S+ \+([0-9]+)(,([0-9]+))?') {
      $start = [int]$Matches[1]
      $count = if ($Matches[3]) { [int]$Matches[3] } else { 1 }
      for ($n = $start; $n -lt $start + $count; $n++) { [void]$changed.Add("${file}:$n") }
    }
  }

  $new = @($results | Where-Object { $changed.Contains($_.At) })
  $old = @($results | Where-Object { -not $changed.Contains($_.At) })
  if ($old.Count -gt 0) {
    Write-Line "Results on lines this candidate did not change, already on the target branch: $($old.Count)"
  }
  if ($new.Count -gt 0) {
    Write-Line 'Results on lines this candidate added or changed:'
    foreach ($result in $new) { Write-Line "  $($result.At) $($result.Rule) ($($result.Level)): $($result.Message)" }
    exit 1
  }
  Write-Line 'No result on a line this candidate added or changed.'
} finally {
  Remove-Item -LiteralPath $scratch -Recurse -Force -ErrorAction Ignore
}
