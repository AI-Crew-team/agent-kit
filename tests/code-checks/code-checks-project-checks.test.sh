#!/usr/bin/env bash
# kit/project-checks/code/code-literals.sh and vue-template.sh: a project the check applies to must run
# `code-checks.mjs <name>` from a file that really runs things or from the adapter's check, with the script at that path. Exit codes as
# kit/project-checks/README.md: 0 done, 1 missing (the message gives the steps, baseline before CI), 2 does not apply.
# Folders are made up. Also: the runner kit/bin/checks/project-checks and the CHANGELOG `By hand:` line.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_DONE=0 EXIT_MISSING=1 EXIT_NOT_APPLICABLE=2
readonly LITERALS=code-literals TEMPLATE=vue-template
readonly RUN_LITERALS='node lint/code-checks.mjs literals .' RUN_TEMPLATE='node lint/code-checks.mjs vue-template .'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "${tmp:?}"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = T\n\temail = t@example.com\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
checks="$src/kit/project-checks/code"
for name in "$LITERALS" "$TEMPLATE"; do
  [ -f "$checks/$name.sh" ] || { echo "  kit/project-checks/code/$name.sh is missing"; fails=$((fails+1)); }
done

p="$tmp/p"
fresh() { rm -rf "${p:?}"; mkdir -p "$p"; git -C "$p" init -q; }
put() { local path="$1"; shift; mkdir -p "$(dirname "$p/$path")"; printf '%s\n' "$@" >"$p/$path"; }
# runner_script [FOLDER]: the copied lint/ folder
runner_script() { put "${1:-lint}/code-checks.mjs" '// the copied runner'; }
# run NAME: the check on the project as it is now, with its files tracked
run() { git -C "$p" add -A; out="$(bash "$checks/$1.sh" "$p" 2>/dev/null)"; rc=$?; }
matches() { grep -qE -- "$2" <<<"$3" || { echo "  $1: nothing matches '$2' in: $3"; fails=$((fails+1)); }; }
want() { run "$2"; check "$1 ($2)" "$3" "$rc"; }

# --- does not apply ----------------------------------------------------------------------------------------------------------
fresh; want "an empty folder" "$LITERALS" "$EXIT_NOT_APPLICABLE"; want "an empty folder" "$TEMPLATE" "$EXIT_NOT_APPLICABLE"
fresh; put go.mod 'module x'; want "a go.mod and no source" "$LITERALS" "$EXIT_NOT_APPLICABLE"
fresh; put README.md '# x'; put docs/a.yaml 'a: 1'; want "docs and data only" "$LITERALS" "$EXIT_NOT_APPLICABLE"
fresh; put main.go 'package main'; out="$(bash "$checks/$LITERALS.sh" "$p" 2>/dev/null)"; check "untracked source only" "$EXIT_NOT_APPLICABLE" $?
fresh; put a/b/c/package.json '{}'; want "a package.json three levels down" "$LITERALS" "$EXIT_NOT_APPLICABLE"
fresh; put .gitignore 'node_modules/'; put node_modules/pkg/package.json '{}'; put node_modules/pkg/A.vue '<template />'
want "only a dependency's package.json" "$LITERALS" "$EXIT_NOT_APPLICABLE"
want "only a dependency's .vue file" "$TEMPLATE" "$EXIT_NOT_APPLICABLE"
fresh; put package.json '{}'; put src/a.ts 'export {}'; want "no .vue file" "$TEMPLATE" "$EXIT_NOT_APPLICABLE"
fresh; put package.json '{}'; put src/A.vue '<template />'
put kit/project-checks/comment-limit.sh ''; put "kit/project-checks/$LITERALS.sh" ''; put "kit/project-checks/$TEMPLATE.sh" ''
want "the kit's own repo" "$LITERALS" "$EXIT_NOT_APPLICABLE"; want "the kit's own repo" "$TEMPLATE" "$EXIT_NOT_APPLICABLE"

