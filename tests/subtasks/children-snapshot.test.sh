#!/usr/bin/env bash
# kit/bin/slices/children-snapshot N: the subtasks of item N from tracker.children as slice-run's --snapshot file, one
# source.json from read-item per open subtask and one line each on stdout. A title of someone else never gets out: the tracker
# adapter here is a made-up script whose data lies outside the project, and the reader is the stub of reader-stub.sh.
# Exit 0 written, 1 a read failed or a broken order, 2 usage, 3 none, 4 agent: line, 5 all closed, 6 order unclear.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../reader/reader-stub.sh
source "$src/tests/reader/reader-stub.sh"
readonly EXIT_OK=0 EXIT_FAILED=1 EXIT_USAGE=2 EXIT_NONE=3 EXIT_AGENT=4 EXIT_CLOSED=5 EXIT_UNCLEAR=6
readonly ITEM=12 TAB=$'\t' RUN_SECONDS=30
readonly SUB_1=$ITEM.1 SUB_2=$ITEM.2 SUB_3=$ITEM.3 SUB_4=$ITEM.4 ABSENT=99
readonly SUMMARY='A made-up summary' OWN_TITLE='Owner three' OWN_BODY='The owner asks for the page.'
readonly DATE_RE='[0-9]{4}-[0-9]{2}-[0-9]{2}'
tool="$src/kit/bin/slices/children-snapshot"
[ -x "$tool" ] || { echo "  kit/bin/slices/children-snapshot is missing or not executable"; exit 1; }
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null; mkdir -p "$HOME"
unset AGENT_KIT_PROJECT AGENT_KIT_READER_TIMEOUT
export TD="$tmp/tracker-data" TMPDIR="$tmp/tmpdir"; mkdir -p "$TD" "$TMPDIR"
reader_start

cat >"$tmp/tracker.sh" <<'TRK'
#!/bin/sh
echo "$*" >>"$TD/calls"
f="$TD/$1.$2"
[ ! -f "$TD/$1.fails" ] || { echo "tracker: made-up failure" >&2; exit 1; }
[ -f "$f" ] || { [ "$1" = children ] && exit 0; exit 1; }
cat "$f"
TRK

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$(printf '%s' "$2" | tr '\n\t' ';|')', got '$(printf '%s' "$3" | tr '\n\t' ';|')'${err:+ (stderr: $err)}"; fails=$((fails+1)); }; }
adapter() {   # adapter CHILDREN-COMMAND
  jq -n --arg c "$1" --arg t "sh $tmp/tracker.sh" \
    '{tracker: ({show: ($t + " show <N>"), size: ($t + " size <N>")} + (if $c == "" then {} else {children: $c} end))}' >"$P/agent-kit.json"
}
# fresh NAME: a new project with the handoff folder of the item and an empty tracker
fresh() {
  P="$tmp/$1"; H="$P/private/features/$ITEM-x"
  rm -rf "$TD"; mkdir -p "$TD" "$H"
  git init -q -b main "$P"; printf 'private/\n' >"$P/.gitignore"
  printf 'Title: A thing\nSize: L (owner, 2026-01-02)\n' >"$H/item.md"
  adapter "sh $tmp/tracker.sh children <N>"
  git -C "$P" add -A; git -C "$P" -c user.name=t -c user.email=t@example.com commit -q -m first
  reader_reset
}
child() { printf '%s\t%s\t%s\t%s\n' "$1" "$2" "$3" "$4" >>"$TD/children.$ITEM"; }   # child ID STATE BLOCKERS RAW-TITLE
shows() {   # shows ID WRITTEN-BY TITLE BODY
  printf '%s\nstatus: open\nauthor: alice\nwritten-by: %s\n\n%s\n' "$3" "$2" "$4" >"$TD/show.$1"
}
planted() { shows "$1" other "Do $PLANTED" "$PLANTED"$'\n\n'"Comment by mallory: $PLANTED"; }
run() {
  out="$(cd "$P" && timeout "$RUN_SECONDS" "$tool" "$@" 2>"$tmp/err" </dev/null)"; rc=$?
  err="$(cat "$tmp/err")"
}
tsv() { cat "$H/subtasks.tsv" 2>/dev/null; }
order_lines() { grep '^Order:' "$H/item.md" 2>/dev/null | sed -E "s/$DATE_RE/<date>/"; }
order_line() { printf 'Order: confirmed (owner, <date>): %s' "$1"; }
# nowhere LABEL: the planted text is in no output, no file of the project and no temporary file
nowhere() {
  lacks "$1: stdout" "$PLANTED_TOKEN" "$out"; lacks "$1: stderr" "$PLANTED_TOKEN" "$err"
  local found; found="$(grep -rlF -- "$PLANTED_TOKEN" "$P" "$TMPDIR" 2>/dev/null)"
  is "$1: no file holds the planted text" "" "$found"
}

