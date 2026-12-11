#!/usr/bin/env bash
# Tests the dev container definition and the tools check of its image.
# Run from anywhere: bash workshop/preflight/tests/devcontainer-test.sh
# Prints one line per failure. Exits 0 when every test passes and 1 otherwise.
#
# The tests need no Docker. They read the definition files with jq, and they run
# .devcontainer/check-tools.sh with a stand-in for every tool first on the PATH.

set -u
cd "$(dirname "$0")/../../.." || exit 1

failures=0
fail() {
  echo "FAIL: $1"
  failures=$((failures + 1))
}

work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

# The tools check. A stand-in for every command in tools.txt prints a version.
stubs="$work/bin"
mkdir -p "$stubs"
tools=$(sed -e 's/#.*//' -e '/^[[:space:]]*$/d' .devcontainer/tools.txt | awk '{ print $1 }')
for tool in $tools; do
  printf '#!/usr/bin/env bash\necho "%s 1.0.0"\n' "$tool" > "$stubs/$tool"
done
chmod +x "$stubs"/*
browsers="$work/browsers"
mkdir -p "$browsers/chromium-1200"

run_check() {
  output=$(env PATH="$stubs:/usr/bin:/bin" PLAYWRIGHT_BROWSERS_PATH="$browsers" "$@" bash .devcontainer/check-tools.sh 2>&1)
  code=$?
}

# Every tool present: one line per tool and one for Chromium, exit code 0.
run_check
[ "$code" -eq 0 ] || fail "every tool present: exit code $code, expected 0, got: $output"
for tool in $tools; do
  echo "$output" | grep -q "^PASS $tool: " || fail "every tool present: no PASS line for $tool, got: $output"
done
echo "$output" | grep -q "^PASS chromium: " || fail "every tool present: no PASS line for chromium, got: $output"
for tool in dotnet aspire gh az diff-cover codeql node copilot playwright-mcp pwsh; do
  echo "$tools" | grep -q -x -F "$tool" || fail "tools.txt does not list $tool"
done

# A missing tool fails the check, and its line names the tool.
rm "$stubs/diff-cover"
run_check
[ "$code" -ne 0 ] || fail "diff-cover missing: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL diff-cover: " || fail "diff-cover missing: no FAIL line for diff-cover, got: $output"
printf '#!/usr/bin/env bash\necho "diff-cover 12.0.0"\n' > "$stubs/diff-cover"
chmod +x "$stubs/diff-cover"

# No Chromium in the browsers folder fails the check.
run_check PLAYWRIGHT_BROWSERS_PATH="$work/empty"
[ "$code" -ne 0 ] || fail "no Chromium: exit code 0, expected non-zero"
echo "$output" | grep -q "^FAIL chromium: " || fail "no Chromium: no FAIL line for chromium, got: $output"

# The image runs the PowerShell versions of the workshop scripts too: the Dockerfile
# installs PowerShell 7 at a fixed version.
grep -q -E '^ARG POWERSHELL_VERSION=7\.' .devcontainer/Dockerfile || fail ".devcontainer/Dockerfile pins no PowerShell 7 version"

# Every script in .devcontainer/ has a PowerShell version beside it, or workshop/MAINTAINERS.md
# lists it as one of the dev container's own build scripts, with the reason.
for script in .devcontainer/*.sh; do
  [ -f "${script%.sh}.ps1" ] && continue
  grep -q -E "^\| \`$script\` \| .+ \|$" workshop/MAINTAINERS.md ||
    fail "$script has no PowerShell version and workshop/MAINTAINERS.md does not list it as exempt"
done

if command -v jq > /dev/null; then
  definition=.devcontainer/devcontainer.json
  build_definition=.devcontainer/image/.devcontainer.json

  # Opening the repository pulls the published image and builds nothing.
  image=$(jq -r '.image // empty' "$definition")
  [ -n "$image" ] || fail "$definition names no image"
  jq -e 'has("build") | not' "$definition" > /dev/null || fail "$definition builds an image instead of pulling the published one"
  published=$(sed -n 's/^ *IMAGE: *//p' .github/workflows/preflight.yml)
  [ -n "$published" ] || fail "the preflight workflow sets no IMAGE"
  [ "${image%:*}" = "$published" ] || fail "$definition uses ${image%:*}, and the workflow publishes $published"

  # The workflow builds the image from the build definition, which uses the Dockerfile.
  grep -q -F "configFile: $build_definition" .github/workflows/preflight.yml ||
    fail "the preflight workflow does not build from $build_definition"
  [ "$(jq -r '.build.dockerfile' "$build_definition")" = ../Dockerfile ] ||
    fail "$build_definition does not build .devcontainer/Dockerfile"

  # Copilot CLI's sign-in lives in ~/.copilot, on a volume that outlives the container.
  jq -e '[.mounts[]? | select(test("type=volume") and test("target=/home/vscode/.copilot"))] | length == 1' "$definition" > /dev/null ||
    fail "$definition mounts no volume at /home/vscode/.copilot"

  # The eShop images are loaded into the container's Docker daemon when the container is
  # created, which a Codespaces prebuild also runs.
  jq -r '.onCreateCommand // empty' "$definition" | grep -q -F "load-eshop-images.sh" ||
    fail "$definition does not load the eShop images in onCreateCommand"

  # Codespaces picks a machine from the host requirements.
  [ "$(jq -r '.hostRequirements.cpus // empty' "$definition")" = 8 ] || fail "$definition does not ask for 8 CPUs"
fi

if [ "$failures" -gt 0 ]; then
  echo "$failures failed"
  exit 1
fi
echo "dev container tests passed"
