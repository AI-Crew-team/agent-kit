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
#   merge --expected-head SHA
#                 find the production merge with the reviewed SHA as its second parent and print `merged <commit>`.
#                 Exit 1 when there is no matching merge.
#   revert SHA    SHA is the merge commit of a release on the production branch. Print the commands that undo it on a new
#                 branch and merge that into the production branch, for the owner to run. Changes nothing.
#   create NAME ACCOUNT VISIBILITY
#                 print `none (plain git: no remote)`: this code host has no remote repository to make. Changes nothing, and
#                 adds no `origin`.
#   protect BRANCH...
#                 print `no host: BRANCH not protected` for each branch: plain git has no host to protect a branch on. Changes
#                 nothing, exit 0. No BRANCH is exit 2.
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

readonly MERGE_PARENT_COUNT=2
readonly MERGE_ARG_COUNT=2
readonly FULL_COMMIT_SHA='^([0-9a-f]{40}|[0-9a-f]{64})$'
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
readonly CMD_PROTECT="protect"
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
if [ "${1:-}" = merge ] && ! why="$(owner_word code-host "$@" 2>&1)"; then
  printf '%s: %s\n' "${0##*/}" "${why:-the owner must land}" >&2
  exit 1
fi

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
    d="$(git rev-parse --verify -q "$(ref "$dev")^{commit}")" || die "$(ref "$dev") is not a branch here"
    echo "  git merge --no-ff $d"
    [ "$remote" = "$NO_REMOTE" ] || echo "  git push origin $prod"
    ;;
  "$CMD_MERGE")
    [ "$#" -eq "$MERGE_ARG_COUNT" ] && [ "$1" = --expected-head ] &&
      [[ "$2" =~ $FULL_COMMIT_SHA ]] || die "usage: git.sh merge --expected-head SHA"
    prod="$(config "$ENV_PROD")"
    [ "$remote" = "$NO_REMOTE" ] || git fetch -q "$REMOTE" || die "git fetch origin failed" "$EXIT_FAILED"
    p="$(git rev-parse --verify -q "$(ref "$prod")^{commit}")" || die "$(ref "$prod") is not a branch here"
    merge="$(git rev-list --first-parent --min-parents="$MERGE_PARENT_COUNT" --max-parents="$MERGE_PARENT_COUNT" --parents "$p" |
      awk -v head="$2" '$3 == head && !found { print $1; found = 1 }')" ||
      die "could not read the production branch history" "$EXIT_FAILED"
    [ -n "$merge" ] || die "$(ref "$prod") does not have a merge commit for the reviewed head $2" "$EXIT_FAILED"
    echo "merged $merge"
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
  "$CMD_PROTECT")
    [ $# -ge 1 ] || die "protect needs at least one branch name"
    for b in "$@"; do echo "no host: $b not protected"; done
    ;;
  '') die "usage: git.sh open-item | open | merge --expected-head SHA | revert SHA | create NAME ACCOUNT VISIBILITY | protect BRANCH..." ;;
  *) die "unknown command '$cmd' (usage: git.sh open-item | open | merge --expected-head SHA | revert SHA | create NAME ACCOUNT VISIBILITY | protect BRANCH...)" ;;
esac
