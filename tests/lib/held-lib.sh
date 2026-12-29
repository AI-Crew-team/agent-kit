# shellcheck shell=bash
# Helpers for the suites that look into the holding folder ($AGENT_KIT_HELD, see kit/bin/stages/held). An entry is a folder
# `<epoch>-<pid>-<n>-<basename>` that holds the thing under its own name and a file `from` with the original absolute path.
readonly HELD_FROM_FILE=from

# held_ids: one entry id per line.
held_ids() {
  local e
  for e in "$AGENT_KIT_HELD"/*/; do [ -f "${e}$HELD_FROM_FILE" ] && basename "$e"; done
  return 0
}
held_count() { held_ids | grep -c .; }
# held_find ORIGINAL: prints where ORIGINAL (a path as it was before the move, or a path inside a moved folder) lies in the
# holding folder now; fails when no entry has it.
held_find() {
  local e from base rel
  for e in "$AGENT_KIT_HELD"/*/; do
    [ -f "${e}$HELD_FROM_FILE" ] || continue
    from="$(cat "${e}$HELD_FROM_FILE")"; base="$(basename "$from")"
    if [ "$from" = "$1" ]; then
      if [ -e "${e}$base" ] || [ -L "${e}$base" ]; then echo "${e}$base"; return 0; fi
    else
      case "$1" in
        "$from"/*) rel="${1#"$from"/}"; if [ -e "${e}$base/$rel" ]; then echo "${e}$base/$rel"; return 0; fi ;;
      esac
    fi
  done
  return 1
}
# held_has LABEL ORIGINAL CONTENT: ORIGINAL is in the holding folder, a file with exactly CONTENT.
held_has() {
  local p
  p="$(held_find "$2")" || { echo "  $1: nothing held for $2"; fails=$((fails+1)); return 0; }
  [ "$(cat "$p")" = "$3" ] || { echo "  $1: the held copy of $2 is not [$3]"; fails=$((fails+1)); }
}
# held_under PREFIX: how many entries came from PREFIX or from below it.
held_under() {
  local e from n=0
  for e in "$AGENT_KIT_HELD"/*/; do
    [ -f "${e}$HELD_FROM_FILE" ] || continue
    from="$(cat "${e}$HELD_FROM_FILE")"
    case "$from" in "$1"|"$1"/*) n=$((n + 1)) ;; esac
  done
  echo "$n"
}
