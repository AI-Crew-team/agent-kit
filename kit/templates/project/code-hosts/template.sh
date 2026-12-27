#!/usr/bin/env bash
# code-hosts/template.sh: a stub code-host adapter to fill in for your project's code host. Copy it into your project,
# replace each command's body, and point the `code_host.*` keys in agent-kit.json at it (`bash scripts/code-host.sh open`).
# The contract is `project-adapter.md`. Until a command is filled in, it exits 2 and says it is not set up. An example filled
# in over one code host: `github.sh` next to this file. The kit's default, plain git with the owner: `git.sh`.
#
# Commands (a change request is the code host's request to merge one branch into another)
#   `open-item` and `open` read the title (first line) and the description from stdin (`kit-docs/change-requests.md`).
#   With no request open, both are required (exit 2, nothing pushed); with one open, new text replaces the old.
#   When they were written, print a line `text: written` before the link.
#
#   open-item     run from the item's branch (its integration branch): push it (never forced) and open a change request
#                 from it into the dev branch, then print its link. If one is open already, the push updates it: write the
#                 new text over its old, print its link and open nothing. A code host without change requests prints one line `none (<reason>)` instead.
#   open          open a change request from the dev branch into the production branch and print its link. If one is already
#                 open, write the new text over its old and print its link. The branches are `environments.dev.branch` and
#                 `environments.prod.branch` in agent-kit.json.
#   merge ID --expected-head SHA
#                 merge the open change request from the dev branch into the production branch as a merge commit (never a
#                 squash or a rebase). Exit non-zero when none is open.
#   revert SHA    SHA is the merge commit of a release on the production branch. Open a change request into the production
#                 branch that undoes it, and print its link. Change neither the production branch nor the caller's checkout.
#   create NAME ACCOUNT VISIBILITY
#                 make a new repository NAME in ACCOUNT on the code host and add it as the `origin` remote of the caller's
#                 repository. ACCOUNT is the account or organisation name, or the word `me` for the signed-in personal
#                 account. VISIBILITY is `private` or `public`. Never push. Exit 2, creating nothing, for another
#                 VISIBILITY or a missing argument. A code host without remotes prints one line `none (<reason>)` instead.
#
#   protect BRANCH...
#                 protect each branch on the code host: no force push, no deletion. Print `protected: BRANCH` for each. A branch
#                 that is already protected is not an error. Exit 2 for no BRANCH. A code host without protection prints
#                 `no host: BRANCH not protected` per branch.
#
# Exit codes
#   0  done.
#   1  the code host refused or failed, or there was nothing to merge.
#   2  it could not decide: no command or an unknown one, or a command that is not filled in yet.
#
# Never
#   Forces a push. Deletes a branch. Puts text from an argument into a shell command.
set -eu

readonly EXIT_USAGE=2
readonly CMD_OPEN_ITEM="open-item"
readonly CMD_OPEN="open"
readonly CMD_MERGE="merge"
readonly CMD_REVERT="revert"
readonly CMD_CREATE="create"
readonly CMD_PROTECT="protect"

die() { echo "code-host template.sh: $1" >&2; exit "$EXIT_USAGE"; }

not_set_up() { die "$1 is not set up: fill it in in $0"; }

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

case "${1:-}" in
  "$CMD_OPEN_ITEM") not_set_up "$CMD_OPEN_ITEM" ;;
  "$CMD_OPEN") not_set_up "$CMD_OPEN" ;;
  "$CMD_MERGE") not_set_up "$CMD_MERGE" ;;
  "$CMD_REVERT") not_set_up "$CMD_REVERT" ;;
  "$CMD_CREATE") not_set_up "$CMD_CREATE" ;;
  "$CMD_PROTECT") not_set_up "$CMD_PROTECT" ;;
  '') die "usage: template.sh open-item | open | merge ID --expected-head SHA | revert SHA | create NAME ACCOUNT VISIBILITY | protect BRANCH..." ;;
  *) die "unknown command '$1' (usage: template.sh open-item | open | merge ID --expected-head SHA | revert SHA | create NAME ACCOUNT VISIBILITY | protect BRANCH...)" ;;
esac
