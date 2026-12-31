#!/usr/bin/env bash
# code-checks.mjs literals under a real oxlint: TypeScript and Vue scripts, the project's ignorePatterns, nothing edited or
# left behind. The kit ships no oxlint: AGENT_KIT_TEST_NODE_MODULES names a node_modules folder that holds it. oxlint
# cannot be told to ignore disable comments, so that case is tested under ESLint only.
# reads: kit/templates/project/lint
# shellcheck source=../results/incomplete.sh
source "$(dirname "$0")/../results/incomplete.sh"
oxlint="${AGENT_KIT_TEST_NODE_MODULES:-}/.bin/oxlint"
if [ -z "${AGENT_KIT_TEST_NODE_MODULES:-}" ] || [ ! -x "$oxlint" ]; then
  incomplete "no oxlint; set AGENT_KIT_TEST_NODE_MODULES to a node_modules folder that holds it"
  end_suite 0
fi
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/lib/code-checks.sh"
readonly TWO=2 THREE=3 MAGIC=42

new_repo oxlint
put package.json '{"type":"module"}'
put .oxlintrc.json '{"ignorePatterns":["generated/**"],"rules":{"no-unused-vars":"error"}}'
put .gitignore 'node_modules/'
put node_modules/.bin/oxlint '#!/bin/sh' "echo used >>\"$tmp/used\"" "exec \"$oxlint\" \"\$@\""
chmod +x "$R/node_modules/.bin/oxlint"
put a.ts 'const unused: "kind" = "open";' '// a comment line' "export const b: number = $MAGIC;"
put c.vue '<script setup lang="ts">' 'const label = show("Sample data reset");' '</script>' '<template><p>{{ label }}</p></template>'
put generated/x.ts 'export const x = "generated";'
stage
listing() { (cd "$R" && find . -path ./.git -prune -o -print | LC_ALL=C sort; git status --porcelain --ignored; cat .oxlintrc.json); }
before="$(listing)"
run
exits "findings" "$EXIT_FINDINGS"
finds "a TypeScript value, not its type" "a.ts:1"
finds "a Vue script" "c.vue:$TWO"
finds "a number" "a.ts:$THREE"
no_path "ignorePatterns are kept" generated/x.ts
contains "the output names what the config ignores" "1 file(s) ignored by the linter config were not checked: generated/x.ts" "$out"
total "only this rule's findings" "$THREE"
[ -s "$tmp/used" ] || fail "node_modules/.bin/oxlint was not used"
is "the repository is as before" "$before" "$(listing)"
is "no temporary files" "" "$(ls -A "$tmp/tmpdir")"
run --update-baseline
run; clean "baselined"

put broken.ts 'export const = ;'
run; broken "a file that does not parse" broken.ts
rm -f "${R:?}/broken.ts"
put .oxlintrc.json '{"rules":'
run; broken "a config oxlint cannot read"
end_suite "$fails"
