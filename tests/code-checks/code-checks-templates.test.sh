#!/usr/bin/env bash
# The code the kit copies into a project passes the kit's own checks: kit/templates/analytics/web, with no baseline. Needs
# oxlint and vue from AGENT_KIT_TEST_NODE_MODULES.
# reads: kit/templates/project/lint kit/templates/analytics/web
# shellcheck source=../results/incomplete.sh
source "$(dirname "$0")/../results/incomplete.sh"
modules="${AGENT_KIT_TEST_NODE_MODULES:-}"
if [ -z "$modules" ] || [ ! -x "$modules/.bin/oxlint" ] || [ ! -d "$modules/vue" ]; then
  incomplete "no oxlint and vue; set AGENT_KIT_TEST_NODE_MODULES to a node_modules folder that holds them"
  end_suite 0
fi
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/lib/code-checks.sh"

new_repo analytics
cp -R "$src/kit/templates/analytics/web/." "$R/"
put package.json '{"type":"module"}'
put .gitignore 'node_modules'
put node_modules/.bin/oxlint '#!/bin/sh' "exec \"$modules/.bin/oxlint\" \"\$@\""
chmod +x "$R/node_modules/.bin/oxlint"
ln -s "$modules/vue" "$R/node_modules/vue"
stage
for name in literals vue-template; do
  run_check "$name"
  clean "the analytics template passes $name"
done
end_suite "$fails"
