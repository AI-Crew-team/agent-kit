#!/bin/sh
# Fixture stack check that always fails.
[ -z "${FIXTURE_LOG:-}" ] || echo check >>"$FIXTURE_LOG"
echo "FIXTURE-CHECK-FAILED: lint found 3 problems" >&2
exit 1
