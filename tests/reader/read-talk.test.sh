#!/usr/bin/env bash
# kit/bin/reader/read-talk: a change request's talk as fixed fields. One reader run takes every entry that is not the viewer's own, and
# none of their text reaches this session. The reader and the host are stubs (tests/reader/reader-stub.sh says what they fix).
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../reader/reader-stub.sh
source "$src/tests/reader/reader-stub.sh"
readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly EXIT_NONE=3
readonly EXIT_NO_READER=5
readonly CR=5
readonly TRIES=2
readonly OTHERS=3
readonly INDEX_SHIFT=100
readonly T_0900="2026-01-10T09:00:00Z"
readonly T_1100="2026-01-10T11:00:00Z"
readonly T_1200="2026-01-10T12:00:00Z"
readonly T_1300="2026-01-10T13:00:00Z"
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_READER_TIMEOUT
rt="$src/kit/bin/reader/read-talk"
[ -x "$rt" ] || { echo "  read-talk: $rt is missing or not executable"; exit 1; }
reader_start; reader_reset; project_start
export TMPDIR="$tmp/tmpdir"; mkdir -p "$TMPDIR"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
run() { OUT="$(cd "$P" && timeout "$RUN_LIMIT" "$rt" "$@" 2>"$tmp/err" </dev/null)"; RC=$?; ERR="$(cat "$tmp/err")"; }
lines() { printf '%s' "$OUT" | grep -c .; }
all() { jq -rs "$1" <<<"$OUT" 2>/dev/null; }
quiet_about() {
  lacks "$1: stdout" "$PLANTED_TOKEN" "$OUT"; lacks "$1: stderr" "$PLANTED_TOKEN" "$ERR"
  is "$1: no temporary file is left" "" "$(ls -A "$TMPDIR")"
}
talk() {   # four entries: the viewer's own, another's in a thread, one with no written_by, and a bot's
  jq -cs . <<<"$(entry me "$T_0900" "mine $PLANTED" owner)
$(entry alice "$T_1100" "alice says $PLANTED" other T_1)
$(entry bob "$T_1200" "bob says $PLANTED")
$(entry 'ci[bot]' "$T_1300" "bot says $PLANTED" other)"
}
fresh() { reader_reset; host_reset; host_talk "$(talk)"; }

run -h; check "-h" 0 "$RC"; contains "-h names the command" "read-talk" "$OUT$ERR"
for args in "" "$CR $CR" "$CR --since" "$CR --since yesterday" "$CR --thread" "$CR --since $T_1100 --thread T_1" "$CR --tool other" "$CR --bogus"; do
  fresh
  # shellcheck disable=SC2086
  run $args; check "usage '$args'" "$EXIT_USAGE" "$RC"; is "usage '$args': no reader" 0 "$(reader_calls)"
done

fresh; run "$CR"; check "all talk: exit" 0 "$RC"
is "all talk: one reader run for every entry" 1 "$(reader_calls)"
is "all talk: a line for each entry not the viewer's" "$OTHERS" "$(lines)"
is "all talk: who" 'alice,bob,ci[bot]' "$(all '[.[].who] | join(",")')"
is "all talk: written_by" "other,unknown,other" "$(all '[.[].written_by] | join(",")')"
is "all talk: at" "$T_1100,$T_1200,$T_1300" "$(all '[.[].at] | join(",")')"
is "all talk: url" "https://host.example/cr/5#$T_1100" "$(all '.[0].url')"
is "all talk: thread" "T_1 null null" "$(all '[.[].thread | tostring] | join(" ")')"
is "all talk: the reader's fields" "A made-up summary|src/a.ts|change|array" "$(all '.[0] | "\(.finding)|\(.place)|\(.asks)|\(.open_questions | type)"')"
is "all talk: the keys" "asks,at,bot,finding,kind,open_questions,place,thread,url,who,written_by" "$(all '[.[] | keys | join(",")] | unique | join(" ")')"
is "all talk: each line is one object" "$OTHERS" "$(while IFS= read -r l; do jq -e 'type == "object"' <<<"$l" >/dev/null && echo ok; done <<<"$OUT" | grep -c ok)"
contains "all talk: the raw text on stdin" "alice says $PLANTED" "$(reader_stdin)"
contains "all talk: every entry on stdin" "bot says $PLANTED" "$(reader_stdin)"
lacks "all talk: the viewer's own is not sent" "mine $PLANTED" "$(reader_stdin)"
lacks "all talk: no raw text in argv" "$PLANTED_TOKEN" "$(reader_argv)"
is "all talk: no open temporary file" "" "$(cat "$RD/open-files")"
quiet_about "all talk"

