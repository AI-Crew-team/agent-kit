#!/usr/bin/env bash
# kit/templates/project/lint/literals/: the no-literal-values rule a project copies with its plugin.js. The lint/ folder is
# copied into a throwaway project (as a project does) and the rule runs there for real under ESLint, over every case in
# tests/fixtures/lint-checks/literal-cases.json (the TypeScript cases need oxlint: literal-rule-oxlint.test.sh).
source "$(dirname "$0")/../lib/lib.sh"
readonly SEARCH_DEPTH=7
fx="$src/tests/fixtures/lint-checks"
eslint_root="$(mise -C "$src" where npm:eslint)" || { echo "  eslint is not available (mise install)"; exit 1; }
node_bin="$(mise exec -C "$src" -- which node)" || { echo "  node is not available"; exit 1; }
api="$(find -L "$eslint_root" -maxdepth "$SEARCH_DEPTH" -type f -path "*/node_modules/eslint/lib/api.js" 2>/dev/null | head -n 1)"
[ -n "$api" ] || { echo "  no eslint package under $eslint_root"; exit 1; }
eslint_dir="$(dirname "$(dirname "$api")")"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
[ -d "$src/kit/templates/project/lint/literals" ] || { echo "  kit/templates/project/lint/literals/ does not exist"; exit 1; }
cp -R "$src/kit/templates/project/lint" "$tmp/lint"
echo '{"type":"module"}' >"$tmp/package.json"
"$node_bin" "$fx/eslint-runner.mjs" "$eslint_dir" "$tmp/lint/literals/plugin.js" "$fx/literal-cases.json"
check "rule cases under ESLint" 0 $?
exit $((fails > 0))
