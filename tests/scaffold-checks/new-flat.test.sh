#!/usr/bin/env bash
# /scaffold, new mode, one flat folder: the project gets the folder structure check in scripts/structure/ and, where they
# apply, the code checks in scripts/lint/. Its check command calls them first, the baselines hold the generator's cases,
# and every kit project check passes.
# reads: kit/skills/scaffold kit/templates/project kit/project-checks
# shellcheck source=lib/scaffold.sh
source "$(dirname "$0")/lib/scaffold.sh"

# a Python project with a generator's cases: one value written in place and one folder over the limit
py="$(generator python <<GEN
mkdir -p src/demo test
printf '[project]\nname = "demo-app"\nversion = "0.0.0"\n' >pyproject.toml
printf 'print($MAGIC)\n' >src/demo/app.py
i=1; while [ \$i -lt $PILE ]; do printf '\n' >src/demo/part\$i.py; i=\$((i + 1)); done
echo 'exit 0' >test/app.test.sh
GEN
)"
answers py "$py" '.check = "sh test/app.test.sh"'
built python
same_folder python structure "$P/scripts/structure"
same_folder python lint "$P/scripts/lint"
no_ "python: no lint/ folder at the top level" test -e "$P/lint"
is "python: the derived profile is written" python "$(key .layout.profile)"
matches "python: the choice is printed" '(^|[^a-z-])python([^a-z-]|$)' "$out"
chk="$(check_line)"
starts "python: the check starts with the structure check" "$chk" "$STRUCTURE_CALL"
matches "python: the check runs the literals check" "$LITERALS_CALL" "$chk"
no_ "python: no vue-template call without a .vue file" grep -q 'vue-template' <<<"$chk"
ordered "python: structure before literals" "$chk" "$STRUCTURE_CALL" 'code-checks.mjs literals'
ordered "python: the code checks before the stack's check" "$chk" 'code-checks.mjs literals' 'sh test/app.test.sh'
ordered "python: the earlier check stays" "$chk" 'sh test/app.test.sh' 'scripts/check-tests.sh'
for file in "$STRUCTURE_BASELINE" "$LITERALS_BASELINE"; do yes_ "python: $file is in the first commit" in_head "$P" "$file"; done
matches "python: the pile is in the structure baseline" "^folder-size src/demo $PILE$" "$(cases "$P/$STRUCTURE_BASELINE")"
matches "python: the value is in the literals baseline" "$MAGIC" "$(cat "$P/$LITERALS_BASELINE" 2>&1)"
no_ "python: no vue-template baseline" test -e "$P/$VUE_BASELINE"
is "python: clean tree" "" "$(git -C "$P" status --porcelain 2>&1)"
check_passes python
all_checks_pass python "$P"

# a rerun changes nothing
head="$(git -C "$P" rev-parse HEAD)"
sc --answers "$A" --generator-files "$A.files" --yes
exits "python: rerun" "$EXIT_DONE"
is "python: the rerun made no commit" "$head" "$(git -C "$P" rev-parse HEAD)"
is "python: the rerun left the tree clean" "" "$(git -C "$P" status --porcelain 2>&1)"

# the calls are real: a new value fails the check, and so does a new file in the pile
printf 'print(%s)\n' "$((MAGIC + 1))" >>"$P/src/demo/app.py"
run_check
[ "$rc" != "$EXIT_DONE" ] || fail "python: a new value written in place passes the check"
git -C "$P" checkout -q -- .
printf '\n' >"$P/src/demo/extra.py"; git -C "$P" add -A
run_check
[ "$rc" != "$EXIT_DONE" ] || fail "python: a new file in the pile passes the check"

# a Vue app: the template check too
vue="$(generator vue <<'GEN'
mkdir -p src test
printf '{"name":"demo-app","private":true,"dependencies":{"vue":"^3.5.0"}}\n' >package.json
printf '<template>\n  <h1></h1>\n</template>\n' >src/App.vue
echo 'exit 0' >test/app.test.sh
GEN
)"
answers vue "$vue"
built vue
is "vue: the derived profile" vue "$(key .layout.profile)"
chk="$(check_line)"
starts "vue: the check starts with the structure check" "$chk" "$STRUCTURE_CALL"
matches "vue: the check runs the literals check" "$LITERALS_CALL" "$chk"
matches "vue: the check runs the template check" "$VUE_CALL" "$chk"
for file in "$STRUCTURE_BASELINE" "$LITERALS_BASELINE" "$VUE_BASELINE"; do yes_ "vue: $file is in the first commit" in_head "$P" "$file"; done
check_passes vue
all_checks_pass vue "$P"

# a shell-only project: the literals check reads shell, so it is there, without the template check
plain="$(generator shell <<'GEN'
mkdir -p src test
echo 'echo hello' >src/app.sh
echo 'exit 0' >test/app.test.sh
GEN
)"
answers plain "$plain"
built shell
same_folder shell structure "$P/scripts/structure"
same_folder shell lint "$P/scripts/lint"
yes_ "shell: the literals baseline is in the first commit" in_head "$P" "$LITERALS_BASELINE"
no_ "shell: no vue-template baseline" test -e "$P/$VUE_BASELINE"
starts "shell: the check starts with the structure check" "$(check_line)" "$STRUCTURE_CALL"
matches "shell: the check runs the literals check" "$LITERALS_CALL" "$(check_line)"
no_ "shell: no vue-template call without a .vue file" grep -q 'vue-template' <<<"$(check_line)"
yes_ "shell: the structure baseline is in the first commit" in_head "$P" "$STRUCTURE_BASELINE"
check_passes shell
all_checks_pass shell "$P"
# the installed kit is a read-only copy (agent-kit update): what the project gets from it stays writable
cp -R "$src/kit" "$tmp/kit-copy"; chmod -R a-w "$tmp/kit-copy"
answers ro "$vue"
SC="$tmp/kit-copy/skills/scaffold/scripts/scaffold.sh" built read-only
is "read-only kit: no folder or file the project got is read-only" "" "$(cd "$P" && find . -path ./.git -prune -o ! -type l ! -perm -u=w -print 2>&1)"
exit "$fails"
