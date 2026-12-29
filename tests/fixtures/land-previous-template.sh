#!/usr/bin/env bash
# land.sh: merge a finished branch into the dev branch, but only after `playtest-verdict` says it is ready.
# Copy it into your project and point `land` in agent-kit.json at it.
#
# Setting for your project (change it here)
#   ITEM_BRANCH_PATTERN is an extended regular expression matched against the branch name. The item id is
#   the first group, in parentheses. The default matches `feature/12-login`: item 12. For ids like `ABC-12`, set
#   `^feature/([A-Z]+-[0-9]+)-`. Without a match, pass `--item N`.
ITEM_BRANCH_PATTERN='^feature/([0-9]+)-'
#
# What it does
#   Run it with `bash`, from the branch to land, inside a linked git worktree of the project (not from the dev branch).
#   1. Finds the item id N: from the branch name, or from `--item N`. An id is any string of letters, digits, `.`, `_`
#      and `-` (`12`, `ABC-12`); the handoff folder name starts with it as given.
#   2. Finds the handoff folder `<main folder>/<private_dir>/features/N-*/` and its `playtest.md`. `private_dir`
#      and the dev branch come from the adapter (`private_dir`, default `private`; `environments.dev.branch`,
#      default `main`). The adapter is `$AGENT_KIT_PROJECT` when it names a file, else `agent-kit.json` at the git
#      toplevel of the folder you run it in, else `private/agent-kit.json` in the main folder. Needs `jq` only when
#      an adapter exists.
#   3. Reads the branch tip (a commit sha) and runs `playtest-verdict --rev <sha> <playtest.md>`. The tool is
#      `$CLAUDE_CONFIG_DIR/kit-bin/gates/playtest-verdict`, else `$HOME/.claude/kit-bin/gates/playtest-verdict`. It prints which one it used.
#   4. If the verdict passes, merges exactly that sha into the dev branch with `git merge --no-ff`, in the main
#      folder. Git hooks run. A commit made on the branch after the verdict started is not merged. The merge message
#      ends with the trailer `Refs: #N` (`Refs: N` for an id that is not all digits), which `kit-bin/landing/landed-refs`
#      reads. A land command of your own that squashes must write the same trailer in the squash message.
#   5. Only with `--push`: runs `git push origin <dev branch>`.
#
# Arguments
#   --item N   the item id: letters, digits, `.`, `_` and `-` only. Use it when the branch name does not hold the id.
#   --push     push the dev branch to `origin` after the merge. Without it nothing leaves this machine.
#
# Exit codes
#   0  landed (merged, and pushed when --push was given).
#   1  refused or failed after looking: the verdict said no (exit 1 or 2; its own line is shown), the main folder
#      is dirty, the main folder is on another branch, the merge conflicted (it is aborted and the dev branch is
#      unchanged), or the push was rejected (the merge stays, on this machine only).
#   2  it could not decide: no playtest-verdict found, no playtest.md, more than one matching handoff folder,
#      no item id (use --item), an id with other characters, bad arguments, or you ran it from the dev branch.
#
# Refuses
#   A main folder with uncommitted or untracked files (ignored files do not count). A main folder that is not on
#   the dev branch. Running it from the dev branch. A missing playtest-verdict: it fails closed, it never lands without one.
#
# Never
#   Forces anything (no `--force`, no force push). Pushes without `--push`. Runs checkout, reset, stash or clean in the main
#   folder (a conflicting merge is undone with `git merge --abort`). Deletes a branch, a ref, a worktree or a remote
#   branch. Skips hooks (no `--no-verify`).
set -eu
export LC_COLLATE=C

die() { echo "land: $2" >&2; exit "$1"; }

item=""; push=""
while [ $# -gt 0 ]; do
  case "$1" in
    --item)
      [ $# -ge 2 ] || die 2 "--item needs an item id"
      item="$2"
      case "$item" in '' | *[!A-Za-z0-9._-]*) die 2 "--item must be letters, digits, '.', '_' and '-' only, got '$item'" ;; esac
      shift 2 ;;
    --push) push=1; shift ;;
    *) die 2 "unknown argument '$1' (usage: land.sh [--item N] [--push])" ;;
  esac
done

