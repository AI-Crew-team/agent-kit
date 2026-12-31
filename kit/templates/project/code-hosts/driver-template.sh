#!/usr/bin/env bash
# code-hosts/driver-template.sh: a stub code-host driver to fill in for a host the kit has no driver for. /auto-ship,
# /approve-ship and kit-bin/host/cr-watch reach the host only through a driver. Copy this file into your project, fill in each
# command, and name it in agent-kit.json: `"code_host": { "driver": "bash scripts/code-host-driver.sh" }`. The kit runs it
# from the repository root with the command and its arguments appended. `kit-bin/host/code-host driver` shows which driver a
# repository gets.
#
# The contract, with every command's output and the snapshot's JSON, is `kit-docs/code-host-driver.md`. The kit's own
# drivers are worked examples: `kit-bin/host/code-host-github`, `kit-bin/host/code-host-gitlab`, and `kit-bin/host/code-host-git` for a
# host without change requests.
#
# Commands (CR is a change request's link or number)
#   info                   JSON: driver, change_requests, viewer, default_branch, merge_methods, closes
#   item N                 JSON: title, body, url, state (open or closed), author, written_by (owner, other or unknown:
#                          owner only when the signed-in account wrote the current text and nobody else edited it)
#   find BRANCH            the link of the open CR from BRANCH, or nothing
#   list BASE              the links of the open CRs into BASE, one per line, oldest first, drafts included
#   open BASE              stdin: title, then description. Push the branch (never forced), open or update the CR into BASE
#   snapshot CR            JSON: the CR's state, labels, created time, checks, talk (each entry with written_by) and threads
#   merge CR --method M [--message TEXT]   `merged <commit>` or `queued`
#   hold CR                `held` or `nothing to hold`
#   draft CR on|off        the link
#   label CR add|remove NAME   `labelled NAME` or `unlabelled NAME`; a repeat changes nothing
#   reply CR [THREAD]      stdin: the reply; prints its link
#   resolve CR THREAD      the thread's id
#   log CR CHECK           the failed part of the check's log
#   rerun CR CHECK         the link
#   branch NAME            JSON: protected, open, merged (head, base, merged_at, url); exit 3 without requests. Until it
#                          answers or exits 3, sweep keeps every branch
#   merged BASE SINCE      JSON: merged (branch, head, merged_at, url): every request merged into BASE after SINCE (UTC),
#                          all pages; exit 1 when the list is not whole; exit 3 without requests. Until it answers,
#                          sweep deletes only the branch a landing names
#
# Exit codes
#   0  done.  1  the host refused or failed.  2  bad arguments, or a CR, item or repository the host cannot find.
#   3  the host has no such thing.  Until a command is filled in, it exits 2 and says it is not set up.
#
# Never
#   Forces a push. Deletes a branch. Pushes the base branch. Merges past a rule. Puts text from an argument into a shell command.
set -eu

readonly EXIT_USAGE=2

die() { echo "code-host driver-template.sh: $1" >&2; exit "$EXIT_USAGE"; }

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
  info|item|find|list|open|snapshot|merge|hold|draft|reply|resolve|log|rerun|label|branch|merged) die "$1 is not set up: fill it in in $0" ;;
  '') die "usage: driver-template.sh COMMAND [ARGS...] (kit-docs/code-host-driver.md)" ;;
  *) die "unknown command '$1'" ;;
esac
