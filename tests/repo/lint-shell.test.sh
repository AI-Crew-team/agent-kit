#!/usr/bin/env bash
# bin/lint-shell: with no arguments it lints every tracked shell file in its folders; with file arguments only those,
# skipping any that is not a shell file in those folders. A commit passes its staged files (lefthook.yml), a tag push
# lints them all (bin/release-gate). Fixture repo and files are made up.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
readonly ONE_FILE="1 files clean" TWO_FILES="2 files clean" MANY=25
repo="$tmp/repo"; git init -q -b main "$repo"
g() { git -C "$repo" "$@"; }
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
mkdir -p "$repo/bin" "$repo/tests" "$repo/docs"
cp "$src/bin/lint-shell" "$repo/bin/"; cp "$src/mise.toml" "$repo/" 2>/dev/null
printf '#!/usr/bin/env bash\necho good\n' >"$repo/tests/good.sh"
printf '#!/usr/bin/env bash\necho fine\n' >"$repo/tests/fine.test.sh"
printf '# notes\n' >"$repo/docs/notes.md"
g add -A; g commit -qm c1
lint() { ( cd "$repo" && bin/lint-shell "$@" 2>&1 ); }

out="$(lint)"; rc=$?; check "no arguments: every file" 0 "$rc"; contains "no arguments: counts all three shell files" "3 files clean" "$out"
out="$(lint tests/good.sh)"; rc=$?; check "one file" 0 "$rc"; contains "one file: lints one" "$ONE_FILE" "$out"
out="$(lint tests/good.sh docs/notes.md tests/fine.test.sh)"; rc=$?; check "a non-shell file is skipped" 0 "$rc"
contains "a non-shell file is skipped: two linted" "$TWO_FILES" "$out"
out="$(lint docs/notes.md)"; rc=$?; check "no shell file among the arguments" 0 "$rc"
contains "no shell file: says so" "no shell files among" "$out"

# a warning in one file: linting that file fails, linting another passes, linting everything fails
printf '#!/usr/bin/env bash\ncd /nowhere\necho bad\n' >"$repo/tests/bad.sh"; g add -A; g commit -qm bad
out="$(lint tests/bad.sh)"; rc=$?; check "the file with a warning" 1 "$rc"; contains "names the finding" "SC2164" "$out"
out="$(lint tests/good.sh)"; rc=$?; check "another file passes" 0 "$rc"; contains "another file: lints one" "$ONE_FILE" "$out"
out="$(lint)"; rc=$?; check "everything fails with the bad file" 1 "$rc"
# a finding is not lost when the files go to several ShellChecks: more files than one of them takes
n=0; while [ "$n" -lt "$MANY" ]; do cp "$repo/tests/good.sh" "$repo/tests/a$n.sh"; n=$((n+1)); done; g add -A; g commit -qm many
out="$(lint)"; rc=$?; check "many files: still fails" 1 "$rc"; contains "many files: names the finding" "SC2164" "$out"
# a staged path that was deleted (lefthook passes it) is skipped
g rm -q tests/bad.sh
out="$(lint tests/bad.sh tests/good.sh)"; rc=$?; check "a deleted file is skipped" 0 "$rc"; contains "a deleted file: one linted" "$ONE_FILE" "$out"
# lefthook's own scripts (.lefthook/, where the release gate's pre-push script lives) are linted too,
# and the pre-commit glob in lefthook.yml passes them when staged
mkdir -p "$repo/.lefthook/pre-push"; printf '#!/bin/sh\ncd /nowhere\n' >"$repo/.lefthook/pre-push/hook.sh"; g add -A; g commit -qm hook
out="$(lint .lefthook/pre-push/hook.sh)"; rc=$?; check "a lefthook script is linted" 1 "$rc"; contains "a lefthook script: names the finding" "SC2164" "$out"
# every folder the script reads is in the glob, or a commit in it is not linted
folders="$(sed -n 's/^readonly FOLDERS=(\(.*\))$/\1/p' "$src/bin/lint-shell")"
contains "the pre-commit glob takes every folder" "glob: \"{${folders// /,}}/**\"" "$(cat "$src/lefthook.yml")"
exit "$fails"
