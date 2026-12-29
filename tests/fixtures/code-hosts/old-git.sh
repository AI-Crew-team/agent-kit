#!/usr/bin/env bash
# code-hosts/git.sh: the default code-host adapter, plain git with the owner doing the merge. Copy it into your project as
# scripts/code-host.sh; the `code_host.*` keys in templates/project/agent-kit.json already point there. The contract is
# `project-adapter.md`. Use a code host's change requests by filling in `template.sh` (or `github.sh`) instead.
#
# What it does
#   Run it with `bash` from inside your project's git repository. The dev and production branches come from
#   `environments.dev.branch` and `environments.prod.branch` in the adapter. With a remote `origin` it compares and names
#   `origin/<branch>`, after a `git fetch origin`; without one, the local branches.
#
# Commands
#   open-item     print `none (plain git: ...)`: this code host has no change requests, so the owner reads the branch
#                 itself and `land` lands it on the dev branch as one squash commit. Changes nothing.
#   open          read the title (first line) and the description from stdin (`kit-docs/change-requests.md`) and print them,
#                 then print the commands that merge the dev branch into the production branch with a merge commit, for the
#                 owner to run. Changes nothing.
#   merge         check that the production branch now contains the dev branch, and print its head. Exit 1 when it does
#                 not yet: the owner has not run the commands `open` printed.
#   revert SHA    SHA is the merge commit of a release on the production branch. Print the commands that undo it on a new
#                 branch and merge that into the production branch, for the owner to run. Changes nothing.
#   create NAME ACCOUNT VISIBILITY
#                 print `none (plain git: no remote)`: this code host has no remote repository to make. Changes nothing, and
#                 adds no `origin`.
#
# The adapter (agent-kit.json)
#   `$AGENT_KIT_PROJECT` when it names a file, else `agent-kit.json` at the git toplevel, else `private/agent-kit.json`
#   in the main worktree (the folder holding the git common dir). Needs `jq`.
#
# Exit codes
#   0  done.
#   1  `merge`: the production branch does not contain the dev branch yet. Or a git command failed.
#   2  it could not decide: no command or an unknown one, a title or a description missing from `open`'s stdin, `open-item` from a detached HEAD, SHA missing, not hex or not on the production branch, `jq`
#      missing, a missing key in the adapter.
#
# Never
#   Pushes, merges, commits, or changes a branch, a ref or the caller's checkout. `merge` only fetches.
set -eu

readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly ADAPTER_NAME="agent-kit.json"
readonly PRIVATE_DIR="private"
readonly NEED_JQ="jq"
readonly REMOTE="origin"
readonly HAS_REMOTE=1
readonly NO_REMOTE=0
readonly ENV_DEV="dev"
readonly ENV_PROD="prod"
readonly CMD_OPEN_ITEM="open-item"
readonly CMD_OPEN="open"
readonly CMD_MERGE="merge"
readonly CMD_REVERT="revert"
readonly CMD_CREATE="create"
readonly SHA_PATTERN='^[0-9a-fA-F]{7,64}$'
readonly SHORT_SHA_LEN=12
readonly REVERT_BRANCH_PREFIX="revert-"
readonly MAINLINE_PARENT=1

