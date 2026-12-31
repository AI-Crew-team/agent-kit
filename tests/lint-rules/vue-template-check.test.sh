#!/usr/bin/env bash
# kit/templates/project/lint/vue/template-check.mjs: logic, text and values in Vue templates, run for real from a copy of
# the lint/ folder. The "cannot run" exit is tested everywhere; the rest needs a Vue compiler, which the kit does not ship:
# AGENT_KIT_TEST_NODE_MODULES names a node_modules folder that holds `vue`. Without it the suite is incomplete.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_CLEAN=0 EXIT_FINDINGS=1 EXIT_CANNOT=2
readonly ONE=1 TWO=2 THREE=3
readonly COMPARED=5000
readonly BAD_COND='<template><p v-if="a &amp;&amp; b" /></template>'
readonly GOOD='<template><p v-if="ready">{{ name }}</p></template>'
fx="$src/tests/fixtures/lint-checks"
node_bin="$(mise exec -C "$src" -- which node)" || { echo "  node is not available"; exit 1; }
unset NODE_PATH
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
tool="$tmp/lint/vue/template-check.mjs"
[ -f "$src/kit/templates/project/lint/vue/template-check.mjs" ] || { echo "  kit/templates/project/lint/vue/template-check.mjs does not exist"; exit 1; }
cp -R "$src/kit/templates/project/lint" "$tmp/lint"
put() { mkdir -p "$(dirname "$tmp/$1")"; printf '%s\n' "$2" >"$tmp/$1"; }   # put PATH CONTENT
run() {   # run DIR ARG...: sets out (stdout), err and rc
  local dir="$1"; shift
  out="$(cd "$dir" && "$node_bin" "$tool" "$@" 2>"$tmp/err")"; rc=$?
  err="$(cat "$tmp/err")"
}
count() {   # count LABEL WANT: the --json output in $out is an array of that many findings
  local got
  got="$("$node_bin" -e 'console.log(JSON.parse(process.argv[1]).length)' "$out" 2>/dev/null)"
  [ "$got" = "$2" ] || { echo "  $1: expected $2 findings in the JSON, got '${got:-no JSON}': $out"; fails=$((fails+1)); }
}

# --- no compiler anywhere above the file: never a silent pass ----------------------------------------------------------------
put bare/A.vue "$GOOD"
run "$tmp/bare" A.vue;            check "no compiler: exit" "$EXIT_CANNOT" "$rc"
contains "no compiler: says what is missing" "compiler" "$out$err"

# the README lists what styling bindings may hold
grep -qE ':class.*:style' "$src/kit/templates/project/lint/README.md" || { echo "  the README does not say what :class and :style may hold"; fails=$((fails+1)); }

modules="${AGENT_KIT_TEST_NODE_MODULES:-}"
if [ -z "$modules" ] || [ ! -d "$modules/vue" ]; then
  incomplete "no Vue compiler; set AGENT_KIT_TEST_NODE_MODULES to a node_modules folder that holds vue"
  end_suite "$fails"
fi
mkdir -p "$tmp/app/node_modules"; ln -s "$modules/vue" "$tmp/app/node_modules/vue"

"$node_bin" "$fx/vue-runner.mjs" "$tool" "$tmp/app" "$fx/vue-cases.json"
check "template cases through checkTemplate" "$EXIT_CLEAN" $?

# --- exit codes and output ---------------------------------------------------------------------------------------------------
put app/clean/A.vue "$GOOD"
run "$tmp/app" clean;             check "clean folder" "$EXIT_CLEAN" "$rc"
run "$tmp/app" --json clean;      check "clean folder, --json" "$EXIT_CLEAN" "$rc"; count "clean folder" 0
put app/bad/B.vue "$BAD_COND"
run "$tmp/app" bad/B.vue;         check "a finding" "$EXIT_FINDINGS" "$rc"
contains "a finding names the file" "B.vue" "$out$err"
run "$tmp/app" --json bad/B.vue;  check "a finding, --json" "$EXIT_FINDINGS" "$rc"; count "a finding" "$ONE"
contains "JSON names the kind" '"condition"' "$out"
contains "JSON names the check" '"vue-template"' "$out"
run "$tmp/app" --json clean bad;  check "two paths" "$EXIT_FINDINGS" "$rc"; count "two paths" "$ONE"

