#!/usr/bin/env bash
# kit/bin/stages/loop-branch add|remove|check [BRANCH] marks a branch as the autoloop's: a T3 thread gets no environment
# variable. Exit 0 marked, 1 not, 2 usage or no repository. lib.sh in_loop [DIR] is true for AGENT_KIT_LOOP=1 or a marked branch
# checked out there; sweep drops the markers of branches that are gone. Fixture repo and branch names are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly OK=0 NO=1 USAGE=2
readonly TAKEN_ARGS=2
readonly DEV=develop PROD=production DEFAULT=main
readonly BRANCH='feature/12-x--13' LOOKALIKE='feature/12-x--14' NESTED='a/b' FLAT='a-b' PERCENT='a%2Fb'
readonly TIME_RE='20[0-9]{2}-[0-9]{2}-[0-9]{2}|[0-9]{10}'
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.invalid GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.invalid
unset AGENT_KIT_PROJECT AGENT_KIT_LOOP
mkdir -p "$HOME"
tool="$src/kit/bin/stages/loop-branch"
[ -x "$tool" ] || { echo "  kit/bin/stages/loop-branch is missing or not executable"; exit 1; }

repo="$tmp/repo"; git init -q -b "$DEFAULT" "$repo"
printf '{"environments": {"dev": {"branch": "%s"}, "prod": {"branch": "%s"}}}\n' "$DEV" "$PROD" >"$repo/agent-kit.json"
git -C "$repo" add -A; git -C "$repo" commit -qm first
for b in "$DEV" "$PROD" "$BRANCH" "$LOOKALIKE" "$NESTED" "$FLAT" "$PERCENT"; do git -C "$repo" branch "$b"; done
marks="$repo/.git/agent-kit/loop-branches"
run() { out="$(cd "${DIR:-$repo}" && "$tool" "$@" 2>&1)"; rc=$?; }
want() { local label="$1" code="$2"; shift ${TAKEN_ARGS}; run "$@"; check "$label" "$code" "$rc"; }
count() { find "$marks" -type f 2>/dev/null | wc -l | tr -d ' '; }
in_loop_of() { (cd "${2:-$repo}" && source "$src/kit/bin/lib.sh" && in_loop ${1:+"$1"}) >/dev/null 2>&1; }

want "unmarked" "$NO" check "$BRANCH"
want "add" "$OK" add "$BRANCH"
want "marked" "$OK" check "$BRANCH"
[ "$(count)" = 1 ] || { echo "  want one marker file in agent-kit/loop-branches, found $(count)"; fails=$((fails+1)); }
marker="$(find "$marks" -type f 2>/dev/null | head -n 1)"
contains "the marker holds the branch name" "$BRANCH" "$(cat "$marker" 2>/dev/null)"
grep -Eq "$TIME_RE" "$marker" 2>/dev/null || { echo "  the marker holds no time"; fails=$((fails+1)); }
want "add twice" "$OK" add "$BRANCH"
want "another branch stays unmarked" "$NO" check "$LOOKALIKE"

# names that a careless encoding would mix up
want "add with a slash" "$OK" add "$NESTED"
want "a dash is no slash" "$NO" check "$FLAT"
want "a written %2F is no slash" "$NO" check "$PERCENT"
want "remove" "$OK" remove "$NESTED"
want "removed" "$NO" check "$NESTED"
want "the other stays" "$OK" check "$BRANCH"

# the current branch, also from a linked worktree
git -C "$repo" worktree add -q "$tmp/wt" "$BRANCH"
DIR="$tmp/wt" want "check of the current branch" "$OK" check
want "the main folder is on the default branch" "$NO" check

# long-lived branches are never the loop's
for b in "$DEV" "$PROD" "$DEFAULT"; do
  run add "$b"
  [ "$rc" != "$OK" ] || { echo "  add $b: exit 0, want a refusal"; fails=$((fails+1)); }
  want "$b is not marked" "$NO" check "$b"
done

# in_loop
in_loop_of "$tmp/wt"; check "in_loop DIR on a marked branch" "$OK" "$?"
in_loop_of "" "$tmp/wt"; check "in_loop with no DIR takes the current folder" "$OK" "$?"
in_loop_of "$repo"; check "in_loop DIR on an unmarked branch" "$NO" "$?"
AGENT_KIT_LOOP=1 in_loop_of "$repo"; check "in_loop with AGENT_KIT_LOOP=1" "$OK" "$?"
mkdir -p "$tmp/plain"
in_loop_of "$tmp/plain"; check "in_loop outside a repository" "$NO" "$?"

# usage and no repository
want "no verb" "$USAGE"
want "unknown verb" "$USAGE" mark "$BRANCH"
DIR="$tmp/plain" want "no repository" "$USAGE" check "$BRANCH"
want "-h" "$OK" -h
contains "-h names the verbs" "add|remove|check" "$out"

# a marker never outlives its branch
want "add a branch that will go" "$OK" add "$LOOKALIKE"
git -C "$repo" branch -q -D "$LOOKALIKE"
want "check of a branch that is gone" "$NO" check "$LOOKALIKE"
(cd "$repo" && "$src/kit/bin/landing/sweep" --landed >/dev/null 2>&1)
left="$(cat "$marks"/* 2>/dev/null)"
lacks "sweep dropped the marker of the gone branch" "$LOOKALIKE" "$left"
contains "sweep kept the marker of a living branch" "$BRANCH" "$left"
git -C "$repo" branch "$LOOKALIKE"
want "a branch of the same name starts unmarked" "$NO" check "$LOOKALIKE"

[ "$fails" = 0 ] && echo "loop-branch: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
