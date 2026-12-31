#!/usr/bin/env bash
# leftovers: a session that landed or released work does not end while what the work made is still there.
# Registered on Stop. It acts only after the session itself ran `tracker-moment landed` or `released`, or pushed a version
# tag (session.pl, next to this file, reads the transcript), so work in progress is never interrupted. Then it runs
# kit-bin/cleanup/leftovers on every repository the session worked in, not only the one it stands in, and on the session's
# own temp folder (<temp root>/claude-*/*/<session id>/scratchpad).
# Something left: the reply goes back once with each thing and the command that cleans it. Still there after that try: the
# turn ends and the owner reads the same list as a systemMessage, so a cleanup that failed is never silent.
# One text is shown at most MAX_SHOWN times for each piece of finished work; the next landing or release counts anew.
# Misses: a folder reached only through a shell variable, and a session in which another tool than Bash released.
# Fails open: any error means no output and exit 0. Off: AGENT_KIT_LEFTOVERS=off. AGENT_KIT_LEFTOVERS_TMP replaces the temp
# roots (tests). State: ~/.local/state/agent-kit/leftovers/, kept 30 days. Works with bash 3.2.

readonly SWITCH_OFF=off
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly READER=session.pl
readonly LEFTOVERS_REL=../../bin/cleanup/leftovers
readonly OPT_SCRATCH=--scratch
readonly SCRATCH_NAME=scratchpad
readonly SESSION_PREFIX=claude-
readonly EXIT_LEFT=1
readonly MAX_SHOWN=2
readonly MAX_REPOS=20
readonly STATE_REL=.local/state/agent-kit/leftovers
readonly STATE_KEEP_DAYS=30
readonly STATE_UMASK=077
readonly HINT="Run each command from the folder it names, then send the reply again. Leave a thing only when open work still needs it, and say which. If a command refuses, tell the owner what stays and why."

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

# shown_before DIR KEY: counts this showing of KEY; succeeds when it was already shown MAX_SHOWN times.
shown_before() {
  local file="$1/$2" count
  (umask "$STATE_UMASK"; mkdir -p "$1") || return 1
  find "$1" -type f -mtime "+$STATE_KEEP_DAYS" -exec rm -f {} + 2>/dev/null
  count="$(wc -l <"$file" 2>/dev/null)"
  [ "${count:-0}" -lt "$MAX_SHOWN" ] || return 0
  (umask "$STATE_UMASK"; echo shown >>"$file")
  return 1
}

main() {
  [ "${AGENT_KIT_LEFTOVERS:-}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 && command -v git >/dev/null 2>&1 || return 0
  local input session transcript active here facts finished repos=() dir main_dir scratch left rc key
  input="$(cat)"
  session="$(jq -r '.session_id // "" | strings' <<<"$input" 2>/dev/null)" || return 0
  transcript="$(jq -r '.transcript_path // "" | strings' <<<"$input")"
  active="$(jq -r '.stop_hook_active // false' <<<"$input")"
  case "$session" in '' | *[!A-Za-z0-9-]*) return 0 ;; esac
  [ -f "$transcript" ] || return 0
  here="$(cd "$(dirname "$0")" && pwd)" || return 0

  facts="$(perl "$here/$READER" "$transcript")"
  [ -n "$facts" ] || return 0
  finished="${facts%%$'\n'*}"
  while IFS= read -r dir; do [ -z "$dir" ] || repos+=("$dir"); done < <(
    sed 1d <<<"$facts" | while IFS= read -r dir; do
      main_dir="$(cd "$dir" 2>/dev/null && git rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" && dirname "$main_dir"
    done | awk '!seen[$0]++' | head -n "$MAX_REPOS")

  scratch="$(scratch_of "$session")"
  [ ${#repos[@]} -gt 0 ] || repos=("$here")
  if [ -n "$scratch" ]; then left="$("$here/$LEFTOVERS_REL" "$OPT_SCRATCH" "$scratch" "${repos[@]}" 2>/dev/null)"; rc=$?
  else left="$("$here/$LEFTOVERS_REL" "${repos[@]}" 2>/dev/null)"; rc=$?; fi
  [ "$rc" = "$EXIT_LEFT" ] && [ -n "$left" ] || return 0

  key="$session-$(cksum <<<"$active $finished $left" | cut -d' ' -f1)"
  ! shown_before "$HOME/$STATE_REL" "$key" || return 0
  if [ "$active" = true ]; then
    jq -nc --arg m "leftovers: the cleanup is not complete. Still there:"$'\n'"$left" '{systemMessage: $m}'
  else
    jq -nc --arg r "leftovers: this work landed or was released, and these are still there:"$'\n'"$left"$'\n'"$HINT" '{decision: "block", reason: $r}'
  fi
}

main 2>/dev/null || true
exit 0
