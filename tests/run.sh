#!/usr/bin/env bash
# Runs the regression suite. Plain shell, no framework, no network, no agents:
# adapters are exercised through stub binaries.
set -u
cd "$(dirname "$0")" || exit 1

# The suite never inherits the caller's terminal. G3 refuses a non-TTY stdin
# (`[ -t 0 ]` in gates/g3-human.sh) and several tests assert exactly that
# refusal; run from a developer's terminal instead of CI, those same tests
# reach G3's pager and block on `read` — the suite hangs rather than fails,
# which reads as a broken machine rather than a broken test. Set here, not in
# helpers.sh's `run`, so a test that pipes its own answer to a prompt
# (`printf 'y\n' | run plumb adopt y`) still overrides it.
exec < /dev/null
source ./helpers.sh
source "$PLUMB_HOME/lib/common.sh"

# absolute paths: individual tests cd into their own scratch repos
source "$PROOT/tests/test-gates.sh"
source "$PROOT/tests/test-cli.sh"
source "$PROOT/tests/test-adapters.sh"

report