die() { echo "code-host git.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }

config() {   # config KEY: the value of environments.<KEY>.branch from the adapter
  local top common file="" value
  if [ -n "${AGENT_KIT_PROJECT:-}" ] && [ -f "$AGENT_KIT_PROJECT" ]; then
    file="$AGENT_KIT_PROJECT"
  else
    top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"
    if [ -f "$top/$ADAPTER_NAME" ]; then
      file="$top/$ADAPTER_NAME"
    else
      common="$(git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || common=""
      if [ -n "$common" ] && [ -f "$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME" ]; then
        file="$(dirname "$common")/$PRIVATE_DIR/$ADAPTER_NAME"
      fi
    fi
  fi
  [ -n "$file" ] || die "environments.$1.branch: no agent-kit.json (not in AGENT_KIT_PROJECT, the git toplevel or private/)"
  command -v "$NEED_JQ" >/dev/null 2>&1 || die "jq is not installed (this script reads the adapter with it)"
  value="$(jq -r --arg k "$1" '.environments[$k].branch // empty' "$file" 2>/dev/null)" || value=""
  [ -n "$value" ] || die "environments.$1.branch is not set in $file"
  printf '%s\n' "$value"
}

need_text="stdin needs the title on the first line and the description after it (kit-docs/change-requests.md)"

# read_text: the change request's title and description from stdin into `title` and `body`, both empty when stdin gives
# nothing. Text without a title on its first line, or without a description after it, is exit 2.
read_text() {
  local raw=""
  [ -t 0 ] || raw="$(cat)"
  raw="${raw//$'\r'/}"
  title=""; body=""
  [[ "$raw" =~ [^[:space:]] ]] || return 0
  title="${raw%%$'\n'*}"
  [ "$title" = "$raw" ] || body="$(printf '%s\n' "${raw#*$'\n'}" | sed '/[^[:space:]]/,$!d')"
  [[ "$title" =~ [^[:space:]] && "$body" =~ [^[:space:]] ]] || die "$need_text"
}

remote="$NO_REMOTE"
if git remote get-url "$REMOTE" >/dev/null 2>&1; then remote="$HAS_REMOTE"; fi
ref() { if [ "$remote" = "$HAS_REMOTE" ]; then echo "$REMOTE/$1"; else echo "$1"; fi; }

cmd="${1:-}"
[ $# -eq 0 ] || shift
case "$cmd" in
  "$CMD_OPEN_ITEM")
    dev="$(config "$ENV_DEV")"
    branch="$(git symbolic-ref --short -q HEAD)" || die "HEAD is not on a branch; run open-item from the item's branch"
    echo "none (plain git: no change requests; read $branch, and land lands it on $dev as one squash commit)"
    ;;
  "$CMD_OPEN")
    dev="$(config "$ENV_DEV")"; prod="$(config "$ENV_PROD")"
    read_text
    [ -n "$title" ] || die "$need_text"
    printf '%s\n\n%s\n\ntext: written\n' "$title" "$body"
    echo "No change request on this code host. Merge by hand, then say \"merge\":"
    [ "$remote" = "$NO_REMOTE" ] || echo "  git fetch origin"
    echo "  git switch $prod"
    [ "$remote" = "$NO_REMOTE" ] || echo "  git pull --ff-only origin $prod"
    echo "  git merge --no-ff $(ref "$dev")"
    [ "$remote" = "$NO_REMOTE" ] || echo "  git push origin $prod"
    ;;
  "$CMD_MERGE")
    dev="$(config "$ENV_DEV")"; prod="$(config "$ENV_PROD")"
    [ "$remote" = "$NO_REMOTE" ] || git fetch -q "$REMOTE" || die "git fetch origin failed" "$EXIT_FAILED"
    d="$(git rev-parse --verify -q "$(ref "$dev")^{commit}")" || die "$(ref "$dev") is not a branch here"
    p="$(git rev-parse --verify -q "$(ref "$prod")^{commit}")" || die "$(ref "$prod") is not a branch here"
    git merge-base --is-ancestor "$d" "$p" ||
      die "$(ref "$prod") does not contain $(ref "$dev") yet: run the commands that 'open' printed" "$EXIT_FAILED"
    echo "merged: $(ref "$prod") at $p contains $(ref "$dev") at $d"
    ;;
  "$CMD_REVERT")
    [ $# -eq 1 ] || die "usage: git.sh revert SHA"
    [[ "$1" =~ $SHA_PATTERN ]] || die "SHA '$1' is not a hex commit id"
    prod="$(config "$ENV_PROD")"
    [ "$remote" = "$NO_REMOTE" ] || git fetch -q "$REMOTE" || die "git fetch origin failed" "$EXIT_FAILED"
    sha="$(git rev-parse --verify -q "$1^{commit}")" || die "$1 is not a commit here"
    p="$(git rev-parse --verify -q "$(ref "$prod")^{commit}")" || die "$(ref "$prod") is not a branch here"
    git merge-base --is-ancestor "$sha" "$p" || die "$1 is not on $(ref "$prod")"
    b="$REVERT_BRANCH_PREFIX${sha:0:$SHORT_SHA_LEN}"
    echo "Undo the release by hand, then merge the revert like a release:"
    [ "$remote" = "$NO_REMOTE" ] || echo "  git fetch origin"
    echo "  git switch -c $b $(ref "$prod")"
    echo "  git revert -m $MAINLINE_PARENT $sha"
    echo "  git switch $prod"
    [ "$remote" = "$NO_REMOTE" ] || echo "  git pull --ff-only origin $prod"
    echo "  git merge --no-ff $b"
    [ "$remote" = "$NO_REMOTE" ] || echo "  git push origin $prod"
    ;;
  "$CMD_CREATE") echo "none (plain git: no remote)" ;;
  '') die "usage: git.sh open-item | open | merge | revert SHA | create NAME ACCOUNT VISIBILITY" ;;
  *) die "unknown command '$cmd' (usage: git.sh open-item | open | merge | revert SHA | create NAME ACCOUNT VISIBILITY)" ;;
esac
