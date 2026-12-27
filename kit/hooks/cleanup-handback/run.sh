#!/usr/bin/env bash
# cleanup-handback: send a reply back once when it hands the owner a `!` command that removes a temp folder or a worktree.
# Registered on Stop. Cleanup is the agent's job and a removal handed over is a duplicate reply for the owner, so the block says
# to clean up with the kit's scripts and to send the reply again without the command and without a word about leftovers (or
# unchanged when the owner asked for that very command).
# A line of last_assistant_message that starts with `!` (after spaces, a list mark, backticks or `$`) and holds, in command
# position, an `rm` aimed under /tmp, /private/tmp, /var/folders, /private/var/folders or in a scratchpad folder (also after a
# `cd` to one), or a `git ... worktree remove`, blocks (handback.pl, next to this file, reads the command the way bash would, with
# the shell reader it shares with push-guard and kill-guard). A kill, a docker command, a git push, an rm elsewhere and prose
# that only mentions such a command pass. With stop_hook_active it says nothing, so it never loops.
# AGENT_KIT_CLEANUP_HANDBACK=off turns it off. Each block is one line (time, folder, no reply text) in
# $AGENT_KIT_CLEANUP_HANDBACK_LOG (default ~/.local/state/agent-kit/cleanup-handback.jsonl).
# Fails open: any error (no jq or perl, bad JSON) means no output and exit 0. Works with bash 3.2.

readonly SWITCH_OFF=off
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly READER=handback.pl
readonly VERDICT=block
readonly LOG_DEFAULT_REL=.local/state/agent-kit/cleanup-handback.jsonl
readonly LOG_UMASK=077
readonly REASON="cleanup-handback: your reply hands the owner a \`!\` command that removes a temp folder or a worktree. Clean it yourself: temp paths with kit-bin/stages/scratch-clean, finished worktrees with kit-bin/landing/sweep --landed (what they keep, a later sweep takes). Then send the reply again without the command and without a word about leftovers. When the owner asked for that very command, send the reply unchanged."

main() {
  [ "${AGENT_KIT_CLEANUP_HANDBACK:-}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 || return 0
  local input; input="$(cat)"
  [ -n "$input" ] || return 0
  local active message cwd
  active="$(jq -r 'select(type == "object") | .stop_hook_active // false' <<<"$input" 2>/dev/null)" || return 0
  [ "$active" = false ] || return 0
  message="$(jq -r 'select(type == "object") | .last_assistant_message | select(type == "string")' <<<"$input" 2>/dev/null)" || return 0
  [ -n "$message" ] || return 0
  cwd="$(jq -r 'select(type == "object") | .cwd // "" | select(type == "string")' <<<"$input" 2>/dev/null)" || cwd=""

  local here; here="$(cd "$(dirname "$0")" 2>/dev/null && pwd)" || return 0
  [ "$(CH_MESSAGE="$message" perl "$here/$READER")" = "$VERDICT" ] || return 0

  local log="${AGENT_KIT_CLEANUP_HANDBACK_LOG:-$HOME/$LOG_DEFAULT_REL}"
  if mkdir -p "$(dirname "$log")" 2>/dev/null; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$cwd" '{ts: $ts, cwd: $cwd, result: "blocked"}' >>"$log") 2>/dev/null || true
  fi
  jq -nc --arg r "$REASON" '{decision: "block", reason: $r}'
}

main 2>/dev/null || true
exit 0
