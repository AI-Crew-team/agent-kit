#!/usr/bin/env bash
# This repository passes its own literal check with the shipped code: bin/lint-literals on a copy of the tree, with no
# second copy of the rule or of literals.py, the same files left out, and the whole tree checked at commit.
# reads: kit/templates/project/lint bin
source "$(dirname "$0")/../lib/lib.sh"
readonly LINT=kit/templates/project/lint
readonly SHOWN_LINES=20 PLANTED_NUMBER=37
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "${tmp:?}"' EXIT
unset CI
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
export MISE_TRUSTED_CONFIG_PATHS="$tmp"
printf '[user]\n\tname = T\n\temail = t@example.com\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
fail() { echo "  $1"; fails=$((fails+1)); }

for gone in bin/lint/literals.py bin/lint/no-literal-values.mjs; do
  [ ! -e "$src/$gone" ] || fail "$gone is a second copy; use $LINT"
done
for wanted in "$LINT/code-checks.mjs" "$LINT/literals/literals.py" bin/code-checks.json literals-baseline.json; do
  [ -f "$src/$wanted" ] || fail "$wanted does not exist"
done
grep -qF code-checks.mjs "$src/bin/lint-literals" || fail "bin/lint-literals does not run code-checks.mjs"
hook="$(grep -E 'run: +bin/lint-literals' "$src/lefthook.yml")"
[ -n "$hook" ] || fail "lefthook does not run bin/lint-literals"
lacks "the hook checks the whole tree" "{staged_files}" "$hook"
# every commit: a filter would miss a file the check reads (a root script, a service)
command="$(awk '/^    literals:$/ { on = 1; next } on && !/^      / { exit } on' "$src/lefthook.yml")"
contains "the literals command of lefthook.yml is found" "bin/lint-literals" "$command"
for filter in glob: files: exclude: root: file_types: only: skip:; do lacks "the literals command has no $filter" "$filter" "$command"; done
[ "$fails" -eq 0 ] || exit 1

# the working tree as it is, in a repository of its own, so a planted file touches nothing here
repo="$tmp/repo"; mkdir -p "$repo"
(cd "$src" && git ls-files -z -co --exclude-standard | while IFS= read -r -d '' f; do [ ! -e "$f" ] || printf '%s\0' "$f"; done |
  tar --null -T - -cf -) | tar -xf - -C "$repo"
git -C "$repo" init -q; git -C "$repo" add -A; git -C "$repo" commit -qm copy
lint() { out="$(cd "$repo" && bin/lint-literals 2>&1)"; rc=$?; }
lint
check "this repository passes" 0 "$rc"
[ "$rc" = 0 ] || head -n "$SHOWN_LINES" <<<"$out"

# the words are split so that this suite holds no planted text of its own
mkdir -p "$repo/kit/evals/planted/fixture" "$repo/kit/skills/playtest/scripts/vendor"
word=planted
printf 'export const f = (send) => send("%s words");\n' "$word" >"$repo/kit/evals/planted/fixture/x.mjs"
printf 'export const f = (send) => send("%s words");\n' "$word" >"$repo/kit/skills/playtest/scripts/vendor/x.mjs"
git -C "$repo" add -A
lint
check "eval fixtures and vendor stay out" 0 "$rc"
printf 'export const f = (send) => send("%s words");\n' "$word" >"$repo/bin/planted.mjs"
printf 'send("%s words")\n' "$word" >"$repo/bin/planted.py"
lint
check "a planted value fails" 1 "$rc"
contains "it names the JavaScript file" "bin/planted.mjs:1" "$out"
contains "it names the Python file" "bin/planted.py:1" "$out"
# the services' JavaScript and the root install scripts are covered too: a planted case in each fails
git -C "$repo" checkout -q -- .
git -C "$repo" clean -qfd
for js in services/bug-report/src/planted.js services/bug-report/test/planted.test.mjs; do
  printf 'export const f = (send) => send("%s words");\n' "$word" >"$repo/$js"
done
for script in install.sh agent-kit; do
  [ -f "$repo/$script" ] || fail "$script is not in the repository"
  printf 'sleep %s\n' "$PLANTED_NUMBER" >>"$repo/$script"
done
lint
check "planted cases in services and install scripts fail" 1 "$rc"
for path in services/bug-report/src/planted.js services/bug-report/test/planted.test.mjs install.sh agent-kit; do
  grep -qE "literal ${path//./\\.}:[0-9]+: " <<<"$out" || fail "a planted case in $path is not reported"
done
exit $((fails > 0))