top="$(git rev-parse --show-toplevel 2>/dev/null)" || die 2 "not inside a git repository"
main="$(git worktree list --porcelain | sed -n '1s/^worktree //p')"
[ -n "$main" ] || die 2 "cannot find the main folder"

adapter=""
if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then
  adapter="$AGENT_KIT_PROJECT"
elif [ -f "$top/agent-kit.json" ]; then
  adapter="$top/agent-kit.json"
else
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
  if [ -n "$common" ] && [ -f "$(dirname "$common")/private/agent-kit.json" ]; then
    adapter="$(dirname "$common")/private/agent-kit.json"
  fi
fi
dev="main"; private="private"
if [ -n "$adapter" ]; then
  command -v jq >/dev/null 2>&1 || die 2 "jq is not installed (needed to read $adapter)"
  dev="$(jq -r '.environments.dev.branch // "main"' "$adapter")"
  private="$(jq -r '.private_dir // "private"' "$adapter")"
fi

branch="$(git symbolic-ref --short -q HEAD)" || die 2 "HEAD is not on a branch; run land.sh from the branch to land"
[ "$branch" != "$dev" ] || die 2 "you are on the dev branch '$dev'; run land.sh from the branch to land"

if [ -z "$item" ]; then
  if [[ "$branch" =~ $ITEM_BRANCH_PATTERN ]]; then item="${BASH_REMATCH[1]}"; fi
  [ -n "$item" ] || die 2 "cannot read an item id from the branch '$branch'; pass --item N"
fi

folder=""; found=0
for d in "$main/$private/features/$item"-*; do
  [ -d "$d" ] || continue
  found=$((found + 1)); folder="$folder $(basename "$d")"
done
[ "$found" -gt 0 ] || die 2 "no handoff folder $main/$private/features/$item-*/ with a playtest.md"
[ "$found" -eq 1 ] || die 2 "more than one handoff folder for item $item:$folder"
playtest="$main/$private/features/${folder# }/playtest.md"
[ -f "$playtest" ] || die 2 "no playtest.md at $main/$private/features/${folder# }/playtest.md"

kitbin=""
for c in "${CLAUDE_CONFIG_DIR:-}" "$HOME/.claude"; do
  if [ -n "$c" ] && [ -x "$c/kit-bin/gates/playtest-verdict" ]; then kitbin="$c/kit-bin"; break; fi
done
[ -n "$kitbin" ] || die 2 "playtest-verdict not found in \$CLAUDE_CONFIG_DIR/kit-bin or \$HOME/.claude/kit-bin; not landing without it"

if [ -n "$push" ]; then
  git -C "$main" remote get-url origin >/dev/null 2>&1 || die 2 "--push given, but the project has no remote named origin"
fi

main_ready() {
  local on
  on="$(git -C "$main" symbolic-ref --short -q HEAD)" || on="(detached)"
  [ "$on" = "$dev" ] || die 1 "the main folder $main is on '$on', not the dev branch '$dev'; not switching it"
  [ -z "$(git -C "$main" status --porcelain)" ] || die 1 "the main folder $main is dirty (uncommitted or untracked files); not touching it"
}
main_ready

sha="$(git rev-parse --verify HEAD)"
echo "land: using $kitbin/playtest-verdict for item $item at $sha"
verdict=0
"$kitbin/playtest-verdict" --rev "$sha" "$playtest" || verdict=$?
[ "$verdict" -eq 0 ] || die 1 "playtest-verdict said no (exit $verdict); nothing merged"

main_ready
case "$item" in *[!0-9]*) refs="Refs: $item" ;; *) refs="Refs: #$item" ;; esac
if ! git -C "$main" merge --no-ff -m "Merge $branch into $dev (item $item)" -m "$refs" "$sha"; then
  git -C "$main" merge --abort >/dev/null 2>&1 || true
  die 1 "the merge into '$dev' failed; it was aborted and '$dev' is unchanged"
fi
echo "land: merged $branch ($sha) into $dev"

if [ -n "$push" ]; then
  git -C "$main" push origin "$dev" || die 1 "push to origin failed; the merge is local only, '$dev' is ahead of origin"
  echo "land: pushed $dev to origin"
fi