# --- the compiler is found upward from each file, not from the folder the check runs in ---------------------------------------
run "$tmp" --json app/bad/B.vue;  check "run from outside the project" "$EXIT_FINDINGS" "$rc"
run "$tmp" app/clean/A.vue bare/A.vue; check "one file has a compiler, one has none" "$EXIT_CANNOT" "$rc"
sfc_dir="$("$node_bin" -e 'const r = require("node:module").createRequire(require("node:fs").realpathSync(process.argv[1]) + "/package.json"); console.log(require("node:path").dirname(r.resolve("@vue/compiler-sfc/package.json")))' "$modules/vue" 2>/dev/null)"
if [ -n "$sfc_dir" ]; then
  mkdir -p "$tmp/sfconly/node_modules/@vue"; ln -s "$sfc_dir" "$tmp/sfconly/node_modules/@vue/compiler-sfc"
  put sfconly/src/B.vue "$BAD_COND"
  run "$tmp/sfconly" src/B.vue;   check "only @vue/compiler-sfc" "$EXIT_FINDINGS" "$rc"
else
  echo "  cannot locate @vue/compiler-sfc beside vue"; fails=$((fails+1))
fi

# --- a ternary that chooses a key: the value it compares with is reported, the keys are not ------------------------------------
put app/keys/K.vue '<template><p>{{ $t(status === "bad-status" ? "key.yes" : "key.no") }}</p><p>{{ $t(n > '"$COMPARED"' ? "key.more" : "key.less") }}</p></template>'
run "$tmp/app" --json keys/K.vue; check "key ternaries: exit" "$EXIT_FINDINGS" "$rc"; count "one compared value each" "$TWO"
contains "the compared string is reported" "bad-status" "$out"
contains "the compared number is reported" "$COMPARED" "$out"
# a finding's key holds the whole expression, so only its message tells which value was reported
messages="$("$node_bin" -e 'console.log(JSON.parse(process.argv[1]).map((f) => f.message).join("\n"))' "$out" 2>/dev/null)"
lacks "no key is reported" "key." "$messages"

# --- a key written as a template string: the expressions inside it are checked, its text and resulting strings are not ---------
put app/keytpl/K.vue '<template><p :id="$t(`item.${n > '"$COMPARED"' ? `a` : `b`}`)">{{ $t(`item.${n > '"$COMPARED"' ? '"'"'a'"'"' : '"'"'b'"'"'}`) }}</p><p>{{ $t(`item.${kind === "bad-kind" ? "a" : "b"}.title`) }}</p></template>'
run "$tmp/app" --json keytpl/K.vue; check "template keys: exit" "$EXIT_FINDINGS" "$rc"; count "template keys: compared values only" "$THREE"
contains "the compared number in a template key is reported" "$COMPARED" "$out"
contains "the compared string in a template key is reported" "bad-kind" "$out"
messages="$("$node_bin" -e 'console.log(JSON.parse(process.argv[1]).map((f) => f.message).join("\n"))' "$out" 2>/dev/null)"
lacks "the text of a template key is not reported" "item." "$messages"

# --- which files are read ----------------------------------------------------------------------------------------------------
put app/walk/src/A.vue "$GOOD"
put app/walk/src/deep/er/B.vue "$BAD_COND"
put app/walk/node_modules/pkg/C.vue "$BAD_COND"
put app/walk/dist/D.vue "$BAD_COND"
put app/walk/.cache/E.vue "$BAD_COND"
put app/walk/src/notes.md "$BAD_COND"
run "$tmp/app" --json walk;       check "walk: exit" "$EXIT_FINDINGS" "$rc"; count "walk skips node_modules, dist, dot folders" "$ONE"
run "$tmp/app/walk" --json;       check "no path: the current folder" "$EXIT_FINDINGS" "$rc"; count "no path" "$ONE"

