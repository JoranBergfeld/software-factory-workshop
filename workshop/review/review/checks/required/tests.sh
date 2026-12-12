#!/usr/bin/env bash
# The tests check. The checks runner runs it in a checkout of the candidate's revision.
# It passes when the tests pass.
#
# The checkpoint runs the shop's logic tests with node --test. They need no build.
# REVIEW_TESTS_COMMAND replaces the command. tests.ps1 is the PowerShell version.

set -u
command=${REVIEW_TESTS_COMMAND:-node --test app/js/catalog.test.js app/js/basket.test.js app/js/checkout.test.js app/js/orders.test.js}
echo "running: $command"
tool=${command%% *}
command -v "$tool" > /dev/null || { echo "The tests check needs $tool, and $tool is not installed or not on the PATH."; exit 127; }
$command
