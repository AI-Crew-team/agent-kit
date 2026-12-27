#!/usr/bin/env bash
# kill-guard: deny killing processes by pattern; say nothing otherwise.
# Registered on PreToolUse for Bash, in every project. The owner's rule is "kill by PID, never by pattern": a pattern
# kill takes a process another session or the owner started. An agent stops the PID it started (kit-bin/stages/started, or a
# PID it recorded). It never answers "allow": auto mode's own review still sees every command.
#
# Denied, in command position only (kills.pl, next to this file, reads the command the way bash would, with the shell
# reader it shares with push-guard): `pkill`, `killall`, a `kill` whose targets come from a command substitution or from
# a pipe into `xargs` (`kill $(pgrep node)`, `pgrep -f x | xargs kill`, `lsof -ti :3000 | xargs kill`), a kill of a
# variable that the same command assigned from, looped over or read from pgrep, pidof, lsof or `ps | grep` (`pid=$(pgrep x);
# kill $pid`, `for p in $(pgrep x); do kill $p; done`, `pgrep x | while read p; do kill $p; done`), and a kill of every
# process or of the process group (`kill -1`, `kill -9 -1`, `kill 0`).
# Silent: a kill of listed PIDs (`kill 12345`, `kill -TERM 12345 678`), of a job (`kill %1`), of a PID in a variable
# with no such source in the command (`kill "$pid"`), or of a PID read from a file (`kill $(cat server.pid)`,
# `kill $(<server.pid)`, `xargs kill < server.pid`); `kit-bin/stages/started stop`; and any text that only mentions these words (quoted strings, commit
# messages, `grep pkill`, `echo`, heredoc bodies, `man pkill`, `which killall`).
# AGENT_KIT_KILL_GUARD=off turns it off. Each deny is appended to $AGENT_KIT_KILL_GUARD_LOG (default
# ~/.local/state/agent-kit/kill-guard.jsonl). No jq or perl installed, or bad JSON, means no output and exit 0.
# A command without the word "kill" in it ends in bash builtins (../push-guard/guard.sh): no program is started. Else the
# check runs under a deadline counted from the hook's start: when it does not finish, or a program in it cannot start or
# fails, the hook answers with a deny that says to run the command again by itself. That deny is made with builtins and is
# not logged. AGENT_KIT_GUARD_DEADLINE: see guard.sh.
# Works with bash 3.2.

HERE="${BASH_SOURCE[0]%/*}"
[ "$HERE" != "${BASH_SOURCE[0]}" ] || HERE=.
case "$HERE" in /*) ;; *) HERE="$PWD/$HERE" ;; esac
readonly HERE
# First, so that the deadline counts from the start.
# shellcheck source=../push-guard/guard.sh
source "$HERE/../push-guard/guard.sh" || exit 0

readonly SWITCH_OFF=off
readonly SWITCH_ON=on
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly READER=kills.pl
readonly LOG_DEFAULT_REL=.local/state/agent-kit/kill-guard.jsonl
readonly LOG_UMASK=077
readonly LOG_COMMAND_CHARS=200
readonly PRE_FILTER_WORD=kill
readonly WHAT_PATTERN="kills by pattern"
readonly WHAT_SEARCH="kills the PIDs a search or a pipe returned"
readonly WHAT_ALL="kills every process or the whole process group"
readonly RULE_PATTERN=pattern
readonly RULE_SEARCH=search
readonly RULE_ALL=all
readonly UNIT_SEP=$'\x1f'
# shellcheck disable=SC2016  # jq variables
readonly PAYLOAD_JQ='fromjson? | objects | select(.tool_name == "Bash") | . as $p | ($p.tool_input | objects | .command | strings) as $cmd
  | [(($p.cwd | strings) // ""), $cmd] | join("\u001f")'

# The full check of a command that says "kill": prints the deny, or nothing. It ends with status 0 only with a verdict
# (guard.sh): a program that cannot run or fails ends it with another one.
check() {
  local fields cmd="" cwd="" rule
  guard_rest || exit 1
  fields="$(jq -Rsr "$PAYLOAD_JQ" <<<"$GUARD_PAYLOAD")" || exit 1
  IFS="$UNIT_SEP" read -r -d '' cwd cmd <<<"$fields"
  while [[ "$cmd" == *$'\n' ]]; do cmd="${cmd%$'\n'}"; done
  [ -n "$cmd" ] || return 0

  rule="$(KG_CMD="$cmd" perl "$HERE/$READER")" || exit 1
  local what
  case "$rule" in
    "$RULE_PATTERN") what="$WHAT_PATTERN" ;;
    "$RULE_SEARCH") what="$WHAT_SEARCH" ;;
    "$RULE_ALL") what="$WHAT_ALL" ;;
    *) return 0 ;;
  esac

  local reason="kill-guard: this command ($what): ${cmd:0:LOG_COMMAND_CHARS}. Never kill by pattern or by a search result: it can take a process another session or the owner started. Find the PID you started (kit-bin/stages/started list --item N, or the PID you recorded when you started it) and stop that PID: kill PID, or kit-bin/stages/started stop --item N."
  local log="${AGENT_KIT_KILL_GUARD_LOG:-$HOME/$LOG_DEFAULT_REL}"
  if mkdir -p "$(dirname "$log")" 2>/dev/null; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$cwd" --arg c "${cmd:0:LOG_COMMAND_CHARS}" --arg r "$rule" \
      '{ts: $ts, cwd: $cwd, command: $c, rule: $r}' >>"$log") 2>/dev/null || true
  fi
  jq -nc --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

main() {
  [ "${AGENT_KIT_KILL_GUARD:-$SWITCH_ON}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 || return 0
  guard_read
  [ -n "$GUARD_PAYLOAD" ] || return 0
  guard_says "$PRE_FILTER_WORD" || return 0
  guard_run check || guard_deny "kill-guard: $GUARD_FAILED"
}

main 2>/dev/null || true
exit 0
