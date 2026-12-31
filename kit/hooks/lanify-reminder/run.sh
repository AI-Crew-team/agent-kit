#!/usr/bin/env bash
# lanify-reminder TOOL: at session start in a project whose tracker is Lanify, say in one line that the folder is not linked,
# so its sessions do not show on the board, with the command that links it and the one that says no. TOOL is claude, codex,
# grok or antigravity: each gets its own JSON. Registered on SessionStart in all four.
#
# Silent when the folder is linked or cannot be told (a connector before v0.5.0, no answer within a second), after a no
# (kit-bin/host/lanify-sessions no), for 7 days after a reminder for the same project key, when that time cannot be
# recorded, in the headless loop, on Windows and outside a Lanify project. It asks no server, turns nothing on, and never
# refuses or ends a turn. The cheap checks come first: the program is asked only when a line would show.
# Fails open: any error means no output, exit 0. Off: AGENT_KIT_LANIFY_REMINDER=off. Works with bash 3.2.

readonly MODE_OFF=off
readonly LOOP_ON=1
readonly TOOL_CLAUDE=claude TOOL_CODEX=codex TOOL_GROK=grok TOOL_ANTIGRAVITY=antigravity
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly REMIND_AFTER_SECONDS=604800   # 7 days
readonly EPOCH_RE='^[1-9][0-9]{0,17}$'   # no leading zero, which bash would read as octal
readonly LINE_START="Sessions of this project do not show on the Lanify board."
# shellcheck disable=SC2016  # the backticks mark a command for the reader, so that no full stop is copied with it
readonly LINE_LINK='To show them, run in this folder: `~/.local/bin/lanify on'
# shellcheck disable=SC2016
readonly LINE_CONNECT='To show them, first connect this computer: `curl -fsSL https://lanify.app/connect.sh | sh`. Then run in this folder: `~/.local/bin/lanify on'
# shellcheck disable=SC2016
readonly LINE_NO='To say no and stop this reminder: `bash'

here="$(cd -P "$(dirname "$0")" && pwd)"
kit="$(cd -P "$here/../.." && pwd)"

# shown_lately KEY: a reminder for it less than 7 days ago. A record that is no number, or lies in the future, counts as none.
shown_lately() {
  local at="" now
  [ -f "$(lanify_state_dir "$1")/$LANIFY_SHOWN_FILE" ] || return 1
  read -r at <"$(lanify_state_dir "$1")/$LANIFY_SHOWN_FILE"
  [[ $at =~ $EPOCH_RE ]] || return 1
  now="$(date +%s)"
  [ "$at" -le "$now" ] && [ $((now - at)) -lt "$REMIND_AFTER_SECONDS" ]
}

record_shown() {   # KEY
  lanify_make_state_dir "$1" && date +%s >"$(lanify_state_dir "$1")/$LANIFY_SHOWN_FILE"
}

# say TOOL LINE CONTEXT: the JSON of that tool. No field of it blocks or ends a turn; Antigravity reads its output strictly.
say() {
  case "$1" in
    "$TOOL_GROK") jq -nc --arg u "$2" '{systemMessage: $u}' ;;
    "$TOOL_ANTIGRAVITY") jq -nc --arg u "$2" --arg c "$3" \
      '{injectSteps: [{systemMessage: {systemMessage: $c, metadata: {user_markdown: $u}}}]}' ;;
    *) jq -nc --arg u "$2" --arg c "$3" \
      '{systemMessage: $u, hookSpecificOutput: {hookEventName: "SessionStart", additionalContext: $c}}' ;;
  esac
}

main() {
  local tool="${1:-}" input cwd key state command line context
  case "$tool" in "$TOOL_CLAUDE" | "$TOOL_CODEX" | "$TOOL_GROK" | "$TOOL_ANTIGRAVITY") ;; *) return 0 ;; esac
  [ "${AGENT_KIT_LANIFY_REMINDER:-}" != "$MODE_OFF" ] || return 0
  [ "${AGENT_KIT_LOOP:-}" != "$LOOP_ON" ] || return 0   # no person is there to read it
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v git >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 || return 0
  input="$(cat)"
  cwd="$(jq -r 'objects | .cwd | strings' <<<"$input" 2>/dev/null)"
  [ -n "$cwd" ] && cd "$cwd" 2>/dev/null || return 0
  unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE
  # shellcheck source=../../bin/lib.sh
  . "$kit/bin/lib.sh" || return 0
  ! in_loop || return 0
  # shellcheck source=../../bin/host/lanify-shared/connection.sh
  . "$kit/bin/host/lanify-shared/connection.sh" || return 0
  # shellcheck source=../../bin/host/lanify-shared/folder-state.sh
  . "$kit/bin/host/lanify-shared/folder-state.sh" || return 0

  key="$(lanify_project_key)" || return 0
  ! lanify_declined "$key" || return 0
  ! shown_lately "$key" || return 0
  state="$(lanify_program_state)"
  case "$state" in
    "$LANIFY_OFF") command="$LINE_LINK" ;;
    "$LANIFY_MISSING") command="$LINE_CONNECT" ;;
    *) return 0 ;;
  esac
  local quote="'" escaped="'\\''"
  line="$LINE_START $command $key\`. $LINE_NO '${kit//$quote/$escaped}/bin/host/lanify-sessions' no\`"
  context="The person was shown this line about the project's sessions: $line
Go on with their request. Run neither command unless they ask. If they say no, run the no command in $cwd."
  [ "$tool" != "$TOOL_CLAUDE" ] || context="$context
Tell the person that line first, because some apps do not show it."
  record_shown "$key" || return 0   # an unrecorded reminder would show at every start
  say "$tool" "$line" "$context"
}

main "${1:-}" 2>/dev/null || true
exit 0
