#!/usr/bin/env bash
# The Aspire CLI is installed.
if ! version=$(aspire --version 2> /dev/null | head -n 1) || [ -z "$version" ]; then
  echo "the Aspire CLI is not on the PATH, or aspire --version failed"
  exit 1
fi
echo "Aspire CLI $version"
