#!/usr/bin/env bash
# The tests check. The checks runner runs it in a checkout of the candidate's revision.
# It passes when the tests pass.
#
# The checkpoint runs the Catalog functional tests, the tests of the service the seeded
# changes touch. They start PostgreSQL in a container, so Docker has to be running.
# REVIEW_TESTS_COMMAND replaces the command, for another service or for the tests of
# this checkpoint.

set -u
command=${REVIEW_TESTS_COMMAND:-dotnet test --project tests/Catalog.FunctionalTests/Catalog.FunctionalTests.csproj}
echo "running: $command"
$command
