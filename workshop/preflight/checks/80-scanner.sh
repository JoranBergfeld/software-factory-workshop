#!/usr/bin/env bash
# The hosted review lane: the CodeQL CLI is installed with its query pack for C#, so a
# scan needs no download. Skips when the hosted-review lane is off in workshop/config.yml.
if ! bash "$PREFLIGHT_REPO_ROOT/workshop/preflight/lane-on.sh" hosted-review; then
  echo "the hosted-review lane is off in workshop/config.yml"
  exit 77
fi
if ! version=$(codeql version --format=terse) || [ -z "$version" ]; then
  echo "the CodeQL CLI is not on the PATH, or codeql version failed"
  exit 1
fi
if ! codeql resolve qlpacks | grep -q '^codeql/csharp-queries '; then
  echo "CodeQL $version has no codeql/csharp-queries pack: rebuild the container from the published image"
  exit 1
fi
echo "CodeQL $version has the codeql/csharp-queries pack"
