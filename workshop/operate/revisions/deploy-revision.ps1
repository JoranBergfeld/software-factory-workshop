#Requires -Version 7
# Deploys one of the checkpoint's revisions of the Ordering API's checkout handler.
# See workshop/operate/README.md.
#
#   pwsh workshop/operate/revisions/deploy-revision.ps1 <revision> [--timeout <seconds>]
#
# A revision is a file in this folder, such as checkout-2.js. The command copies it
# over app/js/checkout.js and runs the Deployment lab's deploy command, which expects
# the response of POST /api/orders/draft to name the revision: "revision":"<revision>".
# It prints what the deploy command prints and exits with its exit code: 0 when the
# revision is live. A revision this folder does not have exits 64 and changes nothing.
#
# SHOP_CHECKOUT_PATH, or ORDERING_HANDLER_PATH, overrides the file the revision is
# copied to. The tests use it.
#
# The PowerShell version of deploy-revision.sh: same arguments, output and exit codes.

$ErrorActionPreference = 'Stop'
[Console]::OutputEncoding = [Text.UTF8Encoding]::new($false)
$OutputEncoding = [Console]::OutputEncoding

# Prints a line with an LF ending, as the bash version does, on every host.
function Write-Line([string]$Text = '') { [Console]::Out.Write("$Text`n") }
function Write-ErrorLine([string]$Text = '') { [Console]::Error.Write("$Text`n") }

# Runs another workshop PowerShell script in its own pwsh, as the bash version runs `bash x.sh`.
# Without -Capture its output passes through. With -Capture it returns the output without the
# trailing newlines, as $(...) does. -Stdin gives the script that text on its standard input.
# $LASTEXITCODE is the script's exit code.
function Invoke-Workshop {
  param([string]$Path, [string[]]$Arguments = @(), [string]$Stdin, [switch]$Capture)
  $start = [Diagnostics.ProcessStartInfo]::new([Environment]::ProcessPath)
  foreach ($argument in @('-NoLogo', '-NoProfile', '-File', $Path) + $Arguments) { $start.ArgumentList.Add($argument) }
  $start.UseShellExecute = $false
  $start.RedirectStandardOutput = $Capture.IsPresent
  $start.RedirectStandardInput = $PSBoundParameters.ContainsKey('Stdin')
  if ($Capture) { $start.StandardOutputEncoding = [Text.UTF8Encoding]::new($false) }
  if ($start.RedirectStandardInput) { $start.StandardInputEncoding = [Text.UTF8Encoding]::new($false) }
  $process = [Diagnostics.Process]::Start($start)
  if ($start.RedirectStandardInput) { $process.StandardInput.Write($Stdin); $process.StandardInput.Close() }
  $output = if ($Capture) { $process.StandardOutput.ReadToEnd() }
  $process.WaitForExit()
  $global:LASTEXITCODE = $process.ExitCode
  if ($Capture) { $output.TrimEnd("`n") }
}

$here = $PSScriptRoot
$root = [IO.Path]::GetFullPath((Join-Path $here '../../..'))
$handler = if ($env:SHOP_CHECKOUT_PATH) { $env:SHOP_CHECKOUT_PATH } elseif ($env:ORDERING_HANDLER_PATH) { $env:ORDERING_HANDLER_PATH } else { Join-Path $root 'app/js/checkout.js' }

$revision = if ($args.Count -gt 0) { [string]$args[0] } else { '' }
$rest = @($args | Select-Object -Skip 1 | ForEach-Object { [string]$_ })
if ($revision -cnotmatch '^[a-z0-9-]+$') { $revision = '' }
if (-not $revision -or -not (Test-Path -PathType Leaf (Join-Path $here "$revision.js"))) {
  Write-ErrorLine 'usage: deploy-revision.ps1 <revision> [--timeout <seconds>]'
  $revisions = Get-ChildItem -File (Join-Path $here '*.js') | ForEach-Object { $_.BaseName } | Sort-Object -CaseSensitive
  Write-ErrorLine "the revisions are: $($revisions -join ' ')"
  exit 64
}

Copy-Item -Force (Join-Path $here "$revision.js") $handler
Write-Line "deploying $revision"
Invoke-Workshop (Join-Path $root workshop/deploy/deployment/samples/deploy-checkout.ps1) (@('--expect', "`"revision`":`"$revision`"") + $rest)
exit $LASTEXITCODE
