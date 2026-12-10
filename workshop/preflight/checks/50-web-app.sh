#!/usr/bin/env bash
# Running the AppHost serves the eShop web app.
# If the web app already answers, the check passes and leaves the AppHost running.
# Otherwise it starts the AppHost, asks again, and stops the AppHost.
#
# The first start in a new container restores eShop's NuGet packages and builds
# it, which takes minutes. PREFLIGHT_START_TIMEOUT and PREFLIGHT_WAIT_TIMEOUT
# change the two limits below. Both are in seconds.
url="http://localhost:5045/"
start_timeout=${PREFLIGHT_START_TIMEOUT:-1200}
wait_timeout=${PREFLIGHT_WAIT_TIMEOUT:-600}

answer() {
  curl --silent --output /dev/null --max-time 10 --write-out '%{http_code}' "$url"
}

if [ "$(answer)" = 200 ]; then
  echo "the web app answered 200 at $url (the AppHost was already running)"
  exit 0
fi

cd "$PREFLIGHT_REPO_ROOT" || exit 1
# The AppHost serves the web app on plain HTTP at port 5045 only when this is set.
export ESHOP_USE_HTTP_ENDPOINTS=1

timeout "$start_timeout" aspire start --non-interactive >&2
started=$?
if [ "$started" -ne 0 ]; then
  aspire stop --non-interactive >&2
  echo "the AppHost did not start: aspire start exited $started (124 means it ran longer than $start_timeout s)"
  exit 1
fi

# aspire wait returns when the web app is healthy, when it failed to start, or
# after the limit. The answer to the request below decides the check.
aspire wait webapp --timeout "$wait_timeout" --non-interactive >&2
status=$(answer)
aspire stop --non-interactive >&2

if [ "$status" != 200 ]; then
  echo "the web app did not answer 200 at $url after the AppHost started (got $status, waited at most $wait_timeout s)"
  exit 1
fi
echo "the web app answered 200 at $url"
