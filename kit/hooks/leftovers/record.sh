#!/usr/bin/env bash
# record.sh TOOL SESSION FOLDER: takes the command on stdin into the session's record, for run.sh to read at the end of a turn.
# command-guard calls it in Codex, Grok and Antigravity for each command it lets through: their session files are no stable
# interface, and the guard already reads every command. Claude Code needs none: run.sh reads its transcript.
# The record is ~/.local/state/agent-kit/leftovers/TOOL-SESSION.facts, readable by the user only, kept 30 days (run.sh). It
# holds folders, temp paths and the number of landings and releases, never the text of a command (session.pl).
# Prints nothing and exits 0 always: a failure here must not refuse a command. Off: AGENT_KIT_LEFTOVERS=off. bash 3.2.
source "$(dirname "$0")/state.sh"

main() {
  local file
  [ "${AGENT_KIT_LEFTOVERS:-}" != "$SWITCH_OFF" ] || return 0
  file="$(record_file "$1" "$2")" || return 0
  umask "$STATE_UMASK"
  mkdir -p "$(dirname "$file")" && perl "$(dirname "$0")/$READER" "$MODE_RECORD" "$file" "$3"
}

main "${1:-}" "${2:-}" "${3:-}" >/dev/null 2>&1
exit 0
