#!/usr/bin/env bash
# check-structure.sh [DIR] [OPTION...]: the folder structure check, for people, hooks and CI. Copy the whole folder
# into the project. Arguments and exit code are those of check-structure.mjs beside it: 0 nothing new, 1 findings,
# 2 the check could not run. It never passes without Node.
set -euo pipefail

readonly EXIT_BROKEN=2
readonly PROGRAM=check-structure.mjs

here="."
case "${BASH_SOURCE[0]}" in */*) here="${BASH_SOURCE[0]%/*}" ;; esac
if ! command -v node >/dev/null 2>&1; then
  echo "check-structure: Node.js (node) is not on PATH, so the structure was not checked. Install Node, or put it on PATH." >&2
  exit "$EXIT_BROKEN"
fi
exec node "$here/$PROGRAM" "$@"
