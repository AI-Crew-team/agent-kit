#!/bin/sh
# Fixture generator for tests/scaffold/scaffold.test.sh: what a stack's generator does. It writes a small app and one test in the
# folder it is run in, asks no questions, and makes no .git, .gitignore or README.md (gen-extras.sh adds those).
# Its package.json names vue, so that exactly one structure profile fits the tree.
#   FIXTURE_LOG   when set, one line `gen` is appended to it per run (the test counts the runs).
#   GEN_FAIL      when set, the generator writes the app's source and then fails (a generator that fails halfway).
[ -z "${FIXTURE_LOG:-}" ] || echo gen >>"$FIXTURE_LOG"
mkdir -p src test
printf 'echo hello\n' >src/app.sh
[ -z "${GEN_FAIL:-}" ] || { echo "generator: out of disk space" >&2; exit 1; }
cat >test/app.test.sh <<'T'
out="$(sh src/app.sh)"
[ "$out" = hello ] || { echo "app prints '$out', not hello" >&2; exit 1; }
T
printf '{"name":"fixture-app","private":true,"dependencies":{"vue":"^3.5.0"}}\n' >package.json
