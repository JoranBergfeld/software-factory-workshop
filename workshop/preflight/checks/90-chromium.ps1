#Requires -Version 7
# The Playwright MCP lane: Playwright's Chromium is in the browsers folder, which is
# $PLAYWRIGHT_BROWSERS_PATH, or ~/.cache/ms-playwright when that is not set.
# Skips when the playwright-mcp lane is off in workshop/config.yml.
# The PowerShell version of 90-chromium.sh.
function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

& (Join-Path $env:PREFLIGHT_REPO_ROOT 'workshop/preflight/lane-on.ps1') playwright-mcp
if ($LASTEXITCODE -ne 0) {
  $stdout.WriteLine('the playwright-mcp lane is off in workshop/config.yml')
  exit 77
}
$browsers = $env:PLAYWRIGHT_BROWSERS_PATH
if (-not $browsers) { $browsers = Join-Path $HOME '.cache/ms-playwright' }
$found = Get-ChildItem -LiteralPath $browsers -Filter 'chromium-*' -ErrorAction SilentlyContinue |
  Sort-Object Name | Select-Object -First 1
if (-not $found) {
  $stdout.WriteLine("no Chromium in ${browsers}: install Chromium with npx playwright install chromium")
  exit 1
}
$stdout.WriteLine("Chromium is in $(Join-Path $browsers $found.Name)")
