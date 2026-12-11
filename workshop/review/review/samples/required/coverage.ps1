#Requires -Version 7
# The diff-coverage check. Copy it to checks/required/, with coverage.sh, to make it a
# required check. The checks runner runs it in a checkout of the candidate's revision,
# with CANDIDATE_BASE set. See workshop/review/review/README.md.
# The PowerShell version of coverage.sh.
#
# It runs the tests with the test platform's built-in coverage, written as Cobertura,
# and gives the Cobertura files to diff-cover. diff-cover compares the candidate's
# revision with its base, a commit in the local repository, so no git remote is needed.
# The check passes when the share of changed and added lines that a test exercises
# reaches the threshold in workshop/review/coverage.yml.
#
# The threshold is read from the base, the target branch's side, and never from the
# candidate. A candidate that changes the threshold file fails: a person owns it.
#
# REVIEW_COVERAGE_COMMAND replaces the coverage run. Here it is a PowerShell command. It
# runs with COVERAGE_DIR set and must write one or more *.cobertura.xml files under it.

. (Join-Path $PSScriptRoot ../../../common.ps1)
$config = 'workshop/review/coverage.yml'
if (-not $env:CANDIDATE_BASE) {
  Write-ErrorLine 'CANDIDATE_BASE: coverage.sh runs from the checks runner, which sets CANDIDATE_BASE'
  exit 127
}
$base = $env:CANDIDATE_BASE

if ((Invoke-Git -Arguments @('diff', '--quiet', $base, 'HEAD', '--', $config) -Silent).Code -ne 0) {
  Write-Line "The candidate changes $config. Only a person changes the coverage threshold, with a commit to main."
  exit 1
}
$threshold = ''
foreach ($line in (Get-Lines (Invoke-Git -Arguments @('show', "${base}:$config") -NoErrors).Output)) {
  if ($line -match '^diff-coverage:\s*([0-9]+)\s*(#.*)?$') { $threshold = $Matches[1]; break }
}
if ($threshold -eq '' -or [decimal]$threshold -gt 100) {
  Write-Line "There is no diff-coverage threshold from 0 to 100 in $config on the base $base."
  exit 1
}
if (-not (Get-Command -Name diff-cover -ErrorAction Ignore)) {
  Write-Line 'The coverage check needs diff-cover, and diff-cover is not installed. Install it with: pipx install diff-cover==12.0.0'
  exit 1
}

$env:COVERAGE_DIR = New-TemporaryPath
$null = New-Item -ItemType Directory -Path $env:COVERAGE_DIR
try {
  $command = if ($env:REVIEW_COVERAGE_COMMAND) { $env:REVIEW_COVERAGE_COMMAND } else {
    'node --test --experimental-test-coverage --test-reporter=spec --test-reporter=lcov --test-reporter-destination=/dev/stdout --test-reporter-destination="$env:COVERAGE_DIR/lcov.info" app/js/catalog.test.js app/js/basket.test.js app/js/checkout.test.js app/js/orders.test.js'
  }
  if (-not $env:REVIEW_COVERAGE_COMMAND -and -not (Get-Command -Name node -ErrorAction Ignore)) {
    Write-Line 'The coverage check needs node, and node is not installed.'
    exit 1
  }
  Write-Line "running: $command"
  if (-not (Invoke-CommandText $command)) { Write-Line 'The coverage run failed.'; exit 1 }

  $reports = @(Get-ChildItem -LiteralPath $env:COVERAGE_DIR -Recurse -File | Where-Object { $_.Name -eq 'lcov.info' -or $_.Name -like '*.cobertura.xml' } | ForEach-Object FullName | Sort-Object -Culture '')
  if ($reports.Count -eq 0) {
    Write-Line 'The coverage run wrote no Cobertura file under its results folder.'
    exit 1
  }

  Write-Line "running: diff-cover --compare-branch=$base --fail-under=$threshold"
  exit (Invoke-Program -Program diff-cover -Arguments ($reports + @("--compare-branch=$base", '--ignore-staged', '--ignore-unstaged', "--fail-under=$threshold"))).Code
} finally {
  Remove-Item -LiteralPath $env:COVERAGE_DIR -Recurse -Force -ErrorAction Ignore
}
