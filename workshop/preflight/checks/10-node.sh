#!/usr/bin/env bash
# Node.js 20 or newer is installed. The logic tests and the static server use it.
# Opening index.html in a browser does not.
version=$(node --version 2>&1 | head -n 1) || version=""
case "$version" in
  v2[0-9].*)
    echo "Node.js $version"
    ;;
  *)
    echo "Node.js 20 or newer is required. node --version said: ${version:-nothing}"
    exit 1
    ;;
esac
