#!/usr/bin/env bash
# Shared by the tests under workshop/. Source it from a test:
#   . "$(git rev-parse --show-toplevel)/workshop/test-helpers.sh"
#
# ws_run runs a workshop script in the shell the test run asks for. Give it the
# path of the bash version; with WORKSHOP_SHELL=pwsh it runs the .ps1 beside it
# with PowerShell 7 instead, with the same arguments. Its output and exit code
# are the script's.
#   ws_run workshop/tracker/tracker.sh list

ws_shell() { printf '%s\n' "${WORKSHOP_SHELL:-bash}"; }

ws_run() {
  local script=$1
  shift
  case "${WORKSHOP_SHELL:-bash}" in
    bash) bash "$script" "$@" ;;
    pwsh) pwsh -NoLogo -NoProfile -File "${script%.sh}.ps1" "$@" ;;
    *) echo "ws_run: WORKSHOP_SHELL must be bash or pwsh, not ${WORKSHOP_SHELL}" >&2; return 64 ;;
  esac
}
