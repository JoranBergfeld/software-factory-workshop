#!/usr/bin/env bash
# The hosted tracker chosen in workshop setup answers: its token lists one ticket.
# Skips for the Markdown tracker, which needs no token. Reads workshop/config.yml, or
# the file WORKSHOP_CONFIG names, and asks the tracker through tracker.sh probe.
config=${WORKSHOP_CONFIG:-$PREFLIGHT_REPO_ROOT/workshop/config.yml}
. "$PREFLIGHT_REPO_ROOT/workshop/setup/config.sh"
tracker=$(ws_config_setting "$config" tracker)
if [ "${tracker:-markdown}" = markdown ]; then
  echo "the Markdown tracker needs no token"
  exit 77
fi
if item=$(bash "$PREFLIGHT_REPO_ROOT/workshop/tracker/tracker.sh" probe 2> "${TMPDIR:-/tmp}/preflight-tracker.$$"); then
  rm -f "${TMPDIR:-/tmp}/preflight-tracker.$$"
  echo "the $tracker token lists ticket $item"
  exit 0
fi
cat "${TMPDIR:-/tmp}/preflight-tracker.$$" >&2
tail -n 1 "${TMPDIR:-/tmp}/preflight-tracker.$$" | sed 's/^tracker: //'
rm -f "${TMPDIR:-/tmp}/preflight-tracker.$$"
exit 1