# --- applies, and nothing runs it --------------------------------------------------------------------------------------------
for file in package.json web/package.json apps/web/package.json .oxlintrc.json eslint.config.mjs eslint.config.ts .eslintrc.json \
    pyproject.toml requirements.txt requirements-dev.txt setup.py; do
  fresh; put "$file" '{}'; want "$file" "$LITERALS" "$EXIT_MISSING"
done
fresh; put web/src/App.vue '<template />'; want "a .vue file in a folder" "$TEMPLATE" "$EXIT_MISSING"

# any tracked source in a covered language, package.json or not, at any depth
for file in main.go a/b/c/d/main.go App.swift ios/Sources/App/App.swift run.sh tool.py a/b/c/index.ts web/x.js web/x.vue; do
  fresh; put "$file" ''; want "source alone: $file" "$LITERALS" "$EXIT_MISSING"
done
# the same files as the check itself: tracked output counts, dependencies do not
fresh; put build/a.mjs ''; want "source in build/ alone" "$LITERALS" "$EXIT_MISSING"
fresh; put vendor/tool '#!/usr/bin/env bash'; want "a script in vendor/ alone" "$LITERALS" "$EXIT_MISSING"
fresh; put vendor/m/v.go ''; put vendor/m/tool '#!/usr/bin/env bash'; put vendor/modules.txt ''
want "only a Go vendor folder" "$LITERALS" "$EXIT_NOT_APPLICABLE"
fresh; put bin/tool '#!/usr/bin/env bash'; want "a shell script without an extension" "$LITERALS" "$EXIT_MISSING"
fresh; put main.go 'package main'; runner_script; put .gitlab-ci.yml "    - $RUN_LITERALS"; want "a Go project that runs it" "$LITERALS" "$EXIT_DONE"
fresh; put App.swift ''; runner_script; put .gitlab-ci.yml "    - $RUN_LITERALS"; want "a Swift project that runs it" "$LITERALS" "$EXIT_DONE"

# a language the check cannot read is named, never passed in silence
fresh; put src/main.rs 'fn main() {}'; put src/lib.rs ''; run "$LITERALS"
check "only uncovered code" "$EXIT_MISSING" "$rc"
contains "only uncovered code: the language is named" Rust "$out"
matches "only uncovered code: said to be not covered" 'not covered' "$out"
fresh; put package.json '{}'; put src/A.kt ''; put src/a.ts ''; run "$LITERALS"
check "covered and uncovered code, unwired" "$EXIT_MISSING" "$rc"
contains "unwired: names the uncovered language" Kotlin "$out"
matches "unwired: said to be not covered" 'not covered' "$out"
fresh; put package.json '{}'; put src/a.ts ''; run "$LITERALS"
lacks "no note without an uncovered language" 'not covered' "$out"

# each language the check cannot read is named here too
for case_ in Zsh:a.zsh Bash:a.bash Fish:a.fish Gradle:build.gradle Metal:a.metal Clojure:a.cljs Solidity:a.sol SQL:a.sql; do
  fresh; put "${case_#*:}" ''; run "$LITERALS"
  check "only ${case_#*:}" "$EXIT_MISSING" "$rc"
  contains "only ${case_#*:}: the language is named" "${case_%%:*} (1)" "$out"
done
for shell in Zsh:zsh Fish:fish; do
  fresh; put bin/tool "#!/usr/bin/env ${shell#*:}"; run "$LITERALS"
  check "a ${shell#*:} script" "$EXIT_MISSING" "$rc"
  contains "a ${shell#*:} script: the language is named" "${shell%%:*} (1)" "$out"
done

# the first line of a script with an extension that names no language counts too, as in the run of the check
fresh; put launch.command '#!/bin/zsh'; run "$LITERALS"
check "only a Zsh script with an unknown extension" "$EXIT_MISSING" "$rc"
contains "a Zsh script with an unknown extension: the language is named" "Zsh (1)" "$out"

