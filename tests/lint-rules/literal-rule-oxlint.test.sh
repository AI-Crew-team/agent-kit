#!/usr/bin/env bash
# The same rule cases, TypeScript ones included, under oxlint, which loads the plugin through jsPlugins.
# The kit ships no oxlint: AGENT_KIT_TEST_NODE_MODULES names a node_modules folder that holds it; without it this suite
# is incomplete.
source "$(dirname "$0")/../lib/lib.sh"
fx="$src/tests/fixtures/lint-checks"
oxlint="${AGENT_KIT_TEST_NODE_MODULES:-}/.bin/oxlint"
if [ -z "${AGENT_KIT_TEST_NODE_MODULES:-}" ] || [ ! -x "$oxlint" ]; then
  incomplete "no oxlint; set AGENT_KIT_TEST_NODE_MODULES to a node_modules folder that holds it"
  end_suite 0
fi
node_bin="$(mise exec -C "$src" -- which node)" || { echo "  node is not available"; exit 1; }
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
[ -d "$src/kit/templates/project/lint/literals" ] || { echo "  kit/templates/project/lint/literals/ does not exist"; exit 1; }
cp -R "$src/kit/templates/project/lint" "$tmp/lint"
echo '{"type":"module"}' >"$tmp/package.json"
PATH="$(dirname "$node_bin"):$PATH" "$node_bin" "$fx/oxlint-runner.mjs" "$oxlint" "$tmp/lint/literals/plugin.js" \
  "$fx/literal-cases.json" "$tmp/work"
check "rule cases under oxlint" 0 $?
end_suite "$fails"
