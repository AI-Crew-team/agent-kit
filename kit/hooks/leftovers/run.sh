#!/usr/bin/env bash
# leftovers [TOOL]: a session that landed or released work does not end while what the work made is still there.
# Registered on Stop in Claude Code, Codex, Grok and Antigravity; TOOL is claude (default), codex, grok or antigravity. It
# acts only after the session itself ran `tracker-moment landed` or `released`, or pushed a version tag, so work in progress
# is never interrupted. What the session did comes from Claude Code's transcript, and in the other three from the record
# that command-guard keeps (record.sh). session.pl reads both.
# Then it runs kit-bin/cleanup/leftovers on every repository the session worked in, not only the one it stands in, on the
# session's own temp folder (Claude Code: <temp root>/claude-*/*/<session id>/scratchpad), and on each entry right under a
# temp root that a command named and that was made after that.
# Something left: the reply goes back once with each thing and the command that cleans it. Still there after that try: the
# turn ends and the owner reads the same list as a systemMessage, so a cleanup that failed is never silent. Antigravity
# shows no message of a Stop hook, so there the agent is sent back once more to tell the owner itself.
# One text is shown at most MAX_SHOWN times for each piece of finished work; the next landing or release counts anew.
# Misses: a folder or temp path that a command reaches only through a shell variable (TMPDIR is read), a session in which
# another tool than the shell released, and in the other three tools a session whose commands command-guard does not see.
# Fails open: any error means no output and exit 0. Off: AGENT_KIT_LEFTOVERS=off. AGENT_KIT_LEFTOVERS_TMP replaces the temp
# roots (tests). State: ~/.local/state/agent-kit/leftovers/, kept 30 days. Works with bash 3.2.
source "$(dirname "$0")/state.sh"

readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly LEFTOVERS_REL=../../bin/cleanup/leftovers
readonly OPT_SCRATCH=--scratch OPT_TEMP=--temp
readonly SCRATCH_NAME=scratchpad
readonly SESSION_PREFIX=claude-
readonly EXIT_LEFT=1
readonly MAX_SHOWN=2
readonly MAX_TOLD=1   # Antigravity: how often the agent is sent back to tell the owner
readonly MAX_REPOS=20
readonly STATE_KEEP_DAYS=30
readonly HINT="Run each command from the folder it names, then send the reply again. Leave a thing only when open work still needs it, and say which. If a command refuses, tell the owner what stays and why."
readonly FOUND="leftovers: this work landed or was released, and these are still there:"
readonly STAYS="leftovers: the cleanup is not complete. Still there:"
readonly TELL="End your reply now by telling the owner in plain words what of this stays and why. Do nothing else."