fresh; run "$CR" --since "$T_1100"; check "since: exit" 0 "$RC"; is "since: newer only" 'bob,ci[bot]' "$(all '[.[].who] | join(",")')"
lacks "since: the older entry is not sent" "alice says" "$(reader_stdin)"
fresh; run "$CR" --thread T_1; check "thread: exit" 0 "$RC"; is "thread: that thread only" alice "$(all '[.[].who] | join(",")')"
lacks "thread: others are not sent" "bob says" "$(reader_stdin)"
fresh; run "$CR" --since "$T_1300"; check "nothing new: exit" 0 "$RC"; is "nothing new: no output" "" "$OUT"

# a login is shown only when it is made of letters, digits, - _ . [ ]
for who in "$PLANTED" 'a`b' 'a$(b)' 'a<b' 'a/b'; do
  reader_reset; host_reset; host_talk "[$(entry "$who" "$T_1100" x other)]"; run "$CR"
  check "odd login '$who': exit" 0 "$RC"; is "odd login '$who': shown as ?" '?' "$(all '.[0].who')"
done
reader_reset; host_reset; host_talk "[$(entry 'A-b_c.9[x]' "$T_1100" x other)]"; run "$CR"; is "a plain login is kept" 'A-b_c.9[x]' "$(all '.[0].who')"

# --- the indexes the script gave ------------------------------------------------------------------------------------------------------
# The reader's answer for a run with these three entries, taken from a good run, then damaged.
fresh; run "$CR"
idx="$(grep -ho '"index"[[:space:]]*:[[:space:]]*[0-9]*' "$RD"/stdin.1 | grep -o '[0-9]*$' | jq -cs .)"
is "one index for each entry" "$OTHERS" "$(jq -r 'unique | length' <<<"${idx:-[]}")"
good="$(jq -c '{entries: map({index: ., finding: "f", place: "", asks: "none", open_questions: []})}' <<<"${idx:-[]}")"
damaged=(
  "$(jq -c 'del(.entries[0])' <<<"$good")"
  "$(jq -c --argjson shift "$INDEX_SHIFT" '.entries += [.entries[0] | .index += $shift]' <<<"$good")"
  "$(jq -c '.entries += [.entries[0]]' <<<"$good")"
  "$(jq -c '.entries[1].index = .entries[0].index' <<<"$good")"
  "$(jq -c --arg p "$PLANTED" '.entries[0].asks = $p' <<<"$good")"
  "$(jq -c --arg p "$PLANTED" '.entries[0].finding = "`" + $p' <<<"$good")"
  "$(jq -c --arg p "$PLANTED" '.entries[0].place = "$(" + $p' <<<"$good")"
  "$(jq -c --arg p "$PLANTED" '.entries[0].open_questions = ["<" + $p]' <<<"$good")"
  "$(jq -c --arg p "$PLANTED" '.entries[0].extra = $p' <<<"$good")"
  "$(jq -c 'del(.entries[0].place)' <<<"$good")"
)
i=0
for bad in "${damaged[@]}"; do
  i=$((i + 1))
  fresh; reader_mode files; printf '%s\n' "$bad" >"$RD/answer"; run "$CR"
  check "damaged answer $i: exit" "$EXIT_FAILED" "$RC"; is "damaged answer $i: one more try" "$TRIES" "$(reader_calls)"
  is "damaged answer $i: nothing on stdout" "" "$OUT"; quiet_about "damaged answer $i"
done

# --- failures --------------------------------------------------------------------------------------------------------------------------
fresh; reader_mode fail; run "$CR"; check "reader fails" "$EXIT_FAILED" "$RC"; is "reader fails: nothing on stdout" "" "$OUT"; quiet_about "reader fails"
fresh; reader_mode hang; AGENT_KIT_READER_TIMEOUT="$READER_LIMIT_SECONDS" run "$CR"
check "reader times out" "$EXIT_FAILED" "$RC"; is "reader times out: nothing on stdout" "" "$OUT"; quiet_about "reader times out"
fresh; echo "$EXIT_FAILED" >"$HOSTD/snapshot.rc"; run "$CR"; check "host fails" "$EXIT_FAILED" "$RC"; is "host fails: no reader" 0 "$(reader_calls)"
fresh; echo "$EXIT_NONE" >"$HOSTD/snapshot.rc"; run "$CR"; check "host has no change requests" "$EXIT_NONE" "$RC"
unset AGENT_KIT_READER
bin="$tmp/bin"; tools_without "$bin"
fresh; OUT="$(cd "$P" && PATH="$src/tests/lib/terminal-bin:$bin" timeout "$RUN_LIMIT" "$rt" "$CR" 2>"$tmp/err")"; RC=$?; ERR="$(cat "$tmp/err")"
check "no reader on this machine" "$EXIT_NO_READER" "$RC"; is "no reader: nothing on stdout" "" "$OUT"; quiet_about "no reader"

exit "$((fails > 0))"
