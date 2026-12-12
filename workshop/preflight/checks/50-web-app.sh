#!/usr/bin/env bash
# The shop answers on port 5045.
# If it already answers, the check passes and leaves it running.
# Otherwise it starts app/serve.mjs, asks again, and stops the process it started.
#
# A command named shop-serve on the PATH replaces the server. The tests use it.
# PREFLIGHT_WAIT_TIMEOUT is how long to wait for the first 200, in seconds.
url="http://localhost:5045/"
wait_timeout=${PREFLIGHT_WAIT_TIMEOUT:-30}

answer() {
  curl --silent --output /dev/null --max-time 10 --write-out '%{http_code}' "$url" || true
}

if [ "$(answer)" = 200 ]; then
  echo "the shop answered 200 at $url (it was already running)"
  exit 0
fi

if command -v shop-serve > /dev/null 2>&1; then
  if ! shop-serve start; then
    echo "the shop did not start: shop-serve start failed"
    exit 1
  fi
  shop-serve wait >&2 || true
  status=$(answer)
  shop-serve stop
else
  if ! command -v node > /dev/null 2>&1; then
    echo "the shop did not start: node is not on the PATH"
    exit 1
  fi
  node "$PREFLIGHT_REPO_ROOT/app/serve.mjs" >&2 &
  pid=$!
  deadline=$((SECONDS + wait_timeout))
  status=$(answer)
  while [ "$status" != 200 ] && [ "$SECONDS" -lt "$deadline" ]; do
    sleep 1
    status=$(answer)
  done
  kill "$pid" 2> /dev/null || true
  wait "$pid" 2> /dev/null || true
fi

if [ "$status" != 200 ]; then
  echo "the shop did not answer 200 at $url (got ${status:-nothing})"
  exit 1
fi
echo "the shop answered 200 at $url"