# scratch_of SESSION: the session's temp folder, when it exists.
scratch_of() {
  local root dir roots=(/private/tmp /tmp "${TMPDIR:-/tmp}")
  [ -z "${AGENT_KIT_LEFTOVERS_TMP:-}" ] || roots=("$AGENT_KIT_LEFTOVERS_TMP")
  for root in "${roots[@]}"; do
    for dir in "${root%/}/$SESSION_PREFIX"*/*/"$1/$SCRATCH_NAME"; do
      if [ -d "$dir" ]; then printf '%s\n' "$dir"; return 0; fi
    done
  done
}

# shown_before DIR KEY MOST: counts this showing of KEY; succeeds when it was already shown MOST times.
shown_before() {
  local file="$1/$2" count
  (umask "$STATE_UMASK"; mkdir -p "$1") || return 1
  find "$1" -type f -mtime "+$STATE_KEEP_DAYS" -exec rm -f {} + 2>/dev/null
  count="$(wc -l <"$file" 2>/dev/null)"
  [ "${count:-0}" -lt "$3" ] || return 0
  (umask "$STATE_UMASK"; echo shown >>"$file")
  return 1
}

# facts_of TOOL SESSION TRANSCRIPT: what session.pl knows about the session.
facts_of() {
  local file
  if [ "$1" = "$TOOL_CLAUDE" ]; then [ -f "$3" ] && perl "$here/$READER" "$MODE_TRANSCRIPT" "$3"
  else file="$(record_file "$1" "$2")" && [ -f "$file" ] && perl "$here/$READER" "$MODE_FACTS" "$file"; fi
}

# main_folders: the main folder of the repository of each folder on stdin, once each.
main_folders() {
  local dir common
  while IFS= read -r dir; do
    common="$(cd "$dir" 2>/dev/null && git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && dirname "$common"
  done | awk '!seen[$0]++' | head -n "$MAX_REPOS"
}

# say TOOL ACTIVE LEFT: the answer in the tool's own shape.
say() {
  local text="$FOUND"$'\n'"$3"$'\n'"$HINT"
  if [ "$1" = "$TOOL_ANTIGRAVITY" ]; then
    [ "$2" != true ] || text="$STAYS"$'\n'"$3"$'\n'"$TELL"
    jq -nc --arg r "$text" '{decision: "continue", reason: $r}'
  elif [ "$2" = true ]; then jq -nc --arg m "$STAYS"$'\n'"$3" '{systemMessage: $m}'
  else jq -nc --arg r "$text" '{decision: "block", reason: $r}'; fi
}

main() {
  local tool="${1:-$TOOL_CLAUDE}" input session transcript active helper facts finished dir path scratch left rc key most="$MAX_SHOWN"
  local repos=() args=()
  case "$tool" in "$TOOL_CLAUDE" | "$TOOL_CODEX" | "$TOOL_GROK" | "$TOOL_ANTIGRAVITY") ;; *) return 0 ;; esac
  [ "${AGENT_KIT_LEFTOVERS:-}" != "$SWITCH_OFF" ] || return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 && command -v git >/dev/null 2>&1 || return 0
  input="$(cat)"
  session="$(jq -r '.session_id // .sessionId // .conversationId // "" | strings' <<<"$input" 2>/dev/null)" || return 0
  transcript="$(jq -r '.transcript_path // "" | strings' <<<"$input")"
  active="$(jq -r '.stop_hook_active // .stopHookActive // .continuationActive // false' <<<"$input")"
  helper="$(jq -r '[.agent_id, .subagentId, .subagentType] | any(. != null and . != "")' <<<"$input")"
  valid_session "$session" && [ "$helper" = false ] || return 0
  here="$(cd "$(dirname "$0")" && pwd)" || return 0

  facts="$(facts_of "$tool" "$session" "$transcript")"
  [ -n "$facts" ] || return 0
  finished="$(sed -n 's/^finished	//p' <<<"$facts")"
  while IFS= read -r dir; do [ -z "$dir" ] || repos+=("$dir"); done < <(sed -n 's/^folder	//p' <<<"$facts" | main_folders)
  [ ${#repos[@]} -gt 0 ] || repos=("$here")
  if [ "$tool" = "$TOOL_CLAUDE" ]; then
    scratch="$(scratch_of "$session")"
    [ -z "$scratch" ] || args+=("$OPT_SCRATCH" "$scratch")
  fi
  while IFS= read -r path; do [ -z "$path" ] || args+=("$OPT_TEMP" "$path"); done < <(sed -n 's/^temp	//p' <<<"$facts")
  left="$("$here/$LEFTOVERS_REL" ${args[@]+"${args[@]}"} "${repos[@]}" 2>/dev/null)"; rc=$?
  [ "$rc" = "$EXIT_LEFT" ] && [ -n "$left" ] || return 0

  key="$session-$(cksum <<<"$active $finished $left" | cut -d' ' -f1)"
  [ "$tool" != "$TOOL_ANTIGRAVITY" ] || [ "$active" != true ] || most="$MAX_TOLD"
  ! shown_before "$HOME/$STATE_REL" "$key" "$most" || return 0
  say "$tool" "$active" "$left"
}

main "${1:-}" 2>/dev/null || true
exit 0