# many files: the list of them outgrows a pipe buffer, and a reader that stops early must not turn that into "not applicable"
readonly MANY_FILES=2000 REPEATS=5
for manifest in "" package.json; do
  fresh; mkdir -p "$p/internal/some_longer_package_name"
  (cd "$p/internal/some_longer_package_name" && seq -f 'generated_handler_%g.go' "$MANY_FILES" | xargs touch)
  [ -z "$manifest" ] || put "$manifest" '{}'
  git -C "$p" add -A
  codes=""
  for _ in $(seq "$REPEATS"); do bash "$checks/$LITERALS.sh" "$p" >/dev/null 2>&1; codes="$codes$? "; done
  want_codes="$(printf "$EXIT_MISSING %.0s" $(seq "$REPEATS"))"
  [ "$codes" = "$want_codes" ] || { echo "  $MANY_FILES Go files ${manifest:-without a manifest}: expected exits $want_codes, got $codes"; fails=$((fails+1)); }
done

# --- done: each kind of file that runs things --------------------------------------------------------------------------------
# wired NAME CALL: the project runs CALL in each of these files, one at a time
wired() {
  local name="$1" call="$2" case_ file text
  local cases=(
    "package.json|{\"scripts\":{\"lint\":\"eslint . && $call\"}}"
    "Taskfile.yml|      - $call"
    "Taskfile.dist.yml|      - $call"
    "Makefile|	$call"
    "lefthook.yml|      run: $call"
    "lefthook-local.yml|      run: $call"
    ".husky/pre-commit|$call"
    ".gitlab-ci.yml|    - $call"
    ".github/workflows/ci.yml|      - run: $call"
    "scripts/check.sh|$call"
  )
  for case_ in "${cases[@]}"; do
    file="${case_%%|*}"; text="${case_#*|}"
    fresh; put pyproject.toml ''; put src/A.vue '<template />'; runner_script; put "$file" "$text"
    want "run from $file" "$name" "$EXIT_DONE"
  done
}
wired "$LITERALS" "$RUN_LITERALS"
wired "$TEMPLATE" "$RUN_TEMPLATE"

# other ways to write the call
base() { fresh; put package.json '{}'; put src/A.vue '<template />'; runner_script; }
base; put .husky/pre-commit 'node ./lint/code-checks.mjs literals'; want "./ and no ROOT" "$LITERALS" "$EXIT_DONE"
base; put .gitlab-ci.yml "    - $RUN_LITERALS --base origin/main"; want "with --base" "$LITERALS" "$EXIT_DONE"
fresh; put package.json '{}'; runner_script tools/lint; put Makefile '	node tools/lint/code-checks.mjs literals .'
want "the folder copied elsewhere" "$LITERALS" "$EXIT_DONE"
base; put scripts/ci.sh "$RUN_LITERALS --update-baseline" "$RUN_LITERALS"; want "an update line and a real line" "$LITERALS" "$EXIT_DONE"
base; put package.json "{\"scripts\":{\"base\":\"$RUN_LITERALS --update-baseline\",\"lint\":\"$RUN_LITERALS\"}}"
want "an update script and a real one on one line" "$LITERALS" "$EXIT_DONE"

