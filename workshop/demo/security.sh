#!/usr/bin/env bash
# Local replay only. The recorded review applies to exactly this patch.
set -eu
git diff --no-color "$CANDIDATE_BASE" HEAD | diff -u workshop/demo/tests/recorded/price.patch -
node --input-type=module <<'JS'
import './app/js/catalog.js';
import assert from 'node:assert/strict';
assert.equal(Shop.searchHeading('<b>'), 'Results for &lt;b&gt;');
JS