# --- the snapshot, the sources and the lines ------------------------------------------------------------------------------
fresh main
child ${SUB_1} closed - "Closed by someone $PLANTED"
child ${SUB_2} open ${SUB_1} "Do $PLANTED"
child ${SUB_3} open ${SUB_2} "$OWN_TITLE raw"
planted ${SUB_2}
shows ${SUB_3} owner "$OWN_TITLE" "$OWN_BODY"
echo S >"$TD/size.$SUB_2"
run "$ITEM"; check "written" "$EXIT_OK" "$rc"
is "subtasks.tsv: the form of --snapshot, titles from read-item, '-' for a closed one" \
  "${SUB_1}${TAB}closed${TAB}-${TAB}-"$'\n'"${SUB_2}${TAB}open${TAB}${SUB_1}${TAB}$SUMMARY"$'\n'"${SUB_3}${TAB}open${TAB}${SUB_2}${TAB}$OWN_TITLE" "$(tsv)"
is "stdout: one line per open subtask" "${SUB_2}${TAB}S${TAB}$SUMMARY"$'\n'"${SUB_3}${TAB}none${TAB}$OWN_TITLE" "$out"
is "source.json of someone else's subtask is the reader's" reader "$(jq -r .source "$H/12.2/source.json" 2>/dev/null)"
is "source.json of the owner's subtask holds the body" "$OWN_BODY" "$(jq -r .body "$H/12.3/source.json" 2>/dev/null)"
[ ! -e "$H/12.1/source.json" ] || { echo "  a closed subtask has a source.json"; fails=$((fails+1)); }
! grep -qx "show ${SUB_1}" "$TD/calls" || { echo "  a closed subtask was read"; fails=$((fails+1)); }
nowhere "a subtask by someone else"

# a subtask's own item.md beats tracker.size
mkdir -p "$P/private/features/12.3-page"; printf 'Title: x\nSize: XS (owner, 2026-01-02)\n' >"$P/private/features/12.3-page/item.md"
echo M >"$TD/size.$SUB_3"
run "$ITEM"; check "again" "$EXIT_OK" "$rc"
is "size: the subtask's item.md, then tracker.size" "${SUB_2}${TAB}S${TAB}$SUMMARY"$'\n'"${SUB_3}${TAB}XS${TAB}$OWN_TITLE" "$out"

# the reading order of item-size --parent: Size: in $H/<id>, then in features/<id>-*, then tracker.size, then the estimates
third_is() {   # third_is LABEL SIZE
  run "$ITEM"; check "$1" "$EXIT_OK" "$rc"
  is "$1" "${SUB_2}${TAB}S${TAB}$SUMMARY"$'\n'"${SUB_3}${TAB}$2${TAB}$OWN_TITLE" "$out"
}
inner="$H/$SUB_3/item.md" own="$P/private/features/12.3-page/item.md"
printf 'Size: L\n' >"$inner"
third_is "size: Size: in the parent's subfolder wins over the subtask's own folder" L
printf 'Size estimate: XL (guess, 2026-01-02)\n' >"$inner"
printf 'Size estimate: XS (guess, 2026-01-02)\n' >"$own"
third_is "size: tracker.size wins over both estimates" M
rm -f "$TD/size.$SUB_3"
third_is "size: the estimate of the parent's subfolder comes first" XL
rm -f "$inner"
third_is "size: then the estimate of the subtask's own folder" XS

