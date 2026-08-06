#!/usr/bin/env bash
# Runs the regression suite. Plain shell, no framework, no network, no agents:
# adapters are exercised through stub binaries.
set -u
cd "$(dirname "$0")" || exit 1
source ./helpers.sh
source "$PLUMB_HOME/lib/common.sh"

# absolute paths: individual tests cd into their own scratch repos
source "$PROOT/tests/test-gates.sh"
source "$PROOT/tests/test-cli.sh"
source "$PROOT/tests/test-adapters.sh"

report
