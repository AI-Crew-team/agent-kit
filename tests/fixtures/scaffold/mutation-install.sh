#!/bin/sh
# Fixture for a stack row's mutation_install (tests/scaffold/scaffold.test.sh): what installing a mutation tool does. It appends one
# line to FIXTURE_LOG and writes mutation-tool.lock in the folder it runs in (a real install changes the project's manifest).
#   mutation-install.sh [MARKER]   with MARKER: the first run fails and creates MARKER; later runs pass.
[ -z "${FIXTURE_LOG:-}" ] || echo mutation-install >>"$FIXTURE_LOG"
if [ -n "${1:-}" ] && [ ! -e "$1" ]; then touch "$1"; echo "mutation install: no network" >&2; exit 1; fi
echo fixture-mutator >mutation-tool.lock
