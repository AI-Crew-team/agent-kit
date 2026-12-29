#!/usr/bin/env bash
# Every kit/hooks/*/test.sh, run directly under GIT_DIR and GIT_WORK_TREE (as a git hook or a debugging agent may
# have them set), must leave that repo's config alone. A fixture `git init` that obeys GIT_DIR and GIT_WORK_TREE
# rewrites the repo's config with core.worktree; a linked worktree shares its config with the main repo, so the
# main repo breaks. Here a throwaway repo (and a throwaway linked worktree of it) stands in for the real one.
# Never point GIT_DIR or GIT_WORK_TREE at the real checkout.
source "$(dirname "$0")/../lib/lib.sh"
readonly TAIL_LINES=5
readonly DIFF_LINES=6
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"

main="$tmp/main"; git init -q -b main "$main"
git -C "$main" config user.email s@example.com; git -C "$main" config user.name sentinel
echo one >"$main/f"; git -C "$main" add f; git -C "$main" commit -q -m first
git -C "$main" worktree add -q "$tmp/wt" -b side
wtgit="$(git -C "$tmp/wt" rev-parse --absolute-git-dir)"
elsewhere="$tmp/elsewhere"; mkdir -p "$elsewhere"

hooks=("$src"/kit/hooks/*/test.sh)
[ -f "${hooks[0]}" ] || { echo "  no kit/hooks/*/test.sh found"; fails=$((fails+1)); }

# core.worktree values core.worktree in the main config (shared by the linked worktree) and in the worktree's own config
worktree_keys() { { git config --file "$main/.git/config" --get-all core.worktree; git config --file "$wtgit/config.worktree" --get-all core.worktree 2>/dev/null; } || true; }

run_hook() {   # run_hook LABEL GIT_DIR GIT_WORK_TREE HOOKTEST
  local label="$1" gd="$2" gw="$3" t="$4" name before after rc
  name="$(basename "$(dirname "$t")")"
  before="$(cat "$main/.git/config")"
  ( cd "$(dirname "$t")" && GIT_DIR="$gd" GIT_WORK_TREE="$gw" GIT_INDEX_FILE="$gd/index" bash test.sh >"$tmp/out.$name" 2>&1 ); rc=$?
  after="$(cat "$main/.git/config")"
  check "$label: hook $name's own tests still pass" 0 "$rc"
  [ "$rc" = 0 ] || sed 's/^/    /' "$tmp/out.$name" | tail -"$TAIL_LINES"
  [ -z "$(worktree_keys)" ] || { echo "  $label: hook $name wrote core.worktree: $(worktree_keys)"; fails=$((fails+1)); }
  [ "$before" = "$after" ] || { echo "  $label: hook $name changed the sentinel config:"; diff <(echo "$before") <(echo "$after") | head -"$DIFF_LINES"; fails=$((fails+1)); }
  # put the sentinel back so one failure does not hide the next
  git config --file "$main/.git/config" --unset-all core.worktree 2>/dev/null || true
  git config --file "$wtgit/config.worktree" --unset-all core.worktree 2>/dev/null || true
}

for t in "${hooks[@]}"; do
  [ -f "$t" ] || continue
  # a linked worktree's git dir with a work tree somewhere else: the case that broke the main repo
  run_hook "linked worktree gitdir, other work tree" "$wtgit" "$elsewhere" "$t"
  # a plain repo: its own .git and its own work tree
  run_hook "plain repo" "$main/.git" "$main" "$t"
done
exit "$fails"
