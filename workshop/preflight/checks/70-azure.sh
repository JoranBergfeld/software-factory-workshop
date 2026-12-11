#!/usr/bin/env bash
# The Azure lane: az account show succeeds, which means the Azure CLI is signed in.
# Skips when the azure lane is off in workshop/config.yml.
if ! bash "$PREFLIGHT_REPO_ROOT/workshop/preflight/lane-on.sh" azure; then
  echo "the azure lane is off in workshop/config.yml"
  exit 77
fi
if ! subscription=$(az account show --query name --output tsv); then
  echo "az account show failed: sign in with az login --use-device-code"
  exit 1
fi
echo "the Azure CLI is signed in to $subscription"
