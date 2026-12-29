#!/usr/bin/env bash
# Runs the node tests for kit/bin/checks/check-skill.mjs (tests/doctor/check-skill.test.mjs).
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done   # see tests/lib/lib.sh
cd "$(dirname "$0")/../.." || exit 1
if command -v node >/dev/null 2>&1; then node --test tests/doctor/check-skill.test.mjs
else mise exec -- node --test tests/doctor/check-skill.test.mjs; fi
