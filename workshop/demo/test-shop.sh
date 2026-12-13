#!/usr/bin/env bash
set -e
npm ci --ignore-scripts --no-audit
npm test
CI=1 npx playwright test --reporter=line --retries=0
