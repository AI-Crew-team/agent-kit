#!/usr/bin/env bash
# For tests of a run that dies halfway: `ln` and `rm` that fail for paths inside one folder and work for all others.
# A folder without write permission no longer does it: install checks its folders before it writes anything.
#   dead_run_tools DIR          makes the two commands in DIR
#   dying DIR FOLDER COMMAND…   runs COMMAND with them; an ln or rm whose last argument is in FOLDER fails
dead_run_tools() {
  local dir="$1" tool real
  mkdir -p "$dir"
  for tool in ln rm; do
    real="$(type -P "$tool")"
    # shellcheck disable=SC2016  # the made script expands these
    printf '#!/usr/bin/env bash\nfor last in "$@"; do :; done\ncase "${last:-}" in "$DIE_IN"/*) echo "%s: $last: refused by the test" >&2; exit 1 ;; esac\nexec %q "$@"\n' "$tool" "$real" >"$dir/$tool"
    chmod +x "$dir/$tool"
  done
}
dying() {
  local dir="$1"; shift; local folder="$1"; shift
  DIE_IN="$folder" PATH="$dir:$PATH" "$@"
}

# For tests of a message that cannot be written: bash 3.2 gives up a write when a signal arrives during it.
#   lost_messages_tools DIR              makes DIR/lost.sh, which gives a script an `echo` and a `printf` that can fail
#   losing HOW DIR PATTERN COMMAND…      runs COMMAND with them. A text that starts with PATTERN (an extended regular
#                                        expression) is a message: with `first` each one fails once and is then written,
#                                        with `every` none is written. Texts that do not match are written as always.
lost_messages_tools() {
  mkdir -p "$1"
  cat >"$1/lost.sh" <<'LOST'
lost_message() {   # lost_message TEXT: is this write to fail?
  [[ $1 =~ ^($LOST_PATTERN) ]] || return 1
  [ "$LOST_HOW" = first ] || return 0
  if [ -e "$LOST_MARK" ]; then command rm -f "$LOST_MARK"; return 1; fi
  : >"$LOST_MARK"
}
echo() { if lost_message "${1-}"; then return 1; fi; builtin echo "$@"; }
printf() { if lost_message "${!#}"; then return 1; fi; builtin printf "$@"; }
LOST
}
losing() {
  local how="$1" dir="$2" pattern="$3"; shift; shift; shift
  rm -f "$dir/mark"
  LOST_HOW="$how" LOST_MARK="$dir/mark" LOST_PATTERN="$pattern" BASH_ENV="$dir/lost.sh" "$@"
}
