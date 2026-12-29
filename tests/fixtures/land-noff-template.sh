#!/usr/bin/env bash
# land.sh: merge a finished branch into the dev branch, but only after `playtest-verdict` says it is ready.
# Copy it into your project and point `land` in agent-kit.json at it.
#
# Setting for your project (change it here)
#   ITEM_BRANCH_PATTERN is an extended regular expression matched against the branch name. The item id is
#   the first group, in parentheses. The default reads the kit's branch rule `<type>/<id>-<slug>`: `feat/12-login`
#   is item 12, `fix/ABC-12-crash` is item ABC-12 (a key in capitals), and an older `feature/12-login` still works.
#   Without a match, pass `--item N`.
ITEM_BRANCH_PATTERN='^[a-z]+/([0-9]+|[A-Z][A-Z0-9]*-[0-9]+)-'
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
#   4. If the verdict passes, hands the landing to `kit-bin/landing/catch-up <dev branch> --land noff --item N`, run from
#      the work branch's worktree. catch-up merges the dev branch into the branch (a conflict stays in that merge, in the
#      work worktree, and land.sh exits with catch-up's code, 3), takes the land lock, runs only the checks the check
#      ledger has no pass for, merges the branch into the dev branch with `--no-ff`, and then removes the work
#      worktree (the branch stays). A main folder with uncommitted files follows file by file and keeps them. The merge
#      message ends with the trailer `Refs: #N` (`Refs: N` for an id that is not all digits), which `kit-bin/landing/landed-refs`
#      reads. A land command of your own that squashes must write the same trailer in the squash message.
#      When `AGENT_KIT_CATCH_UP` is set, catch-up already merged, locked and checked, and called this script as the
#      project's `land` command: then land.sh only gates (the main folder must be clean) and merges that exact sha with
#      `git merge --no-ff`, in the main folder. A commit made on the branch after the verdict started is not merged.
#   5. Only with `--push`: runs `git push origin <dev branch>`.
#
# Arguments
#   --item N   the item id: letters, digits, `.`, `_` and `-` only. Use it when the branch name does not hold the id.
#   --push     push the dev branch to `origin` after the merge. Without it nothing leaves this machine.
#
# Exit codes
#   0  landed (merged, and pushed when --push was given).
#   1  refused or failed after looking: the verdict said no (exit 1 or 2; its own line is shown), the main folder
#      is on another branch (or, with AGENT_KIT_CATCH_UP set, dirty), catch-up's check was red or its merge failed
#      (catch-up's own code, 1), or the push was rejected (the merge stays, on this machine only).
#   3  catch-up found a conflict merging the dev branch into the branch: it waits in the work worktree.
#   4  catch-up could not take the land lock, or the dev branch kept moving.
#   2  it could not decide: no playtest-verdict or catch-up found, no playtest.md, more than one matching handoff
#      folder, no item id (use --item), an id with other characters, bad arguments, or you ran it from the dev branch.
#
# Refuses
#   A main folder that is not on the dev branch. A main folder with uncommitted or untracked files, only when
#   AGENT_KIT_CATCH_UP is set. Running it from the dev branch. A missing playtest-verdict: it fails closed, it never lands
#   without one.
#
# Never
#   Forces anything (no `--force`, no force push). Pushes without `--push`. Runs checkout, reset, stash or clean in the main
#   folder. Deletes a branch, a ref or a remote branch (catch-up removes only the landed work worktree). Skips hooks (no
#   `--no-verify`).
set -eu
export LC_COLLATE=C

readonly EXIT_REFUSED=1
readonly EXIT_USAGE=2
readonly FLAG_ITEM="--item"
readonly FLAG_PUSH="--push"
readonly FLAG_WITH_VALUE=2
readonly ADAPTER_NAME="agent-kit.json"
readonly DEFAULT_PRIVATE_DIR="private"
readonly DEFAULT_DEV_BRANCH="main"
readonly NEED_JQ="jq"
readonly FEATURES_DIR="features"
readonly PLAYTEST_FILE="playtest.md"
readonly KIT_BIN_DIR="kit-bin"
readonly DEFAULT_CONFIG_DIR=".claude"
readonly VERDICT_TOOL="playtest-verdict"
readonly CATCH_UP_TOOL="catch-up"
readonly CATCH_UP_LAND_MODE="noff"
readonly REMOTE="origin"
readonly DETACHED="(detached)"

die() { echo "land: $2" >&2; exit "$1"; }

item=""; push=""
while [ $# -gt 0 ]; do
  case "$1" in
    "$FLAG_ITEM")
      [ $# -ge "$FLAG_WITH_VALUE" ] || die "$EXIT_USAGE" "--item needs an item id"
      item="$2"
      case "$item" in '' | *[!A-Za-z0-9._-]*) die "$EXIT_USAGE" "--item must be letters, digits, '.', '_' and '-' only, got '$item'" ;; esac
      shift "$FLAG_WITH_VALUE" ;;
    "$FLAG_PUSH") push=1; shift ;;
    *) die "$EXIT_USAGE" "unknown argument '$1' (usage: land.sh [--item N] [--push])" ;;
  esac
done

top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "$EXIT_USAGE" "not inside a git repository"
main="$(git worktree list --porcelain | sed -n '1s/^worktree //p')"
[ -n "$main" ] || die "$EXIT_USAGE" "cannot find the main folder"

adapter=""
if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then
  adapter="$AGENT_KIT_PROJECT"
elif [ -f "$top/$ADAPTER_NAME" ]; then
  adapter="$top/$ADAPTER_NAME"
