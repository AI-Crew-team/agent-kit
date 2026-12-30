#!/usr/bin/env bash
# land.sh: land a finished branch on the dev branch as one squash commit, but only after `playtest-verdict` says it is ready.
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
#      `kit-bin/gates/playtest-verdict` in `$CLAUDE_CONFIG_DIR`, else in `$HOME/.claude`, the Codex or Grok home, or `$HOME/.gemini/config`. It prints which one it used.
#   4. If the verdict passes, composes the squash commit's message with `kit-bin/landing/landing-message` from the item's change
#      request: the title as the subject, a summary of the description as the body, and the trailer `Refs: #N` (`Refs: N`
#      for an id that is not all digits), which `kit-bin/landing/landed-refs` reads. The change request is found through
#      `kit-bin/host/code-host find <branch>` (the project's code-host driver: the open change request from the branch). A
#      project whose code host has no change requests (the `git` driver) keeps the text /playtest wrote in
#      `<handoff folder>/change-request.md` (title on the first line, a blank line, the description); land.sh reads
#      that file when the host gives no change request. With neither, or with a message `landing-message` refuses (no
#      Conventional Commits title, no description), land.sh exits 1 before it calls catch-up, lands nothing and says
#      what is missing. Then it hands the landing to
#      `kit-bin/landing/catch-up <dev branch> --land squash --item N --message-file FILE`, run from the work branch's worktree.
#      catch-up merges the dev branch into the branch (a conflict stays in that merge, in the work worktree, and land.sh
#      exits with catch-up's code, 3), takes the land lock, runs only the checks the check ledger has no pass for, lands
#      ONE commit on the dev branch (one parent, the checked tree, the composed message), and then removes the work
#      worktree (catch-up names the landed branch and commit to `sweep`, which takes it, if the adapter names a dev branch). A main folder with uncommitted files follows file by file and keeps them. The project's
#      `commit-msg` hook runs on the landing message first, as for any commit (a hook that refuses stops the landing, and
#      what it leaves in a copy of the message is landed); `pre-commit` and `pre-merge-commit` do not run on this path,
#      because catch-up already ran the project's check on exactly the tree it lands.
#      When `AGENT_KIT_CATCH_UP` is set, catch-up already merged, locked and checked, and called this script as the
#      project's `land` command: then land.sh only gates (the main folder must be clean) and squashes that exact sha
#      into the dev branch with `git merge --squash` and one `git commit -F` (hooks run), in the main folder, with the
#      same message. A commit made on the branch after the verdict started is not landed.
#   5. Only with `--push`: runs `git push origin <dev branch>`.
#
# Arguments
#   --item N   the item id: letters, digits, `.`, `_` and `-` only. Use it when the branch name does not hold the id.
#   --push     push the dev branch to `origin` after the landing. Without it nothing leaves this machine.
#
# Exit codes
#   0  landed (squashed, and pushed when --push was given).
#   1  refused or failed after looking: the verdict said no (exit 1 or 2; its own line is shown), the main folder
#      is on another branch (or, with AGENT_KIT_CATCH_UP set, dirty), no change request, or a message `landing-message`
#      refuses (nothing lands), catch-up's check was red or its landing failed (catch-up's own code, 1), or the push was
#      rejected (the landing stays, on this machine only).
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
#   folder. Deletes a branch, a ref or a remote branch (catch-up removes the landed work worktree, and its `sweep --branches` the merged branch, never in a project whose adapter names no dev branch). Uses
#   `--no-verify`. Hooks: see step 4 for which run on each path.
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
readonly VERDICT_TOOL="gates/playtest-verdict"
readonly CATCH_UP_TOOL="landing/catch-up"
readonly CATCH_UP_LAND_MODE="squash"
readonly FLAG_MESSAGE_FILE="--message-file"
readonly MESSAGE_TOOL="landing/landing-message"
readonly CODE_HOST_TOOL="host/code-host"
readonly CODE_HOST_FIND="find"
readonly MESSAGE_FROM_FILE="--file"
readonly CR_FILE="change-request.md"
readonly REMOTE="origin"
readonly DETACHED="(detached)"

die() { echo "land: $2" >&2; exit "$1"; }

