#!/usr/bin/env bash
# bg-job: refuse a Bash call that puts a job in the shell's background.
# Registered on PreToolUse for Bash. A job started with `&` (or `nohup ... &`) ends without telling
# the agent; only the Bash tool's run_in_background wakes it when the command exits. An
# agent that starts a long check that way sits idle, and nobody notices for hours.
#
# scan.pl finds a lone `&` outside quotes, heredocs, comments and arithmetic. It denies the call
# whether or not run_in_background is set: half the cases seen had it set and still backgrounded
# inside, so the tool's notice fired at once and the real job ended silently. A command that ends
# with `wait` after its last `&` finishes in the call and is allowed.
# It stops a forgotten flag, not an agent set on getting past it: `bash -c 'cmd &'`, a script that
# backgrounds, tmux, screen and `docker run -d` pass.
# Each deny is appended to $AGENT_KIT_BG_JOB_LOG (default ~/.local/state/agent-kit/bg-job.jsonl).
# Fails open: any error means no output, exit 0. Off: AGENT_KIT_BG_JOB=off. Works with bash 3.2.

readonly SWITCH_OFF=off
readonly SWITCH_ON=on
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly SCANNER=scan.pl
readonly SCAN_BACKGROUND=bg
readonly LOG_DEFAULT_REL=.local/state/agent-kit/bg-job.jsonl
readonly LOG_UMASK=077
readonly LOG_COMMAND_CHARS=300

main() {
  [ "${AGENT_KIT_BG_JOB:-$SWITCH_ON}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 || return 0
  local input; input="$(cat)"
  [ -n "$input" ] || return 0
  local command
  command="$(jq -r 'select(.tool_name == "Bash") | .tool_input.command // ""' <<<"$input" 2>/dev/null)" || return 0
  case "$command" in *"&"*) ;; *) return 0 ;; esac
  [ "$(printf '%s' "$command" | perl "$(dirname "$0")/$SCANNER" 2>/dev/null)" = "$SCAN_BACKGROUND" ] || return 0

  local reason="bg-job: this command puts a job in the shell's background (&, nohup or disown), and such a job ends without telling you. Run the command plainly, without &, nohup or disown, and set the Bash tool's run_in_background: true, so its end wakes you. To run jobs in parallel inside one call, end the command with wait."

  local log="${AGENT_KIT_BG_JOB_LOG:-$HOME/$LOG_DEFAULT_REL}"
  if mkdir -p "$(dirname "$log")" 2>/dev/null; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$(jq -r '.cwd // ""' <<<"$input")" \
      --arg cmd "${command:0:LOG_COMMAND_CHARS}" '{ts: $ts, cwd: $cwd, command: $cmd}' >>"$log") 2>/dev/null || true
  fi
  jq -nc --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

main 2>/dev/null || true
exit 0