else
  common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
  if [ -n "$common" ] && [ -f "$(dirname "$common")/$DEFAULT_PRIVATE_DIR/$ADAPTER_NAME" ]; then
    adapter="$(dirname "$common")/$DEFAULT_PRIVATE_DIR/$ADAPTER_NAME"
  fi
fi
dev="$DEFAULT_DEV_BRANCH"; private="$DEFAULT_PRIVATE_DIR"
if [ -n "$adapter" ]; then
  command -v "$NEED_JQ" >/dev/null 2>&1 || die "$EXIT_USAGE" "jq is not installed (needed to read $adapter)"
  dev="$(jq -r --arg d "$DEFAULT_DEV_BRANCH" '.environments.dev.branch // $d' "$adapter")"
  private="$(jq -r --arg d "$DEFAULT_PRIVATE_DIR" '.private_dir // $d' "$adapter")"
fi

branch="$(git symbolic-ref --short -q HEAD)" || die "$EXIT_USAGE" "HEAD is not on a branch; run land.sh from the branch to land"
[ "$branch" != "$dev" ] || die "$EXIT_USAGE" "you are on the dev branch '$dev'; run land.sh from the branch to land"

if [ -z "$item" ]; then
  if [[ "$branch" =~ $ITEM_BRANCH_PATTERN ]]; then item="${BASH_REMATCH[1]}"; fi
  [ -n "$item" ] || die "$EXIT_USAGE" "cannot read an item id from the branch '$branch'; pass --item N"
fi

folder=""; found=0
for d in "$main/$private/$FEATURES_DIR/$item"-*; do
  [ -d "$d" ] || continue
  found=$((found + 1)); folder="$folder $(basename "$d")"
done
[ "$found" -gt 0 ] || die "$EXIT_USAGE" "no handoff folder $main/$private/$FEATURES_DIR/$item-*/ with a $PLAYTEST_FILE"
[ "$found" -eq 1 ] || die "$EXIT_USAGE" "more than one handoff folder for item $item:$folder"
playtest="$main/$private/$FEATURES_DIR/${folder# }/$PLAYTEST_FILE"
[ -f "$playtest" ] || die "$EXIT_USAGE" "no $PLAYTEST_FILE at $playtest"

kitbin=""
for c in "${CLAUDE_CONFIG_DIR:-}" "$HOME/$DEFAULT_CONFIG_DIR"; do
  if [ -n "$c" ] && [ -x "$c/$KIT_BIN_DIR/$VERDICT_TOOL" ]; then kitbin="$c/$KIT_BIN_DIR"; break; fi
done
[ -n "$kitbin" ] || die "$EXIT_USAGE" "playtest-verdict not found in \$CLAUDE_CONFIG_DIR/kit-bin or \$HOME/.claude/kit-bin; not landing without it"
if [ -z "${AGENT_KIT_CATCH_UP:-}" ]; then
  [ -x "$kitbin/$CATCH_UP_TOOL" ] || die "$EXIT_USAGE" "catch-up not found in $kitbin; not landing without it (update the kit)"
fi

if [ -n "$push" ]; then
  git -C "$main" remote get-url "$REMOTE" >/dev/null 2>&1 || die "$EXIT_USAGE" "--push given, but the project has no remote named origin"
fi

main_ready() {
  local on
  on="$(git -C "$main" symbolic-ref --short -q HEAD)" || on="$DETACHED"
  [ "$on" = "$dev" ] || die "$EXIT_REFUSED" "the main folder $main is on '$on', not the dev branch '$dev'; not switching it"
  # catch-up follows a dirty main folder file by file; the gate-and-merge path (catch-up already ran) does not.
  [ -z "${AGENT_KIT_CATCH_UP:-}" ] || [ -z "$(git -C "$main" status --porcelain)" ] ||
    die "$EXIT_REFUSED" "the main folder $main is dirty (uncommitted or untracked files); not touching it"
}
main_ready

sha="$(git rev-parse --verify HEAD)"
echo "land: using $kitbin/$VERDICT_TOOL for item $item at $sha"
verdict=0
"$kitbin/$VERDICT_TOOL" --rev "$sha" "$playtest" || verdict=$?
[ "$verdict" -eq 0 ] || die "$EXIT_REFUSED" "playtest-verdict said no (exit $verdict); nothing merged"

main_ready
if [ -z "${AGENT_KIT_CATCH_UP:-}" ]; then
  echo "land: handing the landing to catch-up"
  crc=0
  "$kitbin/$CATCH_UP_TOOL" "$dev" --land "$CATCH_UP_LAND_MODE" "$FLAG_ITEM" "$item" || crc=$?
  [ "$crc" -eq 0 ] || exit "$crc"
  echo "land: landed $branch into $dev"
  if [ -n "$push" ]; then
    git -C "$main" push "$REMOTE" "$dev" || die "$EXIT_REFUSED" "push to origin failed; the merge is local only, '$dev' is ahead of origin"
    echo "land: pushed $dev to origin"
  fi
  exit 0
fi
case "$item" in *[!0-9]*) refs="Refs: $item" ;; *) refs="Refs: #$item" ;; esac
if ! git -C "$main" merge --no-ff -m "Merge $branch into $dev (item $item)" -m "$refs" "$sha"; then
  git -C "$main" merge --abort >/dev/null 2>&1 || true
  die "$EXIT_REFUSED" "the merge into '$dev' failed; it was aborted and '$dev' is unchanged"
fi
echo "land: merged $branch ($sha) into $dev"

if [ -n "$push" ]; then
  git -C "$main" push "$REMOTE" "$dev" || die "$EXIT_REFUSED" "push to origin failed; the merge is local only, '$dev' is ahead of origin"
  echo "land: pushed $dev to origin"
fi
