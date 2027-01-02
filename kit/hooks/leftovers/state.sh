# shellcheck shell=bash
# shellcheck disable=SC2034  # read by the scripts that source this file
# What run.sh and record.sh share: names, modes and where a session's record is. Sourced, never run. bash 3.2.
readonly SWITCH_OFF=off
readonly READER=session.pl
readonly MODE_RECORD=record MODE_FACTS=facts MODE_TRANSCRIPT=transcript
readonly TOOL_CLAUDE=claude TOOL_CODEX=codex TOOL_GROK=grok TOOL_ANTIGRAVITY=antigravity
readonly STATE_REL=.local/state/agent-kit/leftovers
readonly STATE_UMASK=077
readonly RECORD_END=.facts

# valid_session ID: the id is safe in a file name.
valid_session() { local LC_ALL=C; case "$1" in '' | *[!A-Za-z0-9_-]*) return 1 ;; esac; }

# record_file TOOL SESSION: the path of the session's record; fails for a tool that keeps none.
record_file() {
  case "$1" in "$TOOL_CODEX" | "$TOOL_GROK" | "$TOOL_ANTIGRAVITY") ;; *) return 1 ;; esac
  valid_session "$2" && printf '%s/%s/%s-%s%s\n' "$HOME" "$STATE_REL" "$1" "$2" "$RECORD_END"
}
