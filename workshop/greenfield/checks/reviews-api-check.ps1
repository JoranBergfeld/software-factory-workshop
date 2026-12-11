#Requires -Version 7
# Checks the greenfield ticket (workshop/greenfield/seed/reviews-api.md) against the
# running Reviews API. Start eShop with `aspire start` first. The PowerShell version
# of reviews-api-check.sh, with the same lines and exit codes. It calls the service
# with curl, as the bash version does.
#
# Usage:
#   pwsh workshop/greenfield/checks/reviews-api-check.ps1
#
# Prints one line per acceptance criterion it can check by calling the service,
# PASS or FAIL. The ticket's first criterion, the resource in the Aspire dashboard,
# is checked by looking at the dashboard. Exits 0 when every line is PASS and 1
# otherwise. When /health does not answer 200 the check stops there.
#
# REVIEWS_API_URL changes the address of the Reviews API (default http://localhost:5250).

function New-LineWriter($stream) {
  $writer = [IO.StreamWriter]::new($stream, [Text.UTF8Encoding]::new($false))
  $writer.AutoFlush = $true
  $writer.NewLine = "`n"
  $writer
}
$stdout = New-LineWriter ([Console]::OpenStandardOutput())

$baseUrl = if ($env:REVIEWS_API_URL) { $env:REVIEWS_API_URL } else { 'http://localhost:5250' }
$body = (New-TemporaryFile).FullName
$script:failed = 0

# Call <method> <path> [<json>]: returns the status code and leaves the body in $body.
function Invoke-Call([string]$Method, [string]$Path, [string]$Json) {
  $arguments = @('--silent', '--max-time', '10', '--output', $body, '--write-out', '%{http_code}', '--request', $Method)
  if ($PSBoundParameters.ContainsKey('Json')) { $arguments += @('--header', 'Content-Type: application/json', '--data', $Json) }
  [IO.File]::WriteAllText($body, '')
  "$(& curl @arguments "$baseUrl$Path" 2> $null)"
}

function Get-Body {
  $text = [IO.File]::ReadAllText($body)
  if ($text.Length -gt 200) { $text.Substring(0, 200) } else { $text }
}

function Write-Result([string]$Result, [string]$Criterion, [string]$Detail) {
  if ($Result -eq 'pass') {
    $stdout.WriteLine("PASS $Criterion")
  } else {
    $stdout.WriteLine("FAIL ${Criterion}: $Detail")
    $script:failed = 1
  }
}

try {
  if (-not (Get-Command curl -CommandType Application, ExternalScript -ErrorAction SilentlyContinue)) {
    Write-Result fail "GET $baseUrl/health answers 200" 'curl is not on the PATH, and the check calls the service with it'
    exit 1
  }

  $code = Invoke-Call GET /health
  if ($code -ne '200') {
    $got = if ($code) { $code } else { 'no answer' }
    Write-Result fail "GET $baseUrl/health answers 200" "got $got. Is eShop running, and does the AppHost register reviews-api on port 5250?"
    exit 1
  }
  Write-Result pass "GET $baseUrl/health answers 200"

  # A text no earlier run has used, so the list line finds this run's review.
  $text = "Greenfield check $([DateTimeOffset]::UtcNow.ToUnixTimeSeconds())-$PID"
  $code = Invoke-Call POST /api/reviews "{`"productId`":1,`"rating`":5,`"text`":`"$text`"}"
  if ($code -eq '201' -and [IO.File]::ReadAllText($body) -match '"id" *:') {
    Write-Result pass "POST $baseUrl/api/reviews with a rating of 5 answers 201 with an id"
  } else {
    Write-Result fail "POST $baseUrl/api/reviews with a rating of 5 answers 201 with an id" "got ${code}: $(Get-Body)"
  }

  $code = Invoke-Call GET '/api/reviews?productId=1'
  if ($code -eq '200' -and [IO.File]::ReadAllText($body).Contains($text)) {
    Write-Result pass "GET $baseUrl/api/reviews?productId=1 lists the review just posted"
  } else {
    Write-Result fail "GET $baseUrl/api/reviews?productId=1 lists the review just posted" "got ${code}: $(Get-Body)"
  }

  $code = Invoke-Call POST /api/reviews '{"productId":1,"rating":9,"text":"Greenfield check, out of range"}'
  if ($code -eq '400') {
    Write-Result pass "POST $baseUrl/api/reviews with a rating of 9 answers 400"
  } else {
    Write-Result fail "POST $baseUrl/api/reviews with a rating of 9 answers 400" "got $code"
  }

  exit $script:failed
} finally {
  Remove-Item -LiteralPath $body -Force -ErrorAction SilentlyContinue
}
