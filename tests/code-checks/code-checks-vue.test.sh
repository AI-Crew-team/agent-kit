#!/usr/bin/env bash
# code-checks.mjs vue-template: every .vue file through vue/template-check.mjs, with its own baseline and exclusions. The
# cannot-run case is tested everywhere; the rest needs a Vue compiler from AGENT_KIT_TEST_NODE_MODULES.
# reads: kit/templates/project/lint
# shellcheck source=lib/code-checks.sh
source "$(dirname "$0")/lib/code-checks.sh"
readonly BAD='<template><p v-if="a &amp;&amp; b" /></template>'
readonly WORSE='<template><p v-if="c || d" /></template>'
readonly ANY_RULE='[a-z-]+'

new_repo bare
put src/A.vue "$BAD"
stage
run_check vue-template; broken "no compiler" compiler
run_check vue-template --update-baseline; broken "no compiler, update" compiler
[ ! -e "$R/$VUE_BASELINE" ] || fail "no compiler: wrote a baseline"

modules="${AGENT_KIT_TEST_NODE_MODULES:-}"
if [ -z "$modules" ] || [ ! -d "$modules/vue" ]; then
  echo "SKIP: no Vue compiler; set AGENT_KIT_TEST_NODE_MODULES to a node_modules folder that holds vue"
  exit $((fails > 0))
fi

new_repo vue
mkdir -p "$R/node_modules"; ln -s "$modules/vue" "$R/node_modules/vue"
put .gitignore 'node_modules'
put src/A.vue "$BAD"
put gen/G.vue "$BAD"
put src/code.py 'send("not this check")'
settings '{"code_checks":{"vue_template":{"exclude":["gen/**"]}}}'
stage
run_check vue-template
exits "a finding" "$EXIT_FINDINGS"
finds "the condition" "src/A.vue:1" "$ANY_RULE"
total "only .vue files that are not excluded" 1
run_check vue-template --update-baseline
exits "adoption" "$EXIT_CLEAN"
[ -f "$R/$VUE_BASELINE" ] || fail "no $VUE_BASELINE"
[ ! -e "$R/$LITERALS_BASELINE" ] || fail "vue-template wrote the literals baseline"
run_check vue-template; clean "baselined"
git -C "$R" mv src/A.vue src/Moved.vue
run_check vue-template; clean "a moved file"
put src/B.vue "$WORSE"
run_check vue-template
finds "a new condition" "src/B.vue:1" "$ANY_RULE"
no_path "not the baselined one" src/Moved.vue
rm -f "${R:?}/src/B.vue"
git -C "$R" rm -qf src/Moved.vue
run_check vue-template
says "a fixed case is stale" stale-baseline --update-baseline

put src/K.vue '<template><p>{{ tr("menu title") }}</p></template>'
run_check vue-template --list
contains "an unknown function is no key function" "menu title" "$out"
settings '{"code_checks":{"vue_template":{"exclude":["gen/**"],"keyFunctions":["tr"]}}}'
run_check vue-template --list
lacks "keyFunctions reach the template check" "menu title" "$out"

put src/X.vue '<template><p>'
run_check vue-template; broken "a file that does not parse" X.vue

# the same folders as the literals check: tracked is read, untracked output and dependencies are named
new_repo vue-output
mkdir -p "$R/node_modules"; ln -s "$modules/vue" "$R/node_modules/vue"
put .gitignore 'node_modules'
put build/A.vue "$BAD"
put dist/D.vue "$BAD"
stage
put coverage/C.vue "$BAD"
put coverage/c.py 'send("not this check")'
run_check vue-template
finds "tracked in build/" "build/A.vue:1" "$ANY_RULE"
finds "tracked in dist/" "dist/D.vue:1" "$ANY_RULE"
no_path "untracked output" coverage/C.vue
contains "the output names what it skipped" "1 file(s) that git does not track in coverage" "$out"

# a formatter changes no key: the quoting of a string, also inside a condition
new_repo vue-keys
mkdir -p "$R/node_modules"; ln -s "$modules/vue" "$R/node_modules/vue"
put .gitignore 'node_modules'
put src/A.vue '<template>' "<p v-if=\"a === 'x'\" :id=\"'open'\">{{ 'Sample text' }}</p>" '</template>'
stage
run_check vue-template --update-baseline; exits "keys: adoption" "$EXIT_CLEAN"
put src/A.vue '<template>' "<p v-if='a === \"x\"' :id='\"open\"'>{{ \"Sample text\" }}</p>" '</template>'
run_check vue-template; clean "single to double quotes"
put src/A.vue '<template>' '<p v-if="a === `x`" :id="`open`">{{ `Sample text` }}</p>' '</template>'
run_check vue-template; clean "quotes to a template without placeholders"
exit $((fails > 0))