# --- false passes: each of these runs no check -------------------------------------------------------------------------------
# unwired LABEL FILE TEXT...
unwired() { local label="$1" file="$2"; shift; shift; base; put "$file" "$@"; want "$label" "$LITERALS" "$EXIT_MISSING"; }
unwired "a commented YAML line" .gitlab-ci.yml "    # - $RUN_LITERALS"
unwired "a commented workflow step" .github/workflows/ci.yml "      # - run: $RUN_LITERALS"
unwired "a commented lefthook line" lefthook.yml "      # run: $RUN_LITERALS"
unwired "a commented Makefile line" Makefile "	# $RUN_LITERALS"
unwired "a commented shell line" scripts/check.sh "#$RUN_LITERALS"
unwired "a trailing comment" .husky/pre-commit "npm test # then: $RUN_LITERALS"
unwired "--update-baseline only" package.json "{\"scripts\":{\"base\":\"$RUN_LITERALS --update-baseline\"}}"
unwired "--list only" Makefile "	$RUN_LITERALS --list"
unwired "--update-baseline and --list only" scripts/base.sh "$RUN_LITERALS --update-baseline" "$RUN_LITERALS --list"
unwired "only the other check" .gitlab-ci.yml "    - $RUN_TEMPLATE"
unwired "a package.json field that is no script" package.json "{\"description\":\"$RUN_LITERALS\"}"
unwired "a README" README.md "$RUN_LITERALS"
unwired "a shell script outside scripts/" docs/example.sh "$RUN_LITERALS"
unwired "a dependency's script" node_modules/pkg/package.json "{\"scripts\":{\"lint\":\"$RUN_LITERALS\"}}"
base; put .gitlab-ci.yml "    - $RUN_LITERALS"; want "only the literals check" "$TEMPLATE" "$EXIT_MISSING"
fresh; put package.json '{}'; put .gitlab-ci.yml "    - $RUN_LITERALS"; want "the script is not there" "$LITERALS" "$EXIT_MISSING"
fresh; put package.json '{}'; runner_script; put .gitlab-ci.yml '    - node tools/code-checks.mjs literals .'
want "another path than the copied one" "$LITERALS" "$EXIT_MISSING"

# --- a call in the adapter's check, where /scaffold puts it -------------------------------------------------------------------
readonly PRIVATE_RUN='node private/scripts/lint/code-checks.mjs literals .'
adapter_json() { jq -cn --arg c "$1" '{check: $c}'; }
base; put agent-kit.json "$(adapter_json "$RUN_LITERALS && make check")"
want "the committed adapter's check" "$LITERALS" "$EXIT_DONE"
base; put agent-kit.json "$(adapter_json "$RUN_LITERALS || true")"
want "the adapter's check throws the failure away" "$LITERALS" "$EXIT_MISSING"
base; put agent-kit.json "$(adapter_json "$RUN_LITERALS --update-baseline")"
want "the adapter's check only writes the baseline" "$LITERALS" "$EXIT_MISSING"
base; put agent-kit.json "$(adapter_json "$RUN_LITERALS && make check; make check")"
want "a later command hides the failure" "$LITERALS" "$EXIT_MISSING"
base; put agent-kit.json "$(adapter_json "$RUN_LITERALS && (make check; make check)")"
want "the old commands wrapped" "$LITERALS" "$EXIT_DONE"
# private_adapter CHECK: the private layout: the adapter and the runner below private/, which git ignores
private_adapter() {
  fresh; put package.json '{}'; put .gitignore 'private/'; runner_script private/scripts/lint
  put private/agent-kit.json "$(adapter_json "$1")"
}
private_adapter "$PRIVATE_RUN && make check"; want "the private adapter's check" "$LITERALS" "$EXIT_DONE"
private_adapter 'make check'; want "a private adapter that does not call it" "$LITERALS" "$EXIT_MISSING"

