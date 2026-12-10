#!/usr/bin/env bash
# A .NET 11 SDK is installed and satisfies eShop's global.json.
# dotnet reads global.json from the folder it runs in and fails when no installed SDK matches.
cd "$PREFLIGHT_REPO_ROOT" || exit 1
version=$(dotnet --version 2>&1 | head -n 1)
case "$version" in
  11.*) echo ".NET SDK $version" ;;
  *)
    echo "no .NET 11 SDK that satisfies global.json. dotnet --version said: ${version:-nothing}"
    exit 1
    ;;
esac
