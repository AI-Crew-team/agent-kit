#!/usr/bin/env bash
# Item worktrees live inside the project, in a gitignored `.worktrees/`, not next to the main folder. The template
# AGENTS.md says so, the template gitignore ignores it, and with that gitignore a worktree leaves the main folder clean,
# so `git add -A` there cannot stage it. retro finds sessions started in it without --siblings.
source "$(dirname "$0")/../lib/lib.sh"
k="$src/kit"

# --- the docs ---------------------------------------------------------------------------------------------------------
grep -qF '`git worktree add -b <branch> .worktrees/<N>-<slug> <dev branch>`' "$k/templates/project/AGENTS.md" ||
  { echo "  templates/project/AGENTS.md does not put item worktrees in .worktrees/"; fails=$((fails+1)); }
for s in planning build playtest; do
  [ -d "$k/skills/$s" ] || { echo "  kit/skills/$s does not exist: the search below would read nothing"; fails=$((fails+1)); }
done
hits="$(cd "$src" && grep -rnF -- '../<repo>-wt' kit/templates kit/docs kit/skills/build kit/skills/planning kit/skills/playtest kit/skills/release || true)"
[ -z "$hits" ] || { echo "  worktrees next to the main folder are still the default:"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }
grep -qxF '.worktrees/' "$k/templates/project/gitignore.txt" ||
  { echo "  templates/project/gitignore.txt lacks a .worktrees/ line"; fails=$((fails+1)); }
grep -qF '`.worktrees/` lines from `templates/project/gitignore.txt`' "$k/docs/stages.md" ||
  { echo "  stages.md \"What a project adds\" does not name the .worktrees/ line"; fails=$((fails+1)); }

# --- with the template gitignore, a worktree and its leftovers leave the main folder clean -----------------------------
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
m="$tmp/proj"; mkdir -p "$m"
git -C "$m" init -q -b develop
git -C "$m" config user.email t@example.com; git -C "$m" config user.name t
cp "$k/templates/project/gitignore.txt" "$m/.gitignore"
echo a >"$m/a.txt"; git -C "$m" add -A; git -C "$m" commit -q -m init
git -C "$m" worktree add -q -b feature/1-x .worktrees/1-x develop; rc=$?
check "worktree add inside the project" 0 "$rc"
echo leftover >"$m/.worktrees/1-x/untracked.txt"; mkdir -p "$m/.worktrees/1-x/node_modules/p"; echo x >"$m/.worktrees/1-x/node_modules/p/i.js"
out="$(git -C "$m" status --porcelain)"
[ -z "$out" ] || { echo "  main folder is not clean with a worktree in .worktrees/: $out"; fails=$((fails+1)); }
git -C "$m" add -A
staged="$(git -C "$m" diff --cached --name-only)"
[ -z "$staged" ] || { echo "  git add -A in the main folder staged worktree files: $staged"; fails=$((fails+1)); }

# --- retro: a session started in .worktrees/ is the repo's own, not a sibling ------------------------------------------
proj="$tmp/claude/projects"; repo_real="$(cd "$m" && pwd -P)"
slug() { printf '%s' "$1" | tr -c 'A-Za-z0-9' '-'; }
mkdir -p "$proj/$(slug "$repo_real/.worktrees/1-x")"
f="$proj/$(slug "$repo_real/.worktrees/1-x")/s.jsonl"; echo '{}' >"$f"
out="$(CLAUDE_CONFIG_DIR="$tmp/claude" bash "$k/skills/retro/scripts/sessions.sh" --repo "$m" --from 2000-01-01 2>/dev/null)"
contains "retro finds a .worktrees/ session without --siblings" "$f" "$out"

[ "$fails" -eq 0 ] || exit 1
exit 0