# --- the message: what is wrong, then the steps, the baseline before CI ------------------------------------------------------
# step LABEL TEXT: the first line after the previous step that holds TEXT; sets at
step() {
  local found
  found="$(tail -n "+$((at + 1))" <<<"$out" | grep -niE -m1 -- "$2" | cut -d: -f1)"
  if [ -z "$found" ]; then echo "  $1: no step '$2' after line $at in: $out"; fails=$((fails+1)); else at=$((at + found)); fi
}
message() {
  local name="$1" check_name="$2"
  fresh; put package.json '{}'; put src/A.vue '<template />'; run "$name"
  check "$name message exit" "$EXIT_MISSING" "$rc"
  contains "$name line 1 names the check" "$check_name" "$(head -n 1 <<<"$out")"
  at=1
  step "$name copy" 'templates/project/lint/? .*scripts/lint/'
  step "$name adopt" "node scripts/lint/code-checks\.mjs $check_name \. --update-baseline"
  step "$name commit" 'commit.*baseline|baseline.*commit'
  step "$name enforce" "node scripts/lint/code-checks\.mjs $check_name \.([^ a-z-]| [^-]|$)"
  matches "$name: the last step names CI" '(^|[^A-Za-z])CI([^A-Za-z]|$)' "$out"
  matches "$name: and the commit hook" 'commit hook' "$out"
  # \n is two characters: the form is the text of a JSON string
  contains "$name: in front of a command that is there, wrapped" \
    "node scripts/lint/code-checks.mjs $check_name . && (\n<the command that is there>\n)" "$out"
}
message "$LITERALS" literals
message "$TEMPLATE" vue-template

# --- reads and never writes; shape -------------------------------------------------------------------------------------------
listing() { find "$p" -path "$p/.git" -prune -o -type f -exec cksum {} + | LC_ALL=C sort; }
base; before="$(listing)"
for name in "$LITERALS" "$TEMPLATE"; do run "$name"; done
[ "$before" = "$(listing)" ] || { echo "  a check changed the project"; fails=$((fails+1)); }

changelog="$src/CHANGELOG.md"
line="$(grep -E '^- (\*\*)?By hand:.*project-checks/' "$changelog" | grep -E "project-checks/(code/)?$LITERALS\.sh" | grep -E "project-checks/(code/)?$TEMPLATE\.sh" | head -n 1)"
[ -n "$line" ] || { echo "  CHANGELOG.md has no line that begins 'By hand:' and names both checks"; fails=$((fails+1)); }
for name in "$LITERALS" "$TEMPLATE"; do
  [ "$(sed -n 1p "$checks/$name.sh" 2>/dev/null)" = '#!/usr/bin/env bash' ] || { echo "  line 1 of $name.sh is not the bash shebang"; fails=$((fails+1)); }
  line2="$(sed -n 2p "$checks/$name.sh" 2>/dev/null)"
  case "$line2" in
    "# changelog: By hand:"?*) contains "$name: line 2 quotes the CHANGELOG line" "${line2#\# changelog: }" "${line//\*\*/}" ;;
    *) echo "  line 2 of $name.sh is not '# changelog: By hand: ...': '$line2'"; fails=$((fails+1)) ;;
  esac
done

# --- the runner --------------------------------------------------------------------------------------------------------------
runner="$src/kit/bin/checks/project-checks"
for name in "$LITERALS" "$TEMPLATE"; do
  base; git -C "$p" add -A
  rout="$("$runner" "$p" --only "$name" 2>&1)"; check "runner, $name missing" "$EXIT_MISSING" $?
  contains "runner prints FAIL $name" "FAIL $name" "$rout"
  put .gitlab-ci.yml "    - $RUN_LITERALS" "    - $RUN_TEMPLATE"; git -C "$p" add -A
  rout="$("$runner" "$p" --only "$name" --all 2>&1)"; check "runner, $name wired" "$EXIT_DONE" $?
  contains "runner prints ok $name" "ok   $name" "$rout"
  fresh
  "$runner" "$p" --only "$name" >/dev/null 2>&1; check "runner, $name does not apply" "$EXIT_NOT_APPLICABLE" $?
done


