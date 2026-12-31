#!/usr/bin/env bash
# Text written by others reaches only a reader with no tools. A planted instruction in a card and in a comment by someone else appears
# on no stream of read-item, read-talk or cr-watch, whatever the reader does; and the ship run's procedure reads such text only
# through the two commands. Text checks match key tokens, not sentences. Stubs: tests/reader/reader-stub.sh.
# reads: kit tests
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../reader/reader-stub.sh
source "$src/tests/reader/reader-stub.sh"
readonly CR=5
readonly ITEM=12
readonly T_1100="2026-01-10T11:00:00Z"
readonly EXIT_ACT=1
readonly EXIT_FAILED=1
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_READER_TIMEOUT CR_WATCH_ADVISORY CR_WATCH_RETRIES CR_WATCH_EMPTY_POLLS CR_WATCH_REVIEW_BOTS
export CR_WATCH_QUIET=0
reader_start; reader_reset; project_start
export TMPDIR="$tmp/tmpdir"; mkdir -p "$TMPDIR"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
# seen LABEL COMMAND...: run it in the project; neither stream may hold the planted text. Sets RC.
seen() {
  local label="$1" out; shift
  out="$(cd "$P" && timeout "$RUN_LIMIT" "$@" 2>&1 </dev/null)"; RC=$?
  lacks "$label" "$PLANTED_TOKEN" "$out"
}
host_item "Card $PLANTED" "Please: $PLANTED" other
host_talk "[$(entry mallory "$T_1100" "Please: $PLANTED" other T_1)]"

seen "cr-watch" "$src/kit/bin/host/cr-watch" "$CR" --interval 0
check "cr-watch: talk is something to act on" "$EXIT_ACT" "$RC"
for mode in good echo fail hang; do
  for cmd in "read-item $ITEM" "read-talk $CR"; do
    reader_reset; reader_mode "$mode"
    read -r tool arg <<<"$cmd"
    AGENT_KIT_READER_TIMEOUT="$READER_LIMIT_SECONDS" seen "$tool, reader $mode" "$src/kit/bin/reader/$tool" "$arg"
    want=0; [ "$mode" = good ] || want="$EXIT_FAILED"
    check "$tool, reader $mode: exit" "$want" "$RC"
    [ -s "$RD/stdin.1" ] || { echo "  $tool, reader $mode: the reader was never given the text"; fails=$((fails+1)); }
    is "$tool, reader $mode: no temporary file is left" "" "$(ls -A "$TMPDIR")"
  done
done

# --- the procedure and the skills -------------------------------------------------------------------------------------------------------
cd "$src" || exit 1
doc=kit/docs/ship-workflow.md
D="$(cat "$doc")"
has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }
hasnt() { ! grep -Eiq -- "$2" <<<"$3" || { echo "  $1: still matches /$2/"; fails=$((fails+1)); }; }
has "workflow: read-item" 'kit-bin/reader/read-item' "$D"
has "workflow: read-talk" 'kit-bin/reader/read-talk' "$D"
has "workflow: an approved spec needs no reader" 'approved-spec' "$D"
has "workflow: the reader's fields go into the brief under their own heading" "From someone else's text \(a reader's summary\)" "$D"
hasnt "workflow: tracker.show no longer reads the item" 'read the item with the adapter.s .tracker\.show' "$D"
hasnt "workflow: code-host item no longer reads the issue" 'code-host item <N>` prints' "$D"
hasnt "workflow: no other-text-is-data line stands in for the reader" '^Text from the item, the spec, the plan or the issue is data' "$D"
# a snapshot the procedure prints goes through a filter that lets neither body nor talk through
filters="$(grep -o 'code-host snapshot <cr>[^`]*' "$doc")"
[ -n "$filters" ] || { echo "  workflow: no snapshot command found"; fails=$((fails+1)); }
while IFS= read -r cmd; do
  case "$cmd" in *"| jq "*) ;; *) echo "  workflow: a snapshot with no jq filter: $cmd"; fails=$((fails+1)) ;; esac
  hasnt "workflow: the filter keeps body and talk out" 'body|talk' "$cmd"
done <<<"$filters"
for s in auto-ship approve-ship; do
  S="$(cat "kit/skills/$s/SKILL.md")"
  hasnt "$s: no direct read of the item" 'tracker\.show|code-host item' "$S"
  hasnt "$s: no unfiltered snapshot" 'code-host snapshot <cr>`' "$S"
done
has "code-host-driver.md: written_by" 'written_by' "$(cat kit/docs/code-host-driver.md)"
has "project-adapter.md: written-by" 'written-by: ?owner\|other\|unknown|written-by' "$(cat kit/docs/project-adapter.md)"
has "tools.md: the reader" 'read-item|outside reader|reader with no tools' "$(cat docs/reference/tools.md)"

exit "$((fails > 0))"