# in a git repository the walk reads what is tracked in the folders it skips, and names those it skipped
repo="$tmp/app/repo"
put app/repo/dist/D.vue "$BAD_COND"
put app/repo/.theme/T.vue "$BAD_COND"
put app/repo/node_modules/pkg/C.vue "$BAD_COND"
put app/repo/.cache/E.vue "$BAD_COND"
git -C "$repo" init -q; git -C "$repo" add -f dist .theme node_modules
run "$tmp/app" --json repo;       check "walk in a repository: exit" "$EXIT_FINDINGS" "$rc"; count "tracked files in dist and a dot folder" "$TWO"
contains "the skipped folders are named" "repo/node_modules" "$err"
contains "a skipped dot folder is named" "repo/.cache" "$err"
lacks "a folder that was read is not" "repo/dist" "$err"
put app/repo/dist/Un.vue "$BAD_COND"
run "$tmp/app" --json repo;       count "an untracked file beside a tracked one is not read" "$TWO"
contains "the output says so" "untracked files in repo/dist" "$err"

# --- cannot run --------------------------------------------------------------------------------------------------------------
run "$tmp/app" does-not-exist.vue; check "a path that is not there" "$EXIT_CANNOT" "$rc"
put app/broken/X.vue '<template><p></template><template><p/></template>'
run "$tmp/app" broken/X.vue;      check "a file that does not parse" "$EXIT_CANNOT" "$rc"
put app/broken-expr/X.vue '<template><p v-if="a ===" /></template>'
run "$tmp/app" broken-expr/X.vue; check "an expression that does not parse" "$EXIT_CANNOT" "$rc"
put app/broken-tag/X.vue '<template><div><p>{{ name }}</div></template>'
run "$tmp/app" broken-tag/X.vue;  check "an unclosed element" "$EXIT_CANNOT" "$rc"
put app/broken-script/X.vue '<script setup>const = ;</script><template><p v-if="a" /></template><style>'
run "$tmp/app" broken-script/X.vue; check "an unclosed block" "$EXIT_CANNOT" "$rc"
put app/mixed/bad.vue "$BAD_COND"; put app/mixed/x.vue '<template><p>'
run "$tmp/app" mixed;             check "a parse error beats findings" "$EXIT_CANNOT" "$rc"
put app/pug/P.vue '<template lang="pug">
p(v-if="a && b") Hello
</template>'
run "$tmp/app" pug/P.vue;         check "pug template" "$EXIT_CANNOT" "$rc"
contains "pug is named" "pug" "$out$err"

# --- template src, and a file with no template -------------------------------------------------------------------------------
put app/ext/View.vue '<template src="./view.html"></template>'
put app/ext/view.html '<div><p v-if="a &amp;&amp; b">Hello</p></div>'
run "$tmp" --json app/ext/View.vue; check "template src with findings" "$EXIT_FINDINGS" "$rc"; count "template src" "$TWO"
put app/extok/View.vue '<template src="./view.html" />'
put app/extok/view.html '<div>{{ name }}</div>'
run "$tmp/app" extok;             check "template src, clean" "$EXIT_CLEAN" "$rc"
put app/extgone/View.vue '<template src="./gone.html"></template>'
run "$tmp/app" extgone;           check "template src not found" "$EXIT_CANNOT" "$rc"
put app/none/N.vue '<script setup>
const label = "Not a template";
</script>
<style>.a::after { content: "Hi"; }</style>'
run "$tmp/app" none;              check "no template" "$EXIT_CLEAN" "$rc"
end_suite "$fails"