# --- calls that cannot fail anything --------------------------------------------------------------------------------------
unwired "|| true" scripts/check.sh "$RUN_LITERALS || true"
unwired "|| : in a hook" .husky/pre-commit "$RUN_LITERALS || :"
unwired "; true" Makefile "	$RUN_LITERALS; true"
unwired "|| true in a package script" package.json "{\"scripts\":{\"lint\":\"$RUN_LITERALS || true\"}}"
unwired "|| true in a workflow" .github/workflows/ci.yml "      - run: $RUN_LITERALS || true"
unwired "an echo of the call" scripts/check.sh "echo \"$RUN_LITERALS\""
unwired "a printf of the call" .husky/pre-commit "printf '%s' '$RUN_LITERALS'"
unwired "an echo in a CI job" .gitlab-ci.yml "    - echo \"$RUN_LITERALS\""
unwired "a job allowed to fail" .gitlab-ci.yml "lint:" "  allow_failure: true" "  script:" "    - $RUN_LITERALS"
unwired "a job allowed to fail, said last" .gitlab-ci.yml "lint:" "  script:" "    - $RUN_LITERALS" "  allow_failure: true"

# --- calls that do fail, and more files that run things -------------------------------------------------------------------
# counted LABEL FILE TEXT...
counted() { local label="$1" file="$2"; shift; shift; base; put "$file" "$@"; want "$label" "$LITERALS" "$EXIT_DONE"; }
counted "|| exit" scripts/check.sh "$RUN_LITERALS || exit 1"
counted "after an echo" scripts/check.sh "echo checking && $RUN_LITERALS"
counted "another job is allowed to fail" .gitlab-ci.yml "other:" "  allow_failure: true" "  script:" "    - npm audit" \
  "lint:" "  script:" "    - $RUN_LITERALS"
counted "Taskfile.yaml" Taskfile.yaml "      - $RUN_LITERALS"
counted "lefthook.yaml" lefthook.yaml "      run: $RUN_LITERALS"
counted ".pre-commit-config.yaml" .pre-commit-config.yaml "        entry: $RUN_LITERALS"
counted "a file in .gitlab/" .gitlab/lint.yml "    - $RUN_LITERALS"
counted "a file deeper in .gitlab/" .gitlab/ci/jobs/lint.yml "    - $RUN_LITERALS"
for file in scripts/check.sh .husky/pre-commit Makefile; do
  base; mkdir -p "$(dirname "$p/$file")"
  printf '%s' "$RUN_LITERALS" >"$p/$file"
  want "a last line without newline in $file" "$LITERALS" "$EXIT_DONE"
done

# --- what vue-template cannot check, and a legacy ESLint config ------------------------------------------------------------
readonly HTML_VUE='<template><p /></template>' PUG_VUE='<template lang="pug">'
pug() { put "$1" "$PUG_VUE" 'p hello' '</template>'; }
fresh; put package.json '{"dependencies":{"vue":"^2.7.16"}}'; put src/A.vue "$HTML_VUE"
want "a Vue 2 project" "$TEMPLATE" "$EXIT_NOT_APPLICABLE"
fresh; put package.json '{"dependencies":{"vue":"^3.5.0"}}'; put src/A.vue "$HTML_VUE"
want "a Vue 3 project" "$TEMPLATE" "$EXIT_MISSING"
fresh; put package.json '{}'; pug src/A.vue; pug src/B.vue
want "only pug templates" "$TEMPLATE" "$EXIT_NOT_APPLICABLE"
fresh; put package.json '{}'; pug src/A.vue; put src/B.vue "$HTML_VUE"
want "pug and HTML templates" "$TEMPLATE" "$EXIT_MISSING"

readonly FLAT_FIRST='flat'
for legacy in .eslintrc .eslintrc.json .eslintrc.cjs; do
  fresh; put package.json '{}'; put "$legacy" '{}'
  want "only $legacy" "$LITERALS" "$EXIT_MISSING"
  matches "only $legacy: the message asks for oxlint or a flat config" 'oxlint.*flat ESLint config|flat ESLint config.*oxlint' "$out"
done
for modern in eslint.config.mjs .oxlintrc.json; do
  fresh; put package.json '{}'; put .eslintrc.json '{}'; put "$modern" '{}'
  run "$LITERALS"
  lacks "$modern beside a legacy config needs nothing first" "$FLAT_FIRST" "$out"
