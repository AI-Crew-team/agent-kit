#!/usr/bin/env bash
# track.sh: the saved answers of /scaffold that belong to a profile, not to a project: the track (technical or
# non-technical) and the code host's group or account. One line each, in the profile's agent config folder.
# Usage: track.sh get | set VALUE | open | group get | group set VALUE | --help
# Profile folder: $AGENT_KIT_PROFILE_DIR, else ${CLAUDE_CONFIG_DIR:-$HOME/.claude}. Files: scaffold-track, scaffold-group.
set -eu
readonly EXIT_OK=0
readonly EXIT_NONE=3
readonly EXIT_USAGE=2
readonly TRACK_FILE=scaffold-track
readonly GROUP_FILE=scaffold-group
readonly TRACK_TECHNICAL=technical
readonly TRACK_NON_TECHNICAL=non-technical
readonly FIRST_QUESTION='Do you write code yourself?'

dir="${AGENT_KIT_PROFILE_DIR:-${CLAUDE_CONFIG_DIR:-$HOME/.claude}}"

usage() {
  cat <<USAGE
usage: track.sh get | set technical|non-technical | open | group get | group set VALUE
  get          print the saved track; exit $EXIT_NONE and print nothing when none is saved
  set VALUE    save the track (technical or non-technical)
  open         print the question to ask when no track is saved (exit $EXIT_NONE), else the one opening line
  group get    print the saved group or account; exit $EXIT_NONE when none is saved
  group set V  save the group or account name (one line, not empty)
Files: $TRACK_FILE and $GROUP_FILE in \$AGENT_KIT_PROFILE_DIR, else \${CLAUDE_CONFIG_DIR:-\$HOME/.claude}.
USAGE
}
refuse() { printf 'track.sh: %s\n' "$1" >&2; exit "$EXIT_USAGE"; }

read_one() {   # read_one FILE: print its line; exit 3 when the file is missing or empty
  local f="$dir/$1" line=""
  [ -f "$f" ] && IFS= read -r line <"$f" || true
  [ -n "$line" ] || exit "$EXIT_NONE"
  printf '%s\n' "$line"
}
write_one() {  # write_one FILE VALUE
  mkdir -p "$dir"
  printf '%s\n' "$2" >"$dir/$1"
}

case "${1:-}" in
  --help|-h) usage; exit "$EXIT_OK" ;;
  get) read_one "$TRACK_FILE" ;;
  set)
    case "${2:-}" in
      "$TRACK_TECHNICAL"|"$TRACK_NON_TECHNICAL") write_one "$TRACK_FILE" "$2" ;;
      *) refuse "set needs $TRACK_TECHNICAL or $TRACK_NON_TECHNICAL" ;;
    esac ;;
  open)
    track="$(read_one "$TRACK_FILE")" || { printf '%s\n' "$FIRST_QUESTION"; exit "$EXIT_NONE"; }
    printf 'Track: %s. Say "switch" to change it for this run, or "switch for good" to save the change.\n' "$track" ;;
  group)
    case "${2:-}" in
      get) read_one "$GROUP_FILE" ;;
      set)
        value="${3:-}"
        [ -n "$value" ] || refuse "group set needs a name"
        case "$value" in *$'\n'*) refuse "group set takes one line" ;; esac
        write_one "$GROUP_FILE" "$value" ;;
      *) usage >&2; exit "$EXIT_USAGE" ;;
    esac ;;
  *) usage >&2; exit "$EXIT_USAGE" ;;
esac
