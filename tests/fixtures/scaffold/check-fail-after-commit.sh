#!/bin/sh
# Fixture stack check that passes while the repository has no commit and fails once it has one: the stack-check step
# passes and the check-commit step (which runs after the first commit) fails.
[ -z "${FIXTURE_LOG:-}" ] || echo check >>"$FIXTURE_LOG"
if git rev-parse -q --verify HEAD >/dev/null 2>&1; then echo "FIXTURE-CHECK-FAILED: a commit exists" >&2; exit 1; fi
exec sh test/app.test.sh
