#!/usr/bin/env bash
# changelog: By hand: run the new code checks in a project
# Applies to a project with a package.json, an oxlint or ESLint config, or a Python project file, at the root or up to two
# folders down. The kit's own repo does not apply.
set -uo pipefail
source "$(dirname "$0")/lib/code-check-wired.sh"
readonly APPLIES='^([^/]+/){0,2}(package\.json|\.oxlintrc\.jsonc?|oxlint\.config\.ts|eslint\.config\.[cm]?[jt]s|\.eslintrc(\.[a-z]+)?|pyproject\.toml|requirements[^/]*\.txt|setup\.py)$'
report "$1" literals "$APPLIES" "hard-coded values"
