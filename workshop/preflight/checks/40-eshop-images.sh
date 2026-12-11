#!/usr/bin/env bash
# Every image the eShop AppHost needs is in the Docker daemon of the dev container.
count=0
missing=""
while read -r image; do
  case "$image" in '' | '#'*) continue ;; esac
  count=$((count + 1))
  docker image inspect "$image" > /dev/null 2>&1 || missing="$missing $image"
done < "$PREFLIGHT_REPO_ROOT/.devcontainer/eshop-images.txt"

if [ -n "$missing" ]; then
  echo "missing from the container's Docker daemon:$missing. Load them with: bash .devcontainer/load-eshop-images.sh"
  exit 1
fi
echo "all $count eShop images are in the container's Docker daemon"
