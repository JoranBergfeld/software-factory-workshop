#!/usr/bin/env bash
# Loads the images in eshop-images.txt into the Docker daemon of the dev container.
# The published image carries each of them as an archive in /opt/eshop-images, so
# loading needs no network. An image without an archive, such as one added to the
# list after the image was built, is pulled instead.
#
# Runs once when the container is created (onCreateCommand), which a Codespaces
# prebuild runs too. Run it again by hand if preflight reports a missing image:
#   bash .devcontainer/load-eshop-images.sh
# Exits 0 when every image is present afterwards and 1 otherwise.
# ESHOP_IMAGE_ARCHIVES names another folder of archives.

set -u
cd "$(dirname "$0")" || exit 1
archives=${ESHOP_IMAGE_ARCHIVES:-/opt/eshop-images}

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
  # The Dockerfile names each archive after its image, with / and : replaced by _.
  archive="$archives/$(printf '%s' "$image" | tr '/:' '__').tar"
  if docker image inspect "$image" > /dev/null 2>&1; then
    echo "present $image"
  elif [ -f "$archive" ] && docker load --quiet --input "$archive" > /dev/null; then
    echo "loaded $image from $archive"
  elif docker pull --quiet "$image" > /dev/null; then
    echo "pulled $image"
  else
    echo "could not load or pull $image"
    failed=1
  fi
done < eshop-images.txt
exit "$failed"
