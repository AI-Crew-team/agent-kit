# shellcheck shell=bash disable=SC2154  # src comes from tests/lib/lib.sh
# The linter and the Vue compiler a scaffolded project's code checks need, faked: a stub generator installs neither.
export PATH="$src/tests/fixtures/scaffold/tools:$PATH"
export NODE_PATH="$src/tests/fixtures/scaffold/tools/modules"
