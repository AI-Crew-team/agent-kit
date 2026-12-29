#!/bin/sh
# Refuses a push of commits whose messages are not Conventional Commits 1.0.0: the commit-msg hook can be skipped with
# --no-verify, this catches what it missed. Only commits after this repo took up the rule are checked.
readonly ADOPTED=2026-12-17T12:30:00Z
readonly BASE=origin/main
top="$(git rev-parse --show-toplevel)"
git rev-parse -q --verify "$BASE^{commit}" >/dev/null 2>&1 || exit 0
exec bash "$top/kit/templates/project/check-commits.sh" --base "$BASE" --since "$ADOPTED"