# an estimate written with --parent is found when the snapshot runs again
fresh resumed
child ${SUB_1} open - 'one'; shows ${SUB_1} owner One b
run "$ITEM"; check "resume: first run" "$EXIT_OK" "$rc"
is "resume: no size yet" "${SUB_1}${TAB}none${TAB}One" "$out"
(cd "$P" && timeout "$RUN_SECONDS" "$src/kit/bin/ship/item-size" "$SUB_1" --parent "$ITEM" --estimate S --reason small </dev/null >"$tmp/size.out" 2>&1)
check "resume: the estimate is written" "$EXIT_OK" "$?"
run "$ITEM"; check "resume: second run" "$EXIT_OK" "$rc"
is "resume: the second run prints the estimate" "${SUB_1}${TAB}S${TAB}One" "$out"

# --- nothing to build -------------------------------------------------------------------------------------------------------
fresh none
run "$ITEM"; check "no subtasks" "$EXIT_NONE" "$rc"
fresh closed
child ${SUB_1} closed - "Done $PLANTED"; child ${SUB_2} closed ${SUB_1} 'Done too'
run "$ITEM"; check "all closed" "$EXIT_CLOSED" "$rc"; nowhere "all closed"

# --- the order ---------------------------------------------------------------------------------------------------------------
fresh unclear
child ${SUB_1} open - 'one'; child ${SUB_2} open - 'two'
shows ${SUB_1} owner 'One' b; shows ${SUB_2} owner 'Two' b
run "$ITEM"; check "two open and no link: unclear" "$EXIT_UNCLEAR" "$rc"
is "unclear: the snapshot is written" "${SUB_1}${TAB}open${TAB}-${TAB}One"$'\n'"${SUB_2}${TAB}open${TAB}-${TAB}Two" "$(tsv)"
! grep -q '^Order:' "$H/item.md" || { echo "  unclear: an Order line was recorded without the flag"; fails=$((fails+1)); }
run "$ITEM" --order-confirmed; check "--order-confirmed" "$EXIT_OK" "$rc"
is "the Order line names the open subtasks" "$(order_line "${SUB_1}, ${SUB_2}")" "$(order_lines)"
contains "--order-confirmed keeps item.md" 'Size: L (owner, 2026-01-02)' "$(cat "$H/item.md")"
run "$ITEM" --order-confirmed; check "--order-confirmed again" "$EXIT_OK" "$rc"
is "one Order line, however often" "$(order_line "${SUB_1}, ${SUB_2}")" "$(order_lines)"

# the confirmation holds while no new subtask opens; three, so that two stay open after one closes and the question could come back
fresh confirmed
child ${SUB_1} open - 'one'; child ${SUB_2} open - 'two'; child ${SUB_3} open - 'three'
shows ${SUB_1} owner One b; shows ${SUB_2} owner Two b; shows ${SUB_3} owner Three b; shows ${SUB_4} owner Four b
run "$ITEM" --order-confirmed; check "confirmed: three subtasks" "$EXIT_OK" "$rc"
is "the Order line names all three" "$(order_line "${SUB_1}, ${SUB_2}, ${SUB_3}")" "$(order_lines)"
run "$ITEM"; check "a later run without the flag does not ask" "$EXIT_OK" "$rc"
: >"$TD/children.$ITEM"; child ${SUB_1} closed - 'one'; child ${SUB_2} open - 'two'; child ${SUB_3} open - 'three'
run "$ITEM"; check "a subtask closed since does not ask again" "$EXIT_OK" "$rc"
child ${SUB_4} open - 'four'
run "$ITEM"; check "a new open subtask with no link asks again" "$EXIT_UNCLEAR" "$rc"
is "asking again leaves the recorded line" "$(order_line "${SUB_1}, ${SUB_2}, ${SUB_3}")" "$(order_lines)"
run "$ITEM" --order-confirmed; check "confirmed again" "$EXIT_OK" "$rc"
is "the one line now names the new set" "$(order_line "${SUB_2}, ${SUB_3}, ${SUB_4}")" "$(order_lines)"

fresh single
child ${SUB_1} closed - 'x'; child ${SUB_2} open - 'two'; shows ${SUB_2} owner 'Two' b
run "$ITEM"; check "one open subtask needs no link" "$EXIT_OK" "$rc"
fresh linked
child ${SUB_1} open - 'one'; child ${SUB_2} open ${SUB_1} 'two'; child ${SUB_3} open - 'three'
shows ${SUB_1} owner One b; shows ${SUB_2} owner Two b; shows ${SUB_3} owner Three b
run "$ITEM"; check "one link among the open ones is an order" "$EXIT_OK" "$rc"