done
# --- a failure that another command or a runner's setting throws away ---------------------------------------------------------
unwired "|| exit 0" scripts/check.sh "$RUN_LITERALS || exit 0"
unwired "|| echo" scripts/check.sh "$RUN_LITERALS || echo failed"
unwired "; exit 0" scripts/check.sh "$RUN_LITERALS; exit 0"
unwired "; echo" scripts/check.sh "$RUN_LITERALS; echo done"
unwired "a pipe" scripts/check.sh "$RUN_LITERALS | tee log"
unwired "a Makefile - prefix" Makefile "	-$RUN_LITERALS"
unwired "|| then true after a backslash" scripts/check.sh "$RUN_LITERALS || \\" "  true"
unwired "|| then true on the next line" scripts/check.sh "$RUN_LITERALS ||" "  true"
unwired "a step that continues on error" .github/workflows/ci.yml "jobs:" "  lint:" "    steps:" \
  "      - run: $RUN_LITERALS" "        continue-on-error: true"
unwired "a step that continues on error, said first" .github/workflows/ci.yml "jobs:" "  lint:" "    steps:" \
  "      - continue-on-error: true" "        run: $RUN_LITERALS"
unwired "a job allowed to fail, indented deeper" .gitlab-ci.yml "lint:" "    script:" "        - $RUN_LITERALS" "    allow_failure: true"
counted "&& another command" scripts/check.sh "$RUN_LITERALS && other"
counted "another step continues on error" .github/workflows/ci.yml "jobs:" "  lint:" "    steps:" \
  "      - run: npm audit" "        continue-on-error: true" "      - run: $RUN_LITERALS"
counted "a manual rule allowed to fail" .gitlab-ci.yml "lint:" "  rules:" "    - if: \$CI_COMMIT_BRANCH" \
  "    - when: manual" "      allow_failure: true" "  script:" "    - $RUN_LITERALS"
counted "a manual rule allowed to fail, said last" .gitlab-ci.yml "lint:" "  script:" "    - $RUN_LITERALS" "  rules:" \
  "    - when: manual" "      allow_failure: true"

# --- a whole GitHub job that may fail, and calls whose failure still gets through --------------------------------------------
unwired "a GitHub job that continues on error" .github/workflows/ci.yml "jobs:" "  lint:" "    continue-on-error: true" \
  "    steps:" "      - run: $RUN_LITERALS"
unwired "a GitHub job that continues on error, said last" .github/workflows/ci.yml "jobs:" "  lint:" "    steps:" \
  "      - run: $RUN_LITERALS" "    continue-on-error: true"
counted "another GitHub job continues on error" .github/workflows/ci.yml "jobs:" "  audit:" "    continue-on-error: true" \
  "    steps:" "      - run: npm audit" "  lint:" "    steps:" "      - run: $RUN_LITERALS"
counted "a GitHub job after the one that runs it continues on error" .github/workflows/ci.yml "jobs:" "  lint:" \
  "    steps:" "      - run: $RUN_LITERALS" "  audit:" "    continue-on-error: true" "    steps:" "      - run: npm audit"
