#!/usr/bin/env bash
# The pre-push wiring in lefthook.yml and .lefthook/pre-push/release-gate.sh: through real git and lefthook, a tag
# pushed after its commit (nothing new to push, so lefthook sees no push files) still reaches bin/release-gate.
# lefthook 2.2.2 skips a pre-push command in that case; a script job is not skipped. bin/release-gate is a fake here
# that logs its stdin, so no suite runs.
source "$(dirname "$0")/../lib/lib.sh"
lefthook_bin=""
for c in $(which -a lefthook 2>/dev/null); do
  if "$c" version >/dev/null 2>&1; then lefthook_bin="$c"; break; fi
done
if [ -z "$lefthook_bin" ]; then echo "  lefthook not found on PATH; the pre-push wiring is not tested"; exit 1; fi
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null LEFTHOOK_BIN="$lefthook_bin"
log="$tmp/gate.log"
git init -q --bare "$tmp/remote.git"
repo="$tmp/repo"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
mkdir -p "$repo/bin" "$repo/.lefthook/pre-push"
cp "$src/lefthook.yml" "$repo/"; cp "$src/.lefthook/pre-push/release-gate.sh" "$src/.lefthook/pre-push/commit-messages.sh" "$repo/.lefthook/pre-push/"
mkdir -p "$repo/kit/templates/project"; cp "$src/kit/templates/project/check-commits.sh" "$src/kit/templates/project/check-branch.sh" "$repo/kit/templates/project/"
printf '#!/bin/sh\ncat >>"%s"\n' "$log" >"$repo/bin/release-gate"; chmod +x "$repo/bin/release-gate"
git -C "$repo" add -A; git -C "$repo" commit -qm "chore: one"
git -C "$repo" remote add origin "$tmp/remote.git"
( cd "$repo" && "$lefthook_bin" install >/dev/null 2>&1 ) || { echo "  lefthook install failed"; exit 1; }

( cd "$repo" && git push -q -u origin main >/dev/null 2>&1 ); check "push main" 0 $?
contains "the gate sees a branch push" "refs/heads/main" "$(cat "$log" 2>/dev/null)"
git -C "$repo" tag -a -m t v1
[ "$(git -C "$repo" rev-parse HEAD)" = "$(git -C "$repo" rev-parse '@{push}')" ] || { echo "  fixture: main is not pushed, so the case is not tested"; fails=$((fails+1)); }
out="$( cd "$repo" && git push origin v1 2>&1 )"; check "push a tag on a pushed commit" 0 $?
contains "the gate gets the tag" "refs/tags/v1" "$(cat "$log" 2>/dev/null)"
lacks "lefthook did not skip it" "no matching push files" "$out"
git -C "$repo" branch bad-name
out="$( cd "$repo" && git push origin bad-name 2>&1 )"; check "a new branch with a bad name is refused" 1 $?
contains "the branch check says why" "branch 'bad-name'" "$out"
git -C "$repo" branch chore/tidy-up
( cd "$repo" && git push -q origin chore/tidy-up >/dev/null 2>&1 ); check "a well named new branch" 0 $?
exit $((fails > 0))
