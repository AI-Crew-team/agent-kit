#!/usr/bin/env bash
# cleanup-handback: send a reply back once when it hands the owner a `!` command that removes a temp folder or a worktree, when
# the session still has a server or Docker object running that it recorded and did not keep, or when the reply asks the owner for a
# yes to stop something. Registered on Stop. Cleanup is the agent's job, and a removal handed over or a question about it is a
# duplicate reply for the owner.
# A line of last_assistant_message that starts with `!` (after spaces, a list mark, backticks or `$`) and holds, in command
# position, an `rm` aimed under /tmp, /private/tmp, /var/folders, /private/var/folders or in a scratchpad folder (also after a
# `cd` to one), or a `git ... worktree remove`, blocks (handback.pl, next to this file, reads the command the way bash would, with
# the shell reader it shares with push-guard and kill-guard). The block says to clean up with the kit's scripts and to send the
# reply again without the command and without a word about leftovers (or unchanged when the owner asked for that very command). A
# kill, a docker command, a git push, an rm elsewhere and prose that only mentions such a command pass.
# Still running: rows the session recorded with `kit-bin/stages/started add --session` that are alive and not kept (`started keep`
# lasts 4 hours) block once. The reason lists them and says to run `started stop --session`, or `started keep --session --why` when
# the work still needs them, and to send the reply again without a word about it. Gone, reused and unknown rows (docker not
# answering) and item rows never block. Docker is asked only when a Docker row is recorded, for at most 2 seconds.
# Asks for a yes: a reply that asks the owner to approve stopping or removing a process, server, container or the like (ask.pl, next
# to this file) blocks once. What the session started needs no yes, and a refused command is not the owner's no.
# With stop_hook_active it says nothing, so it never loops.
# AGENT_KIT_CLEANUP_HANDBACK=off turns it off. Each block is one line (time, folder, which reason, no reply text) in
# $AGENT_KIT_CLEANUP_HANDBACK_LOG (default ~/.local/state/agent-kit/cleanup-handback.jsonl).
# Fails open: any error (no jq or perl, bad JSON) means no output and exit 0. Works with bash 3.2.

readonly SWITCH_OFF=off
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly READER=handback.pl
readonly ASK_READER=ask.pl
readonly STARTED_REL=../../bin/stages/started
readonly VERDICT=block
readonly ASK_VERDICT=ask
readonly LOG_DEFAULT_REL=.local/state/agent-kit/cleanup-handback.jsonl
readonly STARTED_DEFAULT_REL=.local/state/agent-kit/started.tsv
readonly LOG_UMASK=077
readonly DOCKER_SECONDS=2
readonly STARTED_SECONDS=4
readonly LIST_COLUMNS=4
readonly REASON_TEMP="cleanup-handback: your reply hands the owner a \`!\` command that removes a temp folder or a worktree. Clean it yourself: temp paths with kit-bin/stages/scratch-clean, finished worktrees with kit-bin/landing/sweep --landed (what they keep, a later sweep takes). Then send the reply again without the command and without a word about leftovers. When the owner asked for that very command, send the reply unchanged."
readonly REASON_ASK="cleanup-handback: your reply asks the owner for a yes to stop or remove something. What this session started needs no yes, and a refused command is not the owner's no. Stop it yourself with kit-bin/stages/started stop --session (or kill PID for a process you started), then send the reply again without the question. When this session did not start it, or you do not know where it came from, send the reply unchanged."
readonly REASON_RUNNING_HEAD="cleanup-handback: this session still has these running, and you recorded them:"
readonly REASON_RUNNING_TAIL="When the work that needed them is done, run kit-bin/stages/started stop --session. When the work still goes on or the owner asked to keep them open, run kit-bin/stages/started keep --session --why TEXT. Then send the reply again without a word about it."

# running SESSION: the session's recorded rows that are alive and not kept, one line each, empty when none or when it cannot tell.
running() {
  local rows_file="${AGENT_KIT_STARTED_FILE:-$HOME/$STARTED_DEFAULT_REL}" here started lines
  [ -n "$1" ] && [ -f "$rows_file" ] && grep -qF -- "$1" "$rows_file" 2>/dev/null || return 0
  here="$(cd "$(dirname "$0")" 2>/dev/null && pwd)" || return 0
  started="$here/$STARTED_REL"
  [ -f "$started" ] || return 0
  lines="$(AGENT_KIT_SESSION_ID="$1" AGENT_KIT_DOCKER_TIMEOUT="$DOCKER_SECONDS" perl -e 'alarm shift; exec @ARGV or exit 1' "$STARTED_SECONDS" bash "$started" list --session --pending 2>/dev/null)" || return 0
  awk -F'\t' -v want="$LIST_COLUMNS" 'NF >= want { print "- " $1 " " $3 }' <<<"$lines"
}

main() {
  [ "${AGENT_KIT_CLEANUP_HANDBACK:-}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 || return 0
  local input; input="$(cat)"
  [ -n "$input" ] || return 0
  local active message cwd sid
  active="$(jq -r 'select(type == "object") | .stop_hook_active // false' <<<"$input" 2>/dev/null)" || return 0
  [ "$active" = false ] || return 0
  message="$(jq -r 'select(type == "object") | .last_assistant_message | select(type == "string")' <<<"$input" 2>/dev/null)" || message=""
  cwd="$(jq -r 'select(type == "object") | .cwd // "" | select(type == "string")' <<<"$input" 2>/dev/null)" || cwd=""
  sid="$(jq -r 'select(type == "object") | .session_id // "" | select(type == "string")' <<<"$input" 2>/dev/null)" || sid=""

  local here; here="$(cd "$(dirname "$0")" 2>/dev/null && pwd)" || return 0
  local reason="" why="" lines
  if [ -n "$message" ] && [ "$(CH_MESSAGE="$message" perl "$here/$READER")" = "$VERDICT" ]; then reason="$REASON_TEMP"; why=temp
  else
    lines="$(running "$sid")"
    if [ -n "$lines" ]; then reason="$REASON_RUNNING_HEAD"$'\n'"$lines"$'\n'"$REASON_RUNNING_TAIL"; why=running
    elif [ -n "$message" ] && [ "$(CH_MESSAGE="$message" perl "$here/$ASK_READER")" = "$ASK_VERDICT" ]; then reason="$REASON_ASK"; why=ask; fi
  fi
  [ -n "$reason" ] || return 0

  local log="${AGENT_KIT_CLEANUP_HANDBACK_LOG:-$HOME/$LOG_DEFAULT_REL}"
  if mkdir -p "$(dirname "$log")" 2>/dev/null; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$cwd" --arg why "$why" '{ts: $ts, cwd: $cwd, result: "blocked", reason: $why}' >>"$log") 2>/dev/null || true
  fi
  jq -nc --arg r "$reason" '{decision: "block", reason: $r}'
}

main 2>/dev/null || true
exit 0
