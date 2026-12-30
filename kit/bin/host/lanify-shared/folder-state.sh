# shellcheck shell=bash
# shellcheck disable=SC2034  # read by the scripts that source this file
# Whether a project's sessions show on its Lanify board, for host/lanify-sessions and the lanify-reminder hook. Source it
# after bin/lib.sh and connection.sh; it runs nothing. Reads local files and asks no server.
readonly LANIFY_PROGRAM="$HOME/.local/bin/lanify"   # the Lanify connector's own program
readonly LANIFY_SESSIONS_FOLDER="$HOME/.local/state/agent-kit/lanify-sessions"   # outside every repository; one folder per key
readonly LANIFY_DECLINED_FILE=declined LANIFY_SHOWN_FILE=shown
readonly LANIFY_STATE_MODE=700
readonly LANIFY_TRACKER_WORD=lanify
# The key is printed in a command and used in a path, and a clone's agent-kit.json is not trusted.
readonly LANIFY_KEY_RE='^[A-Za-z0-9][A-Za-z0-9_-]*$'
readonly LANIFY_ASK_SECONDS=1
readonly LANIFY_OLD_EXIT=2   # what a connector before v0.5.0 answers to `folder --json`: its usage
readonly LANIFY_OTHER=other LANIFY_DECLINED=declined LANIFY_MISSING=missing LANIFY_OLD=old LANIFY_UNKNOWN=unknown
readonly LANIFY_ON=on LANIFY_OFF=off

# The project key of the current folder's adapter, or a failure: no adapter, another tracker, no usable key, or Windows,
# for which the connector has no version.
lanify_project_key() {
  local config key
  ! is_windows || return 1
  config="$(project_config)"
  [ -n "$config" ] || return 1
  key="$(jq -r --arg word "$LANIFY_TRACKER_WORD" 'select((.tracker.name | type) == "string" and (.tracker.name | ascii_downcase | contains($word)))
    | .tracker.project | strings' "$config" 2>/dev/null)"
  [[ $key =~ $LANIFY_KEY_RE ]] || return 1
  printf '%s\n' "$key"
}

lanify_state_dir() { printf '%s/%s\n' "$LANIFY_SESSIONS_FOLDER" "$(printf '%s' "$1" | tr '[:lower:]' '[:upper:]')"; }   # KEY

# Makes the folder of KEY, private to this user.
lanify_make_state_dir() {   # KEY
  local dir; dir="$(lanify_state_dir "$1")"
  mkdir -p "$dir" 2>/dev/null && chmod "$LANIFY_STATE_MODE" "$LANIFY_SESSIONS_FOLDER" "$dir" 2>/dev/null
}

lanify_declined() { [ -e "$(lanify_state_dir "$1")/$LANIFY_DECLINED_FILE" ]; }   # KEY

lanify_has_program() { [ -f "$LANIFY_PROGRAM" ] && [ -x "$LANIFY_PROGRAM" ]; }

# What the program says of the current folder: missing, old, unknown, on or off.
lanify_program_state() {
  local answer rc=0
  lanify_has_program || { echo "$LANIFY_MISSING"; return; }
  answer="$(lanify_limited_status "$LANIFY_ASK_SECONDS" "$LANIFY_PROGRAM" folder --json </dev/null 2>/dev/null)" || rc=$?
  if [ "$rc" -eq "$LANIFY_OLD_EXIT" ]; then echo "$LANIFY_OLD"; return; fi
  [ "$rc" -eq 0 ] || { echo "$LANIFY_UNKNOWN"; return; }
  answer="$(jq -rs --arg on "$LANIFY_ON" --arg off "$LANIFY_OFF" 'select(length == 1) | .[0] | objects | .on
    | if . == true then $on elif . == false then $off else empty end' <<<"$answer" 2>/dev/null)"
  echo "${answer:-$LANIFY_UNKNOWN}"
}

# The key of the project the program names for the current folder; nothing when it names none or gives no answer.
lanify_linked_key() {
  lanify_limited "$LANIFY_ASK_SECONDS" "$LANIFY_PROGRAM" folder --json </dev/null 2>/dev/null |
    jq -r '.project.key | strings' 2>/dev/null
}
