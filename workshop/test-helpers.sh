#!/usr/bin/env bash
# Shared by the tests under workshop/. Source it from a test:
#   . "$(git rev-parse --show-toplevel)/workshop/test-helpers.sh"
#
# ws_run runs a workshop script in the shell the test run asks for. Give it the
# path of the bash version; with WORKSHOP_SHELL=pwsh it runs the .ps1 beside it
# with PowerShell 7 instead, with the same arguments. Its output and exit code
# are the script's.
#   ws_run workshop/tracker/tracker.sh list
#
# ws_shim makes the stand-ins in a folder callable from PowerShell. pwsh on
# Windows does not run an extensionless bash script, so for each stand-in
# without an extension it writes <name>.ps1 beside it, which runs the stand-in
# with bash and passes on its arguments, stdin and exit code. Call it after the
# stand-ins are in the folder; the bash run is unchanged.
#   ws_shim "$work/bin"

ws_shell() { printf '%s\n' "${WORKSHOP_SHELL:-bash}"; }

ws_run() {
  local script=$1
  shift
  case "${WORKSHOP_SHELL:-bash}" in
    bash) bash "$script" "$@" ;;
    pwsh) pwsh -NoLogo -NoProfile -ExecutionPolicy Bypass -File "${script%.sh}.ps1" "$@" ;;
    *) echo "ws_run: WORKSHOP_SHELL must be bash or pwsh, not ${WORKSHOP_SHELL}" >&2; return 64 ;;
  esac
}

ws_shim() {
  local dir=$1 file name bash_path
  bash_path=$(command -v bash)
  command -v cygpath > /dev/null 2>&1 && bash_path=$(cygpath -m "$bash_path")
  for file in "$dir"/*; do
    [ -f "$file" ] || continue
    name=${file##*/}
    case "$name" in *.*) continue ;; esac
    cat > "$file.ps1" <<SHIM
# Runs the bash stand-in $name from PowerShell. Written by ws_shim in workshop/test-helpers.sh.
\$stand_in = (Join-Path \$PSScriptRoot '$name') -replace '\\\\', '/'
if (\$MyInvocation.ExpectingInput) { \$input | & '$bash_path' \$stand_in @args } else { & '$bash_path' \$stand_in @args }
exit \$LASTEXITCODE
SHIM
  done
}
