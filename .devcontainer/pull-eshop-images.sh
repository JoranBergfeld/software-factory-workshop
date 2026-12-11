#!/usr/bin/env bash
# Pulls the images in eshop-images.txt into the Docker daemon of the dev container.
# Runs once when the container is created. Run it again by hand if preflight
# reports a missing image: bash .devcontainer/pull-eshop-images.sh
# Exits 0 when every image is present afterwards and 1 otherwise.

set -u
cd "$(dirname "$0")" || exit 1

# The daemon starts with the container and can take a few seconds to answer.
for _ in $(seq 1 30); do
  docker info > /dev/null 2>&1 && break
  sleep 2
done
if ! docker info > /dev/null 2>&1; then
  echo "The Docker daemon in the container does not answer."
  exit 1
fi

failed=0
while read -r image; do
  case "$image" in '' | '#'*) continue ;; esac
  if docker pull --quiet "$image"; then
    echo "pulled $image"
  else
    echo "could not pull $image"
    failed=1
  fi
done < eshop-images.txt
exit "$failed"