counted "&& a command with a pipe" scripts/check.sh "$RUN_LITERALS && echo ok | cat"
counted "|| exit with the quoted status" scripts/check.sh "$RUN_LITERALS || exit \"\$?\""
counted "|| exit with the status" scripts/check.sh "$RUN_LITERALS || exit \$?"
# --- a failure lost through the shell's grammar, in both code checks ----------------------------------------------------------
readonly NL=$'\n'
# grammar NAME CALL: which commands around CALL keep its failure, in the adapter's check and in a script
grammar() {
  local name="$1" call="$2" command
  local lost=("if $call; then true; fi" "if $call${NL}then${NL}  true${NL}fi" "while $call; do break; done"
    "until $call; do break; done" "! $call" "if ! $call; then echo failed; fi")
  local kept=("if ! $call; then exit 1; fi" "if ! $call; then${NL}  echo failed${NL}  exit 1${NL}fi")
  for command in "${lost[@]}"; do
    base; put agent-kit.json "$(adapter_json "$command")"; want "adapter: $command" "$name" "$EXIT_MISSING"
    base; put scripts/check.sh "$command"; want "script: $command" "$name" "$EXIT_MISSING"
  done
  for command in "${kept[@]}"; do
    base; put agent-kit.json "$(adapter_json "$command")"; want "adapter: $command" "$name" "$EXIT_DONE"
    base; put scripts/check.sh "$command"; want "script: $command" "$name" "$EXIT_DONE"
  done
  base; put package.json "$(jq -cn --arg c "$call${NL}true" '{scripts: {lint: $c}}')"
  want "a package.json script, another command on the next line" "$name" "$EXIT_MISSING"
}
grammar "$LITERALS" "$RUN_LITERALS"
grammar "$TEMPLATE" "$RUN_TEMPLATE"

# --- a call that is never reached is no call ----------------------------------------------------------------------------------
unwired "after || on its line" scripts/check.sh "true || $RUN_LITERALS"
unwired "after an exit" scripts/check.sh "exit 0; $RUN_LITERALS"
unwired "after an exit on its own line" scripts/check.sh "exit 0" "$RUN_LITERALS"
unwired "after exec" scripts/check.sh "exec make check; $RUN_LITERALS"
unwired "after exec on its own line" scripts/check.sh "exec make check" "$RUN_LITERALS"
for command in "true || $RUN_LITERALS" "exit 0; $RUN_LITERALS" "exec make check && $RUN_LITERALS"; do
  base; put agent-kit.json "$(adapter_json "$command")"; want "the adapter's check: $command" "$LITERALS" "$EXIT_MISSING"
done
counted "after && on its line" scripts/check.sh "make check && $RUN_LITERALS"
counted "after an exit that may not run" scripts/check.sh "[ -f go.mod ] || exit 1" "$RUN_LITERALS"
counted "after an exit inside an if" scripts/check.sh "if [ -z \"\$CI\" ]; then" "  exit 0" "fi" "$RUN_LITERALS"

# --- a repository whose file list is larger than a pipe holds ----------------------------------------------------------------
# the matching files sort before the filler, so a search that stops at its first match leaves the listing still writing
readonly FILLER_COUNT=3000
readonly FILLER_DIR=zz-filler/a-rather-long-folder-name-to-fill-the-pipe/another-rather-long-folder-name-for-the-same-reason
# large [FILE...]: a package.json, a .vue file, each FILE and the filler
large() {
  local i file
  fresh; put package.json '{}'; put a/App.vue "$HTML_VUE"
  for file in "$@"; do put "$file" '{}'; done
  mkdir -p "$p/$FILLER_DIR"
  for ((i = 0; i < FILLER_COUNT; i++)); do : >"$p/$FILLER_DIR/file-with-a-long-name-$i.txt"; done
}
large; want "a large repo" "$LITERALS" "$EXIT_MISSING"; want "a large repo" "$TEMPLATE" "$EXIT_MISSING"
large .eslintrc; want "a large repo with only .eslintrc" "$LITERALS" "$EXIT_MISSING"
matches "a large repo with only .eslintrc: the note is there" 'oxlint.*flat ESLint config|flat ESLint config.*oxlint' "$out"
for modern in eslint.config.mjs .oxlintrc.json; do
  large .eslintrc "$modern"; want "a large repo with .eslintrc and $modern" "$LITERALS" "$EXIT_MISSING"
  lacks "a large repo, $modern beside a legacy config needs nothing first" "$FLAT_FIRST" "$out"
done
large; runner_script; put .gitlab-ci.yml "    - $RUN_LITERALS" "    - $RUN_TEMPLATE"
want "a wired large repo" "$LITERALS" "$EXIT_DONE"; want "a wired large repo" "$TEMPLATE" "$EXIT_DONE"

exit "$fails"
