#!/usr/bin/env bash
# changelog: By hand: run the new code checks in a project
# Applies to a project with a .vue file. The kit's own repo does not apply.
set -uo pipefail
source "$(dirname "$0")/lib/code-check-wired.sh"
readonly APPLIES='\.vue$'
report "$1" vue-template "$APPLIES" "logic and text written in Vue templates"
