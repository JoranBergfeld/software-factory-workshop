#!/usr/bin/env bash
# The Docker daemon of the dev container answers.
if ! docker info > /dev/null 2>&1; then
  echo "the Docker daemon in the container does not answer (docker info failed)"
  exit 1
fi
echo "the Docker daemon answers"
