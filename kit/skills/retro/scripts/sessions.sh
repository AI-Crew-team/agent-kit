#!/usr/bin/env bash
# sessions.sh: list the Claude Code transcripts of a repo whose time span overlaps a range. Read-only.
# Usage: scripts/sessions.sh --repo <path> --from <git ref | YYYY-MM-DD> [--to <git ref | YYYY-MM-DD>] [--siblings]
set -euo pipefail

readonly EXIT_USAGE=2
readonly OPTION_WITH_VALUE=2
readonly USAGE_LINES='2,3p'
readonly ISO_DATE='^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
readonly LAST_SECOND_OF_DAY=86399
readonly RANGE_START=start
readonly RANGE_END=end
readonly DOT_FOLDER_SEP=--
readonly SUBAGENTS_DIR=subagents
readonly TRANSCRIPT_EXT=.jsonl
readonly KIND_MAIN=main
readonly KIND_SUBAGENT=subagent

usage() { sed -n "$USAGE_LINES" "$0"; }
fail() { echo "sessions.sh: $*" >&2; exit "$EXIT_USAGE"; }
need() { [ $# -ge "$OPTION_WITH_VALUE" ] && [ -n "$2" ] || fail "$1 needs a value"; }
REPO="" FROM="" TO="" SIBLINGS=0
while [ $# -gt 0 ]; do
  case "$1" in
    --repo) need "$@"; REPO="$2"; shift "$OPTION_WITH_VALUE" ;;
    --from) need "$@"; FROM="$2"; shift "$OPTION_WITH_VALUE" ;;
    --to) need "$@"; TO="$2"; shift "$OPTION_WITH_VALUE" ;;
    --siblings) SIBLINGS=1; shift ;;
    -h|--help) usage; exit 0 ;;
    *) usage >&2; fail "unknown argument: $1" ;;
  esac
done
[ -n "$REPO" ] && [ -n "$FROM" ] || { usage >&2; exit "$EXIT_USAGE"; }
[ -d "$REPO" ] || fail "no such folder: $REPO"
REPO="$(cd "$REPO" && pwd -P)"
PROJECTS="${CLAUDE_CONFIG_DIR:-$HOME/.claude}/projects"
[ -d "$PROJECTS" ] || fail "no transcripts folder: $PROJECTS"

# The GNU forms go first: GNU `stat -f` and `date -r` mean something else, and BSD refuses -c and -d @N.
at_time() { date -d "@$1" "$2" 2>/dev/null || date -r "$1" "$2"; }   # at_time SECONDS FORMAT

# A date is local time: --from takes its first second, --to its last. A ref is its commit's time.
to_epoch() { # <value> <start|end>
  if [[ "$1" =~ $ISO_DATE ]]; then
    local s
    s="$(date -d "$1 00:00:00" '+%s' 2>/dev/null || date -j -f '%Y-%m-%d %H:%M:%S' "$1 00:00:00" '+%s' 2>/dev/null)" || fail "not a date: $1"
    [ "$(at_time "$s" '+%F')" = "$1" ] || fail "not a date: $1"
    if [ "$2" = "$RANGE_END" ]; then echo $((s + LAST_SECOND_OF_DAY)); else echo "$s"; fi
  else
    git -C "$REPO" rev-parse --verify --quiet "$1^{commit}" >/dev/null || fail "not a date or a commit in $REPO: $1"
    git -C "$REPO" log -1 --format=%ct "$1"
  fi
}
FROM_S="$(to_epoch "$FROM" "$RANGE_START")"
if [ -n "$TO" ]; then TO_S="$(to_epoch "$TO" "$RANGE_END")"; else TO_S="$(date '+%s')"; fi
[ "$TO_S" -ge "$FROM_S" ] || fail "--to is before --from"

slug() { printf '%s' "$1" | tr -c 'A-Za-z0-9' '-'; }
if [ "$SIBLINGS" -eq 1 ]; then
  PARENT="$(dirname "$REPO")"
  [ "$PARENT" != "$(cd "$HOME" && pwd -P)" ] && [ "$PARENT" != / ] || fail "--siblings would take every project under $PARENT; leave it out"
  PREFIX="$(slug "$PARENT")-"
else
  PREFIX="$(slug "$REPO")"
fi

# A file counts when its span (created to last written) overlaps the range. A listed subagent brings its parent.
# GNU first here too.
changed_at() { stat -c %Y "$1" 2>/dev/null || stat -f %m "$1"; }
created_at() {   # the last change stands in where the file system keeps no creation time (0 or ?)
  local b; b="$(stat -c %W "$1" 2>/dev/null || stat -f %B "$1")"
  case "$b" in ''|0|*[!0-9]*) changed_at "$1" ;; *) echo "$b" ;; esac
}
overlaps() { local b m; b="$(created_at "$1")"; m="$(changed_at "$1")"; [ "$b" -le "$TO_S" ] && [ "$m" -ge "$FROM_S" ]; }
row() { printf '%s\t%s\t%s\n' "$(at_time "$(created_at "$2")" '+%F %T')" "$1" "$2"; }

echo "# range $(at_time "$FROM_S" '+%F %T') to $(at_time "$TO_S" '+%F %T')" >&2
for dir in "$PROJECTS"/"$PREFIX"*; do
  [ -d "$dir" ] || continue
  # Without --siblings, take the repo's own folder and its dot-folders (.claude), not a longer sibling name.
  if [ "$SIBLINGS" -eq 0 ]; then
    rest="${dir##*/}"; rest="${rest#"$PREFIX"}"
    [ -z "$rest" ] || [[ "$rest" == "$DOT_FOLDER_SEP"* ]] || continue
  fi
  n=0
  for f in "$dir"/*"$TRANSCRIPT_EXT"; do
    [ -f "$f" ] && overlaps "$f" || continue
    row "$KIND_MAIN" "$f"; n=$((n + 1))
  done
  for s in "$dir"/*/"$SUBAGENTS_DIR"; do
    [ -d "$s" ] || continue
    parent="${s%/"$SUBAGENTS_DIR"}$TRANSCRIPT_EXT" listed=0
    for f in "$s"/*"$TRANSCRIPT_EXT"; do
      [ -f "$f" ] && overlaps "$f" || continue
      row "$KIND_SUBAGENT" "$f"; n=$((n + 1))
      if [ "$listed" -eq 0 ] && [ -f "$parent" ] && ! overlaps "$parent"; then row "$KIND_MAIN" "$parent"; n=$((n + 1)); fi
      listed=1
    done
  done
  [ "$n" -eq 0 ] || echo "# folder ${dir##*/}: $n transcripts" >&2
done | sort
