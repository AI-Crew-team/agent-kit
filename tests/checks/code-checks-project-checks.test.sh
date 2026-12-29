#!/usr/bin/env bash
# kit/project-checks/code-literals.sh and vue-template.sh: a project the check applies to must run
# `code-checks.mjs <name>` from a file that really runs things, with the script at that path. Exit codes as
# kit/project-checks/README.md: 0 done, 1 missing (the message gives the steps, baseline before CI), 2 does not apply.
# Folders are made up. Also: the runner kit/bin/checks/project-checks and the CHANGELOG `By hand:` line.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_DONE=0 EXIT_MISSING=1 EXIT_NOT_APPLICABLE=2
readonly LITERALS=code-literals TEMPLATE=vue-template
readonly RUN_LITERALS='node lint/code-checks.mjs literals .' RUN_TEMPLATE='node lint/code-checks.mjs vue-template .'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "${tmp:?}"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = T\n\temail = t@example.com\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
checks="$src/kit/project-checks"
for name in "$LITERALS" "$TEMPLATE"; do
  [ -f "$checks/$name.sh" ] || { echo "  kit/project-checks/$name.sh is missing"; fails=$((fails+1)); }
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
fresh; put go.mod 'module x'; put main.go 'package main'; want "a Go project" "$LITERALS" "$EXIT_NOT_APPLICABLE"
fresh; put README.md '# x'; put run.sh 'echo'; want "shell and docs only" "$LITERALS" "$EXIT_NOT_APPLICABLE"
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
  step "$name copy" 'templates/project/lint'
  step "$name adopt" "node lint/code-checks\.mjs $check_name \. --update-baseline"
  step "$name commit" 'commit.*baseline|baseline.*commit'
  step "$name enforce" "node lint/code-checks\.mjs $check_name \.([^ a-z-]| [^-]|$)"
  matches "$name: the last step names CI" '(^|[^A-Za-z])CI([^A-Za-z]|$)' "$out"
  matches "$name: and the commit hook" 'commit hook' "$out"
}
message "$LITERALS" literals
message "$TEMPLATE" vue-template

# --- reads and never writes; shape -------------------------------------------------------------------------------------------
listing() { find "$p" -path "$p/.git" -prune -o -type f -exec cksum {} + | LC_ALL=C sort; }
base; before="$(listing)"
for name in "$LITERALS" "$TEMPLATE"; do run "$name"; done
[ "$before" = "$(listing)" ] || { echo "  a check changed the project"; fails=$((fails+1)); }

changelog="$src/CHANGELOG.md"
line="$(grep -E '^- (\*\*)?By hand:.*project-checks/' "$changelog" | grep -F "project-checks/$LITERALS.sh" | grep -F "project-checks/$TEMPLATE.sh" | head -n 1)"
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

exit "$fails"
