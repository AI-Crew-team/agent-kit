#!/bin/sh
# Fixture stack check: runs the app's one test. FIXTURE_LOG, when set, gets one line `check` per run.
[ -z "${FIXTURE_LOG:-}" ] || echo check >>"$FIXTURE_LOG"
exec sh test/app.test.sh