# A landing in a headless loop is refused. In a Codex, Grok or Antigravity session the kit's owner-word reads whether the owner
# typed the word there; without the kit it is refused too. Every kit found is asked and each has to agree: a folder that the
# command names in a variable adds a check and takes none away. The tool is found by its process as well as its variables.
# account_home: the account's own folder, whatever HOME and PATH say. ~ alone follows HOME in some versions of bash, ~NAME in none.
account_home() {
  local id=/usr/bin/id name account=""
  [ -x "$id" ] || id=id
  name="$("$id" -un 2>/dev/null)" || name=""
  case "$name" in ''|*[!A-Za-z0-9._-]*) ;; *) eval "account=~$name" ;; esac
  case "$account" in /*) printf '%s' "$account" ;; *) printf '%s' "$HOME" ;; esac
}
agent_above() {
  local p="$$" line name
  while [ "$p" -gt 1 ]; do
    line="$(ps -o ppid=,args= -p "$p" 2>/dev/null)" && [ -n "$line" ] || return 0   # cannot tell: as if there is one
    read -r p name <<<"$line"
    set -f
    # shellcheck disable=SC2086  # the words of the command line
    set -- $name
    set +f
    case "${1:-}" in */claude/versions/*) return 1 ;; esac
    for name in "${1:-}" "${2:-}"; do
      case "${name##*/}" in claude) return 1 ;; codex|codex.js|grok|agy) return 0 ;; esac   # Claude Code has its own hook
    done
  done
  return 1
}
owner_word() {   # owner_word COMMAND [ARGS...]
  local home account dir seen=" "
  account="$(account_home)"
  for home in "$account/.claude" "$account/.codex" "$account/.grok" "$account/.gemini/config" "${CLAUDE_CONFIG_DIR:-}" \
      "${CODEX_HOME:-$HOME/.codex}" "${GROK_HOME:-$HOME/.grok}" "$HOME/.claude" "$HOME/.gemini/config"; do
    [ -n "$home" ] && [ -x "$home/kit-bin/landing/owner-word" ] || continue
    dir="$(cd -P "$home/kit-bin/landing" && pwd -P)" || continue
    case "$seen" in *" $dir "*) continue ;; esac
    seen="$seen$dir "
    "$home/kit-bin/landing/owner-word" "$@" || return 1
  done
  [ "$seen" = " " ] || return 0
  [ "${AGENT_KIT_LOOP:-}" = 1 ] || [ "${GROK_AGENT:-}" = 1 ] || [ -n "${CODEX_THREAD_ID:-}${CODEX_SANDBOX:-}${GROK_SESSION_ID:-}${ANTIGRAVITY_CONVERSATION_ID:-}" ] || agent_above || return 0
  echo "the owner must land outside Codex, Grok, Antigravity and the headless loop (no kit here that can read the owner's word, and an agent runs this or ps cannot show that none does)" >&2
  return 1
}
why="$(owner_word ./land.sh "$@" 2>&1)" || die "$EXIT_REFUSED" "${why:-the owner must land}"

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
for c in "${CLAUDE_CONFIG_DIR:-}" "$HOME/$DEFAULT_CONFIG_DIR" "${CODEX_HOME:-$HOME/.codex}" "${GROK_HOME:-$HOME/.grok}" "$HOME/.gemini/config"; do
  if [ -n "$c" ] && [ -x "$c/$KIT_BIN_DIR/$VERDICT_TOOL" ]; then kitbin="$c/$KIT_BIN_DIR"; break; fi
done
[ -n "$kitbin" ] || die "$EXIT_USAGE" "playtest-verdict not found in the kit-bin of \$CLAUDE_CONFIG_DIR, \$HOME/.claude, the Codex or the Grok home, or \$HOME/.gemini/config; not landing without it"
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
[ "$verdict" -eq 0 ] || die "$EXIT_REFUSED" "playtest-verdict said no (exit $verdict); nothing landed"

main_ready

# The squash commit's message: the item's change request, through landing-message. Nothing lands without it.
[ -x "$kitbin/$MESSAGE_TOOL" ] || die "$EXIT_USAGE" "$MESSAGE_TOOL not found in $kitbin; not landing without it (update the kit)"
msgfile="$(mktemp)"
trap 'rm -f "$msgfile"' EXIT
crfile="$main/$private/$FEATURES_DIR/${folder# }/$CR_FILE"
cr=""
if [ -x "$kitbin/$CODE_HOST_TOOL" ]; then
  cr="$("$kitbin/$CODE_HOST_TOOL" "$CODE_HOST_FIND" "$branch" 2>/dev/null | head -n 1)" || cr=""
fi
msgrc=0
if [ -n "$cr" ]; then
  msgout="$("$kitbin/$MESSAGE_TOOL" "$cr" "$FLAG_ITEM" "$item" 2>&1 >"$msgfile")" || msgrc=$?
elif [ -f "$crfile" ]; then
  msgout="$("$kitbin/$MESSAGE_TOOL" "$MESSAGE_FROM_FILE" "$crfile" "$FLAG_ITEM" "$item" 2>&1 >"$msgfile")" || msgrc=$?
else
  die "$EXIT_REFUSED" "no change request for $branch: the code host gives none and $crfile does not exist; /playtest writes it. To write it by hand: the first line is the title as a Conventional Commits header (type(scope): text), then a blank line, then the description with its Why and What changes parts. Nothing landed"
fi
[ "$msgrc" -eq 0 ] || die "$EXIT_REFUSED" "the landing message is refused, nothing landed: $msgout"
if [ -z "${AGENT_KIT_CATCH_UP:-}" ]; then
  echo "land: handing the landing to catch-up"
  crc=0
  "$kitbin/$CATCH_UP_TOOL" "$dev" --land "$CATCH_UP_LAND_MODE" "$FLAG_ITEM" "$item" "$FLAG_MESSAGE_FILE" "$msgfile" || crc=$?
  [ "$crc" -eq 0 ] || exit "$crc"
  echo "land: landed $branch into $dev"
  if [ -n "$push" ]; then
    git -C "$main" push "$REMOTE" "$dev" || die "$EXIT_REFUSED" "push to origin failed; the landing is local only, '$dev' is ahead of origin"
    echo "land: pushed $dev to origin"
  fi
  exit 0
fi
if ! git -C "$main" merge --squash "$sha" >/dev/null; then
  die "$EXIT_REFUSED" "the squash of $branch into '$dev' failed; '$dev' has no new commit (check the main folder's status)"
fi
if ! git -C "$main" commit -q -F "$msgfile"; then
  die "$EXIT_REFUSED" "the commit on '$dev' failed (a hook?); the squashed files stay staged in $main, and '$dev' has no new commit. Undo them with: git -C $main reset --merge"
fi
echo "land: squashed $branch ($sha) into $dev"

if [ -n "$push" ]; then
  git -C "$main" push "$REMOTE" "$dev" || die "$EXIT_REFUSED" "push to origin failed; the landing is local only, '$dev' is ahead of origin"
  echo "land: pushed $dev to origin"
fi