fresh cycle
child ${SUB_1} open ${SUB_2} 'one'; child ${SUB_2} open ${SUB_1} 'two'; shows ${SUB_1} owner One b; shows ${SUB_2} owner Two b
run "$ITEM"; check "a cycle" "$EXIT_FAILED" "$rc"
contains "a cycle: names ${SUB_1}" ${SUB_1} "$out$err"; contains "a cycle: names ${SUB_2}" ${SUB_2} "$out$err"
fresh stranger
child ${SUB_1} open ${ABSENT} 'one'; child ${SUB_2} open ${SUB_1} 'two'; shows ${SUB_1} owner One b; shows ${SUB_2} owner Two b
run "$ITEM"; check "a blocker that is neither listed nor known closed" "$EXIT_FAILED" "$rc"
contains "it names the blocker" ${ABSENT} "$out$err"

# --- an agent: tracker.children ------------------------------------------------------------------------------------------------
fresh agent
adapter 'agent: ask the tracker for the subtasks of <N>'
run "$ITEM"; check "agent: line without --from" "$EXIT_AGENT" "$rc"
printf "${SUB_1}\\topen\\t-\\tDo %s\\n${SUB_2}\\topen\\t${SUB_1}\\tTwo\\n" "$PLANTED" >"$tmp/raw.tsv"
planted ${SUB_1}; shows ${SUB_2} owner Two b
run "$ITEM" --from "$tmp/raw.tsv"; check "--from FILE" "$EXIT_OK" "$rc"
is "--from: the same snapshot" "${SUB_1}${TAB}open${TAB}-${TAB}$SUMMARY"$'\n'"${SUB_2}${TAB}open${TAB}${SUB_1}${TAB}Two" "$(tsv)"
nowhere "--from: the raw title"
: >"$tmp/empty.tsv"; run "$ITEM" --from "$tmp/empty.tsv"; check "--from an empty file" "$EXIT_NONE" "$rc"
run "$ITEM" --from "$tmp/no-such-file"; [ "$rc" != "$EXIT_OK" ] || { echo "  --from a missing file exits 0"; fails=$((fails+1)); }

# --- no key, failed reads, usage ------------------------------------------------------------------------------------------------
fresh nokey
adapter ''
run "$ITEM"; [ "$rc" != "$EXIT_OK" ] || { echo "  no tracker.children key exits 0"; fails=$((fails+1)); }
all="$out${out:+${err:+$'\n'}}$err"
is "no key: one line" 1 "$(grep -c . <<<"$all")"
grep -qi 'subtask' <<<"$all" || { echo "  no key: the line does not say that subtasks cannot be read: $all"; fails=$((fails+1)); }

fresh deadlist
child ${SUB_1} open - x; : >"$TD/children.fails"
run "$ITEM"; check "tracker.children fails" "$EXIT_FAILED" "$rc"
fresh deadshow
child ${SUB_1} open - "Do $PLANTED"
run "$ITEM"; check "read-item fails for an open subtask" "$EXIT_FAILED" "$rc"; nowhere "read-item fails"
fresh deadreader
child ${SUB_1} open - "Do $PLANTED"; planted ${SUB_1}; reader_mode fail
run "$ITEM"; check "the reader fails" "$EXIT_FAILED" "$rc"; nowhere "the reader fails"
fresh echoing
child ${SUB_1} open - "Do $PLANTED"; planted ${SUB_1}; reader_mode fail
AGENT_KIT_READER_TIMEOUT=1 run "$ITEM"; nowhere "a reader that echoes what it read"

fresh usage
run; check "no id" "$EXIT_USAGE" "$rc"
run ../x; check "a bad id" "$EXIT_USAGE" "$rc"
run "$ITEM" --nope; check "an unknown flag" "$EXIT_USAGE" "$rc"
run "$ITEM" --from; check "--from without a value" "$EXIT_USAGE" "$rc"
run -h; check "-h" "$EXIT_OK" "$rc"; contains "-h shows the usage" children-snapshot "$out"

exit "$((fails > 0))"
