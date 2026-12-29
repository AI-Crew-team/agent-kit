#!/usr/bin/env bash
# kit/bin/stages/tracker-moment [--run] MOMENT N [N...]: a stage announces a moment; the project's `tracker.moments` map and its
# write mode (`tracker.writes`) decide what happens. Fixture repo, adapters and the fake tracker command are made up; no tracker is reached.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly ITEM_FIRST=12
readonly ITEM_SECOND=13
readonly ITEM_THIRD=14
readonly ITEM_OTHER=7
readonly ITEM_SLICE=12.1
readonly WANT_LINES_TWO=2
readonly WANT_LINES_THREE=3
readonly WANT_LOG_ROWS_TWO=2
readonly WANT_LOG_ROWS_THREE=3
readonly SHOW_BYTES_SHORT=300
readonly SHOW_BYTES_MEDIUM=400
readonly SHOW_BYTES=600
readonly MOMENT_NUMBER=3
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
tm="$src/kit/bin/stages/tracker-moment"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first
mkdir -p "$repo/sub/deeper"

# The fake tracker command: records its arguments in $CALLS and its working folder in $CWDS. `fail-on ID` fails for that id.
export CALLS="$tmp/calls" CWDS="$tmp/cwds"
cat >"$tmp/rec.sh" <<'S'
#!/bin/sh
echo "$*" >>"$CALLS"
pwd -P >>"$CWDS"
S
cat >"$tmp/flaky.sh" <<S
#!/bin/sh
echo "\$*" >>"\$CALLS"
if [ "\$1" = $ITEM_SECOND ]; then echo "boom for \$1" >&2; exit 3; fi
S
cat >"$tmp/fail.sh" <<'S'
#!/bin/sh
echo "$*" >>"$CALLS"
echo "tracker said no: $*" >&2
exit 3
S
rec="sh $tmp/rec.sh"
adapter="$tmp/agent-kit.json"
reset() { rm -f "$CALLS" "$CWDS"; rm -rf "$tmp/state"; }
calls() { if [ -f "$CALLS" ]; then wc -l <"$CALLS" | tr -d ' '; else echo 0; fi; }
nocalls() { [ ! -s "$CALLS" ] || { echo "  $1: a command ran: $(head -c "$SHOW_BYTES_SHORT" "$CALLS")"; fails=$((fails+1)); }; }
line_in() { grep -qxF -- "$2" <<<"$3" || { echo "  $1: no line '$2' in: $(head -c "$SHOW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
lines_are() {   # lines_are LABEL OUTPUT WANT: the output is exactly WANT lines long
  local n; n="$(grep -c '' <<<"$2")"; [ -n "$2" ] || n=0
  [ "$n" = "$3" ] || { echo "  $1: $n lines, want $3: $(head -c "$SHOW_BYTES" <<<"$2")"; fails=$((fails+1)); }
}

# The eight moments of the brief, each moving the item to the status its example uses.
moments_json() {
  jq -n --arg r "$rec" '{
    "planning-started": ($r + " move <N> planning"),
    "spec-approved": null,
    "build-started": ($r + " move <N> in-progress"),
    "build-finished": ($r + " move <N> review"),
    "landed": ($r + " move <N> dev-testing"),
    "release-checked": ($r + " move <N> ready-for-release"),
    "released": ($r + " move <N> done --close"),
    "sent-back": ($r + " move <N> in-progress")}'
}
# cfg MODE [JQ-FILTER]: the adapter with writes MODE and the eight moments; the filter edits the result.
cfg() {
  jq -n --arg w "$1" --argjson m "$(moments_json)" '{tracker: {name: "fake", writes: $w, moments: $m}}' | jq "${2:-.}" >"$adapter"
  export AGENT_KIT_PROJECT="$adapter"
}
run() { out="$( cd "${DIR:-$repo}" && "$tm" "$@" 2>&1 )"; rc=$?; }
runo() { out="$( cd "${DIR:-$repo}" && "$tm" "$@" 2>/dev/null )"; rc=$?; }   # stdout only

[ -x "$tm" ] || { echo "  kit/bin/stages/tracker-moment is missing or not executable"; fails=$((fails+1)); }

# --- 1: mode auto runs the command with <N> replaced ----------------------------------------------------------------------
reset; cfg auto
run build-started "$ITEM_FIRST"; check "auto: build-started $ITEM_FIRST" 0 "$rc"
line_in "auto: ran line" "ran: $rec move $ITEM_FIRST in-progress" "$out"
lines_are "auto: one line" "$out" 1
[ "$(cat "$CALLS" 2>/dev/null)" = "move $ITEM_FIRST in-progress" ] || { echo "  auto: the command was not run with the id: '$(cat "$CALLS" 2>/dev/null)'"; fails=$((fails+1)); }
# every moment of the table runs its own command
for pair in planning-started:planning build-started:in-progress build-finished:review landed:dev-testing release-checked:ready-for-release \
  "released:done --close" sent-back:in-progress; do
  m="${pair%%:*}" st="${pair#*:}"
  reset; run "$m" "$ITEM_OTHER"; check "auto: $m" 0 "$rc"
  line_in "auto: $m ran line" "ran: $rec move $ITEM_OTHER $st" "$out"
  [ "$(cat "$CALLS" 2>/dev/null)" = "move $ITEM_OTHER $st" ] || { echo "  auto: $m ran '$(cat "$CALLS" 2>/dev/null)', want 'move $ITEM_OTHER $st'"; fails=$((fails+1)); }
done
# the command runs in the repo root, from a subfolder too
reset; DIR="$repo/sub/deeper" run build-started "$ITEM_FIRST"; check "auto: from a subfolder" 0 "$rc"
[ "$(cat "$CWDS" 2>/dev/null)" = "$repo" ] || { echo "  auto: the command ran in '$(cat "$CWDS" 2>/dev/null)', want the repo root $repo"; fails=$((fails+1)); }
# every <N> in the command is replaced
reset; cfg auto '.tracker.moments["build-started"] = "sh '"$tmp"'/rec.sh <N> and <N>"'
run build-started "$ITEM_FIRST"; check "auto: two <N>" 0 "$rc"; line_in "auto: two <N> replaced" "ran: $rec $ITEM_FIRST and $ITEM_FIRST" "$out"
# an id that is not a number (`ABC-12`, `12.1`) is passed as given
cfg auto; reset; run build-started ABC-12; check "auto: ABC-12" 0 "$rc"; line_in "auto: ABC-12 ran line" "ran: $rec move ABC-12 in-progress" "$out"
reset; run build-started "$ITEM_SLICE"; check "auto: $ITEM_SLICE" 0 "$rc"; line_in "auto: $ITEM_SLICE ran line" "ran: $rec move $ITEM_SLICE in-progress" "$out"

# --- 2: mode ask proposes; --run runs ---------------------------------------------------------------------------------------
reset; cfg ask
run build-started "$ITEM_FIRST"; check "ask: build-started $ITEM_FIRST" 0 "$rc"
line_in "ask: proposed line" "proposed: $rec move $ITEM_FIRST in-progress" "$out"; lines_are "ask: one line" "$out" 1
nocalls "ask"
run --run build-started "$ITEM_FIRST"; check "ask --run" 0 "$rc"
line_in "ask --run: ran line" "ran: $rec move $ITEM_FIRST in-progress" "$out"
[ "$(cat "$CALLS" 2>/dev/null)" = "move $ITEM_FIRST in-progress" ] || { echo "  ask --run: the command did not run: '$(cat "$CALLS" 2>/dev/null)'"; fails=$((fails+1)); }
reset; cfg auto; run --run build-started "$ITEM_FIRST"; check "auto --run" 0 "$rc"; line_in "auto --run: ran line" "ran: $rec move $ITEM_FIRST in-progress" "$out"
[ "$(calls)" = 1 ] || { echo "  auto --run: the command ran $(calls) times, want 1"; fails=$((fails+1)); }

# --- 3: mode never runs nothing, shows a line for the owner -------------------------------------------------------------------
reset; cfg never
run build-started "$ITEM_FIRST"; check "never: build-started $ITEM_FIRST" 0 "$rc"
line_in "never: owner line" "owner: $rec move $ITEM_FIRST in-progress" "$out"; lines_are "never: one line" "$out" 1
nocalls "never"
run --run build-started "$ITEM_FIRST"; check "never --run" 0 "$rc"
line_in "never --run: owner line" "owner: $rec move $ITEM_FIRST in-progress" "$out"; nocalls "never --run"

# --- 4: owner:, null and agent: values --------------------------------------------------------------------------------------
for mode in auto ask never; do
  reset; cfg "$mode" '.tracker.moments["landed"] = "owner: move <N> to \"In QA\""'
  run landed "$ITEM_FIRST"; check "$mode: owner: value" 0 "$rc"; line_in "$mode: owner: text, <N> replaced" 'owner: move '"$ITEM_FIRST"' to "In QA"' "$out"
  lines_are "$mode: owner: one line" "$out" 1; nocalls "$mode: owner: value"
  run --run landed "$ITEM_FIRST"; check "$mode --run: owner: value" 0 "$rc"; line_in "$mode --run: owner: text" 'owner: move '"$ITEM_FIRST"' to "In QA"' "$out"; nocalls "$mode --run: owner: value"
  reset; cfg "$mode"   # spec-approved is null in the default map
  run spec-approved "$ITEM_FIRST"; check "$mode: null" 0 "$rc"; line_in "$mode: null prints nothing" "nothing" "$out"; lines_are "$mode: null one line" "$out" 1
  run --run spec-approved "$ITEM_FIRST"; check "$mode --run: null" 0 "$rc"; line_in "$mode --run: null prints nothing" "nothing" "$out"; nocalls "$mode: null"
done
reset; cfg auto '.tracker.moments["landed"] = "agent: use the tracker tools to move <N> to In QA"'
run landed "$ITEM_FIRST"; check "auto: agent: value" 0 "$rc"; line_in "auto: agent line" "agent: use the tracker tools to move $ITEM_FIRST to In QA" "$out"
lines_are "auto: agent one line" "$out" 1; nocalls "auto: agent value"
run --run landed "$ITEM_FIRST"; check "auto --run: agent: value" 0 "$rc"; line_in "auto --run: agent line" "agent: use the tracker tools to move $ITEM_FIRST to In QA" "$out"; nocalls "auto --run: agent value"
cfg ask '.tracker.moments["landed"] = "agent: use the tracker tools to move <N> to In QA"'
run landed "$ITEM_FIRST"; check "ask: agent: value" 0 "$rc"; line_in "ask: proposed-agent line" "proposed-agent: use the tracker tools to move $ITEM_FIRST to In QA" "$out"
lines_are "ask: agent one line" "$out" 1; nocalls "ask: agent value"
cfg never '.tracker.moments["landed"] = "agent: use the tracker tools to move <N> to In QA"'
run landed "$ITEM_FIRST"; check "never: agent: value" 0 "$rc"; line_in "never: agent value is an owner line" "owner: use the tracker tools to move $ITEM_FIRST to In QA" "$out"
lines_are "never: agent one line" "$out" 1; nocalls "never: agent value"

# --- 5: a failing command is exit 1 with its stderr; bad input is exit 2 and names what is missing -----------------------------
reset; cfg auto '.tracker.moments["build-started"] = "sh '"$tmp"'/fail.sh <N>"'
run build-started "$ITEM_FIRST"; check "a failing command" 1 "$rc"; contains "a failing command: its stderr" "tracker said no: $ITEM_FIRST" "$out"
lacks "a failing command is not reported as ran" "ran:" "$out"
reset; cfg ask '.tracker.moments["build-started"] = "sh '"$tmp"'/fail.sh <N>"'
run --run build-started "$ITEM_FIRST"; check "a failing command under --run" 1 "$rc"; contains "a failing command under --run: its stderr" "tracker said no: $ITEM_FIRST" "$out"
# stdout holds the lines, stderr the command's complaint
reset; cfg auto '.tracker.moments["build-started"] = "sh '"$tmp"'/flaky.sh <N>"'
runo build-started "$ITEM_FIRST" "$ITEM_SECOND" "$ITEM_THIRD"; check "stdout only, one failing id" 1 "$rc"; lacks "stderr stays off stdout" "boom for $ITEM_SECOND" "$out"

reset; cfg auto
run nonsense "$ITEM_FIRST"; check "unknown moment" "$EXIT_USAGE" "$rc"; contains "unknown moment: names it" "nonsense" "$out"; nocalls "unknown moment"
run build-start "$ITEM_FIRST"; check "a moment name with a typo" "$EXIT_USAGE" "$rc"; contains "typo: names it" "build-start" "$out"
cfg auto 'del(.tracker.writes)'
run build-started "$ITEM_FIRST"; check "missing writes" "$EXIT_USAGE" "$rc"; contains "missing writes: names the key" "writes" "$out"; nocalls "missing writes"
cfg auto '.tracker.writes = "sometimes"'
run build-started "$ITEM_FIRST"; check "writes with an unknown value" "$EXIT_USAGE" "$rc"; contains "unknown writes value: names the key" "writes" "$out"; nocalls "unknown writes value"
for key in planning-started spec-approved build-started build-finished landed release-checked released sent-back; do
  cfg auto "del(.tracker.moments[\"$key\"])"
  run "$key" "$ITEM_FIRST"; check "missing moment key $key" "$EXIT_USAGE" "$rc"; contains "missing moment key $key: names it" "$key" "$out"; nocalls "missing moment key $key"
done
# a key that is missing blocks every moment, not only its own: a map that lacks one of the eight is not a decision
cfg auto 'del(.tracker.moments["released"])'
run build-started "$ITEM_FIRST"; check "a map lacking released, asked for build-started" "$EXIT_USAGE" "$rc"; contains "a map lacking released: names it" "released" "$out"; nocalls "a map lacking released"
# a null value is a decision, not a missing key
cfg auto '.tracker.moments["released"] = null'
run released "$ITEM_FIRST"; check "released: null is present" 0 "$rc"; line_in "released: null prints nothing" "nothing" "$out"
# no moments map and no set_status
cfg auto 'del(.tracker.moments)'
run build-started "$ITEM_FIRST"; check "no moments map, no set_status" "$EXIT_USAGE" "$rc"; contains "no moments map: names it" "moments" "$out"
# no adapter at all
unset AGENT_KIT_PROJECT; DIR="$tmp" run build-started "$ITEM_FIRST"; check "outside a project, no adapter" "$EXIT_USAGE" "$rc"
reset; cfg auto
run; check "no arguments" "$EXIT_USAGE" "$rc"
run build-started; check "no id" "$EXIT_USAGE" "$rc"
run --run; check "--run alone" "$EXIT_USAGE" "$rc"

# --- 6: the legacy mode is gone: set_status and no moments map is exit 2, and the message names /scaffold ---------------------------
jq -n --arg c "$rec set-status <N>" '{tracker: {set_status: $c}}' >"$adapter"; export AGENT_KIT_PROJECT="$adapter"
for m in planning-started spec-approved build-started build-finished landed release-checked released sent-back; do
  reset; run "$m" "$ITEM_FIRST"; check "only set_status: $m is refused" "$EXIT_USAGE" "$rc"
  contains "only set_status: $m names /scaffold" "/scaffold" "$out"; contains "only set_status: $m names the moments map" "moments" "$out"
  lacks "only set_status: $m prints no legacy line" "legacy" "$out"; lacks "only set_status: $m prints no ran line" "ran:" "$out"
  nocalls "only set_status: $m"
done
reset; run build-started "$ITEM_FIRST" "$ITEM_SECOND"; check "only set_status, two ids" "$EXIT_USAGE" "$rc"; nocalls "only set_status, two ids"
[ ! -s "$tmp/state/moments.jsonl" ] || { echo "  only set_status: a refused call wrote a moments row"; fails=$((fails+1)); }
# with writes next to set_status and no moments, still refused
jq -n --arg c "$rec set-status <N>" '{tracker: {writes: "auto", set_status: $c}}' >"$adapter"
reset; run build-started "$ITEM_FIRST"; check "writes and set_status, no moments map" "$EXIT_USAGE" "$rc"; contains "writes and set_status: names /scaffold" "/scaffold" "$out"; nocalls "writes and set_status"
# a moments map next to a leftover set_status key: the moments command runs, set_status is ignored
jq -n --arg c "$rec set-status <N>" --argjson m "$(moments_json)" '{tracker: {writes: "auto", set_status: $c, moments: $m}}' >"$adapter"
reset; run build-started "$ITEM_FIRST"; check "set_status and moments" 0 "$rc"
[ "$(cat "$CALLS" 2>/dev/null)" = "move $ITEM_FIRST in-progress" ] || { echo "  set_status and moments: ran '$(cat "$CALLS" 2>/dev/null)', want the moments command"; fails=$((fails+1)); }
lacks "set_status and moments: no legacy line" "legacy:" "$out"
cfg auto; reset; run build-started "$ITEM_FIRST"; lacks "a migrated project: no legacy line" "legacy:" "$out"
# the script's own help and source describe no legacy mode
helptext="$(bash "$tm" --help 2>&1)"
lacks "--help: no legacy mode" "egacy" "$helptext"; lacks "--help: no set_status" "set_status" "$helptext"
[ "$(/usr/bin/grep -ci 'legacy' "$tm")" = 0 ] || { echo "  kit/bin/stages/tracker-moment still mentions legacy"; fails=$((fails+1)); }

# --- 7: several ids: one line each, every id is tried ------------------------------------------------------------------------------
reset; cfg auto
run build-started "$ITEM_FIRST" "$ITEM_SECOND" "$ITEM_THIRD"; check "auto: three ids" 0 "$rc"
lines_are "auto: three ids, three lines" "$out" "$WANT_LINES_THREE"
line_in "auto: id $ITEM_FIRST" "ran: $rec move $ITEM_FIRST in-progress" "$out"; line_in "auto: id $ITEM_SECOND" "ran: $rec move $ITEM_SECOND in-progress" "$out"; line_in "auto: id $ITEM_THIRD" "ran: $rec move $ITEM_THIRD in-progress" "$out"
[ "$(cat "$CALLS" 2>/dev/null)" = "$(printf 'move '"$ITEM_FIRST"' in-progress\nmove '"$ITEM_SECOND"' in-progress\nmove '"$ITEM_THIRD"' in-progress')" ] || { echo "  auto: three ids ran in the wrong order or not all: '$(tr '\n' ';' <"$CALLS" 2>/dev/null)'"; fails=$((fails+1)); }
reset; cfg ask; run build-started "$ITEM_FIRST" "$ITEM_SECOND"; lines_are "ask: two ids, two lines" "$out" "$WANT_LINES_TWO"; line_in "ask: id $ITEM_SECOND" "proposed: $rec move $ITEM_SECOND in-progress" "$out"; nocalls "ask: two ids"
reset; cfg never; run build-started "$ITEM_FIRST" "$ITEM_SECOND"; lines_are "never: two ids, two lines" "$out" "$WANT_LINES_TWO"; line_in "never: id $ITEM_SECOND" "owner: $rec move $ITEM_SECOND in-progress" "$out"; nocalls "never: two ids"
reset; cfg auto; run spec-approved "$ITEM_FIRST" "$ITEM_SECOND" "$ITEM_THIRD"; lines_are "null: three ids, three lines" "$out" "$WANT_LINES_THREE"
# a failure on the middle id stops nothing: the others run, and the exit is 1
reset; cfg auto '.tracker.moments["build-started"] = "sh '"$tmp"'/flaky.sh <N>"'
run build-started "$ITEM_FIRST" "$ITEM_SECOND" "$ITEM_THIRD"; check "three ids, the second fails" 1 "$rc"
line_in "the first id ran" "ran: sh $tmp/flaky.sh $ITEM_FIRST" "$out"; line_in "the third id ran" "ran: sh $tmp/flaky.sh $ITEM_THIRD" "$out"
contains "the failing id's stderr" "boom for $ITEM_SECOND" "$out"
[ "$(cat "$CALLS" 2>/dev/null)" = "$(printf ''"$ITEM_FIRST"'\n13\n14')" ] || { echo "  every id is tried: ran '$(tr '\n' ';' <"$CALLS" 2>/dev/null)'"; fails=$((fails+1)); }

# --- tracker.parent_only: build-finished, landed and release-checked move the parent and leave its slices --------------------------------
# A slice is an id on the `Slices:` line of a handoff (playtest-handoff.md, or playtest.md on the fast track) under <private_dir>/features.
readonly SLICES_ANNOUNCED=3
mkdir -p "$repo/private/features/$ITEM_FIRST-one" "$repo/private/features/$ITEM_OTHER-two"
printf 'Head: x\nSlices: #%s, %s\n' "$ITEM_SECOND" "$ITEM_SLICE" >"$repo/private/features/$ITEM_FIRST-one/playtest-handoff.md"
printf 'Slices: %s\n' "$ITEM_THIRD" >"$repo/private/features/$ITEM_OTHER-two/playtest.md"
moved() { tr '\n' ';' <"$CALLS" 2>/dev/null; }
moved_ids() { sed 's/^move //; s/ .*//' "$CALLS" 2>/dev/null | tr '\n' ' '; }
for pair in build-finished:review landed:dev-testing release-checked:ready-for-release; do
  m="${pair%%:*}" st="${pair#*:}"
  reset; cfg auto '.tracker.parent_only = true'
  run "$m" "$ITEM_FIRST" "#$ITEM_SECOND" "$ITEM_SLICE" "$ITEM_OTHER" "$ITEM_THIRD"; check "parent_only: $m" 0 "$rc"
  [ "$(moved)" = "move $ITEM_FIRST $st;move $ITEM_OTHER $st;" ] || { echo "  parent_only: $m moved '$(moved)', want only the parents"; fails=$((fails+1)); }
  [ "$(grep -cx nothing <<<"$out")" = "$SLICES_ANNOUNCED" ] || { echo "  parent_only: $m: want 'nothing' for each slice: $out"; fails=$((fails+1)); }
  for off in . '.tracker.parent_only = false'; do
    reset; cfg auto "$off"; run "$m" "$ITEM_FIRST" "$ITEM_SECOND"
    [ "$(moved)" = "move $ITEM_FIRST $st;move $ITEM_SECOND $st;move $ITEM_SLICE $st;" ] || { echo "  no parent_only ($off): $m moved '$(moved)', want the slice too"; fails=$((fails+1)); }
  done
done
for pair in build-started:in-progress sent-back:in-progress; do
  m="${pair%%:*}" st="${pair#*:}"; reset; cfg auto '.tracker.parent_only = true'; run "$m" "$ITEM_SECOND" "$ITEM_FIRST"
  [ "$(moved)" = "move $ITEM_SECOND $st;move $ITEM_FIRST $st;" ] || { echo "  parent_only: $m moved '$(moved)', want the slice too"; fails=$((fails+1)); }
done
reset; cfg ask '.tracker.parent_only = true'; run landed "$ITEM_FIRST" "$ITEM_SECOND"; line_in "parent_only, ask: the parent" "proposed: $rec move $ITEM_FIRST dev-testing" "$out"; lacks "parent_only, ask: no slice" "move $ITEM_SECOND" "$out"
reset; cfg never '.tracker.parent_only = true'; run landed "$ITEM_SECOND"; line_in "parent_only, never: no line for a slice" nothing "$out"
reset; cfg auto '.tracker.parent_only = true | .private_dir = "planning"'; run landed "$ITEM_SECOND"; line_in "parent_only reads private_dir" "ran: $rec move $ITEM_SECOND dev-testing" "$out"
git -C "$repo" worktree add -q "$tmp/wt" 2>/dev/null
reset; cfg auto '.tracker.parent_only = true'; DIR="$tmp/wt" run landed "$ITEM_SECOND"; line_in "parent_only in a linked worktree" nothing "$out"
for bad in '"yes"' 1 null '[]'; do
  reset; cfg auto ".tracker.parent_only = $bad"; run landed "$ITEM_FIRST"; check "parent_only $bad" "$EXIT_USAGE" "$rc"; contains "parent_only $bad: names the key" "tracker.parent_only" "$out"; nocalls "parent_only $bad"
done

# --- the filed slices of an item come from its Slices: line, not from the caller ---------------------------------------------------------
readonly ITEM_BAD=20 ITEM_TWICE=21 ITEM_LONE=22 ITEM_ON_LINE=30
reset; cfg auto '.tracker.parent_only = true'; run released "$ITEM_FIRST"
[ "$(moved)" = "move $ITEM_SECOND done --close;move $ITEM_SLICE done --close;move $ITEM_FIRST done --close;" ] || { echo "  released: moved '$(moved)', want the slices, then the item"; fails=$((fails+1)); }
for m in build-finished landed release-checked; do
  reset; cfg auto; run "$m" "#$ITEM_FIRST"; check "slices: $m" 0 "$rc"
  [ "$(moved_ids)" = "$ITEM_FIRST $ITEM_SECOND $ITEM_SLICE " ] || { echo "  $m: moved '$(moved)', want the item, then its slices"; fails=$((fails+1)); }
done
reset; cfg auto; run landed "$ITEM_OTHER"; [ "$(moved_ids)" = "$ITEM_OTHER $ITEM_THIRD " ] || { echo "  slices from playtest.md: moved '$(moved)'"; fails=$((fails+1)); }
# ids typed as before run once, in the right order for released
reset; cfg auto; run released "$ITEM_FIRST" "$ITEM_SECOND" "$ITEM_SLICE"; lines_are "released: ids typed too" "$out" "$WANT_LINES_THREE"
[ "$(moved_ids)" = "$ITEM_SECOND $ITEM_SLICE $ITEM_FIRST " ] || { echo "  released, ids typed too: moved '$(moved)'"; fails=$((fails+1)); }
# the other moments move the item alone; --slices takes the slices in, next to --run in any order
for m in build-started sent-back; do reset; cfg auto; run "$m" "$ITEM_FIRST"; lines_are "$m: the item alone" "$out" 1; done
reset; cfg auto; run --slices sent-back "$ITEM_FIRST"; lines_are "--slices sent-back" "$out" "$WANT_LINES_THREE"
reset; cfg ask; run --slices --run sent-back "$ITEM_FIRST"; lines_are "--slices --run" "$out" "$WANT_LINES_THREE"; line_in "--slices --run: ran" "ran: $rec move $ITEM_SLICE in-progress" "$out"
reset; cfg ask; run --run --slices sent-back "$ITEM_FIRST"; line_in "--run --slices: ran" "ran: $rec move $ITEM_SLICE in-progress" "$out"
# released: an item stays open when the command of one of its slices failed; another item in the same call still moves
reset; cfg auto '.tracker.moments.released = "sh '"$tmp"'/flaky.sh <N>"'; run released "$ITEM_FIRST" "$ITEM_OTHER"; check "released, a slice fails" 1 "$rc"
[ "$(moved)" = "$ITEM_SECOND;$ITEM_SLICE;$ITEM_THIRD;$ITEM_OTHER;" ] || { echo "  released, a slice fails: ran '$(moved)', want all but item $ITEM_FIRST"; fails=$((fails+1)); }
contains "released, a slice fails: says so" "released $ITEM_FIRST was not run" "$out"
# a line that is no list of ids: the item and the good ids move, the bad one is named
mkdir -p "$repo/private/features/$ITEM_BAD-bad" "$repo/private/features/$ITEM_LONE-lone" "$repo/private/features/$ITEM_TWICE-a" "$repo/private/features/$ITEM_TWICE-b"
printf 'Slices: #%s, (x)\n' "$ITEM_ON_LINE" >"$repo/private/features/$ITEM_BAD-bad/playtest-handoff.md"
reset; cfg auto; run landed "$ITEM_BAD"; check "a bad id on the line" 1 "$rc"; contains "a bad id: named" "'(x)'" "$out"; contains "a bad id: the others move" "move $ITEM_ON_LINE dev-testing" "$out"
printf 'Slices: none (a lone item)\n' >"$repo/private/features/$ITEM_LONE-lone/playtest-handoff.md"
reset; cfg auto; run landed "$ITEM_LONE"; check "Slices: none" 0 "$rc"; lines_are "Slices: none" "$out" 1
reset; cfg auto; run landed "$ITEM_TWICE"; check "two folders of one item" 1 "$rc"; contains "two folders: named" "more than one folder" "$out"; contains "two folders: the item moves" "move $ITEM_TWICE dev-testing" "$out"
rm -rf "$repo/private/features/$ITEM_BAD-bad" "$repo/private/features/$ITEM_LONE-lone" "$repo/private/features/$ITEM_TWICE-a" "$repo/private/features/$ITEM_TWICE-b"

# --- after /release: the handoff folder is archived to <private_dir>/shipped, the slices are read from there ----------------------------
readonly ITEM_SHIP=40 SHIP_S1=41 SHIP_S2=42 ITEM_SHIP_FAST=43 SHIP_FAST_S=44 ITEM_BOTH=45 BOTH_FEAT_S=46 BOTH_SHIP_S=47
readonly ITEM_SHIP_TWICE=48 ITEM_SHIP_NONE=49 ITEM_E2E=50 E2E_S1=51 E2E_S2=52
shp="$repo/private/shipped"; feat="$repo/private/features"
mkdir -p "$shp/$ITEM_SHIP-done" "$shp/$ITEM_SHIP_FAST-fast" "$shp/$ITEM_BOTH-both" "$feat/$ITEM_BOTH-both"
printf 'Head: x\nSlices: #%s, %s\n' "$SHIP_S1" "$SHIP_S2" >"$shp/$ITEM_SHIP-done/playtest-handoff.md"
printf 'Slices: %s\n' "$SHIP_FAST_S" >"$shp/$ITEM_SHIP_FAST-fast/playtest.md"
printf 'Slices: %s\n' "$BOTH_FEAT_S" >"$feat/$ITEM_BOTH-both/playtest-handoff.md"
printf 'Slices: %s\n' "$BOTH_SHIP_S" >"$shp/$ITEM_BOTH-both/playtest-handoff.md"
reset; cfg auto; run released "$ITEM_SHIP"; check "shipped: released" 0 "$rc"
[ "$(moved_ids)" = "$SHIP_S1 $SHIP_S2 $ITEM_SHIP " ] || { echo "  shipped: released moved '$(moved)', want the slices from shipped/, then the item"; fails=$((fails+1)); }
reset; cfg auto; run landed "$ITEM_SHIP"; check "shipped: landed" 0 "$rc"
[ "$(moved_ids)" = "$ITEM_SHIP $SHIP_S1 $SHIP_S2 " ] || { echo "  shipped: landed moved '$(moved)', want the item, then its slices from shipped/"; fails=$((fails+1)); }
reset; cfg auto; run landed "$ITEM_SHIP_FAST"; check "shipped: playtest.md" 0 "$rc"
[ "$(moved_ids)" = "$ITEM_SHIP_FAST $SHIP_FAST_S " ] || { echo "  shipped: playtest.md fallback moved '$(moved)'"; fails=$((fails+1)); }
reset; cfg auto; run landed "$ITEM_BOTH"; check "features/ and shipped/ both exist" 0 "$rc"
[ "$(moved_ids)" = "$ITEM_BOTH $BOTH_FEAT_S " ] || { echo "  features/ must win over shipped/: moved '$(moved)'"; fails=$((fails+1)); }
mkdir -p "$shp/$ITEM_SHIP_TWICE-a" "$shp/$ITEM_SHIP_TWICE-b"
reset; cfg auto; run landed "$ITEM_SHIP_TWICE"; check "two shipped folders of one item" 1 "$rc"
contains "two shipped folders: the first is named" "$ITEM_SHIP_TWICE-a" "$out"; contains "two shipped folders: the second is named" "$ITEM_SHIP_TWICE-b" "$out"
contains "two shipped folders: the item moves" "move $ITEM_SHIP_TWICE dev-testing" "$out"
reset; cfg auto; run landed "$ITEM_SHIP_NONE"; check "no folder anywhere" 0 "$rc"; lines_are "no folder anywhere: the item alone" "$out" 1
# end to end: /release archives the folder, then marks the item released
mkdir -p "$feat/$ITEM_E2E-e2e"; echo summary >"$feat/$ITEM_E2E-e2e/playtest.md"
printf 'Slices: #%s, %s\n' "$E2E_S1" "$E2E_S2" >"$feat/$ITEM_E2E-e2e/playtest-handoff.md"
reset; cfg ask; run released "$ITEM_E2E"; check "e2e: propose before archiving" 0 "$rc"
line_in "e2e: first slice proposed" "proposed: $rec move $E2E_S1 done --close" "$out"; line_in "e2e: second slice proposed" "proposed: $rec move $E2E_S2 done --close" "$out"
lines_are "e2e: slices and item proposed" "$out" "$WANT_LINES_THREE"; nocalls "e2e: propose"
archive_out="$(cd "$repo" && "$src/kit/bin/landing/handoff-archive" --apply "$ITEM_E2E" 2>&1)" ||
  { echo "  e2e: handoff-archive --apply failed: $(head -c "$SHOW_BYTES" <<<"$archive_out")"; fails=$((fails+1)); }
[ ! -e "$feat/$ITEM_E2E-e2e" ] || { echo "  e2e: the features folder is still there after the archive"; fails=$((fails+1)); }
reset; run --run released "$ITEM_E2E"; check "e2e: --run after the archive" 0 "$rc"
[ "$(moved_ids)" = "$E2E_S1 $E2E_S2 $ITEM_E2E " ] || { echo "  e2e: after the archive --run released moved '$(moved)', want the slices, then the item"; fails=$((fails+1)); }
# parent_only reads the slices of an archived item from shipped/ too: build-finished, landed and release-checked leave them alone
readonly ITEM_PO=60 PO_S1=61 PO_S2=62 ITEM_SEQ=63 SEQ_S=13
readonly PO_SLICES_ANNOUNCED=2
mkdir -p "$shp/$ITEM_PO-po" "$shp/$ITEM_SEQ-seq"
printf 'Head: x\nSlices: #%s, %s\n' "$PO_S1" "$PO_S2" >"$shp/$ITEM_PO-po/playtest-handoff.md"
printf 'Slices: %s\n' "$SEQ_S" >"$shp/$ITEM_SEQ-seq/playtest-handoff.md"
for pair in build-finished:review landed:dev-testing release-checked:ready-for-release; do
  m="${pair%%:*}" st="${pair#*:}"
  reset; cfg auto '.tracker.parent_only = true'; run "$m" "$ITEM_PO" "$PO_S1" "$PO_S2"; check "parent_only, shipped: $m" 0 "$rc"
  [ "$(moved)" = "move $ITEM_PO $st;" ] || { echo "  parent_only, shipped: $m moved '$(moved)', want only the parent"; fails=$((fails+1)); }
  [ "$(grep -cx nothing <<<"$out")" = "$PO_SLICES_ANNOUNCED" ] || { echo "  parent_only, shipped: $m: want 'nothing' for each slice: $out"; fails=$((fails+1)); }
  reset; cfg auto '.tracker.parent_only = true'; run "$m" "$PO_S1"; check "parent_only, shipped, slice alone: $m" 0 "$rc"
  line_in "parent_only, shipped, slice alone: $m prints nothing" nothing "$out"; nocalls "parent_only, shipped, slice alone: $m"
done
reset; cfg auto '.tracker.parent_only = true'; run released "$ITEM_PO"; check "parent_only, shipped: released" 0 "$rc"
[ "$(moved_ids)" = "$PO_S1 $PO_S2 $ITEM_PO " ] || { echo "  parent_only, shipped: released moved '$(moved)', want the slices, then the item"; fails=$((fails+1)); }
# released, a slice of an archived item fails, then a rerun succeeds: the item waits, then closes after its slices
reset; cfg auto '.tracker.moments.released = "sh '"$tmp"'/flaky.sh <N>"'; run released "$ITEM_SEQ"; check "shipped: released, a slice fails" 1 "$rc"
[ "$(moved_ids)" = "$SEQ_S " ] || { echo "  shipped: released, a slice fails: ran '$(moved)', want only the failing slice"; fails=$((fails+1)); }
contains "shipped: released, a slice fails: says so" "released $ITEM_SEQ was not run" "$out"
reset; cfg auto; run released "$ITEM_SEQ"; check "shipped: released, the rerun" 0 "$rc"
[ "$(moved_ids)" = "$SEQ_S $ITEM_SEQ " ] || { echo "  shipped: released, the rerun moved '$(moved)', want the slice, then the item"; fails=$((fails+1)); }
rm -rf "$shp" "$feat/$ITEM_BOTH-both"

# --- the log: moments.jsonl next to checks.jsonl --------------------------------------------------------------------------------------
# One JSON row per id: ts, repo, moment, id, outcome. The outcome is the line's first word (ran, proposed, agent,
# proposed-agent, owner, nothing), or `failed` for a command that failed. It never goes into checks.jsonl: stage-log counts
# every row there as a done-claim.
log="$tmp/state/moments.jsonl"
reset; cfg auto
run build-started "$ITEM_FIRST" "$ITEM_SECOND"; check "log: auto, two ids" 0 "$rc"
[ -f "$log" ] || { echo "  log: $log was not written (next to checks.jsonl, in a folder that did not exist)"; fails=$((fails+1)); }
[ ! -e "$tmp/state/checks.jsonl" ] || { echo "  log: a row went into checks.jsonl"; fails=$((fails+1)); }
n="$(grep -c '' "$log" 2>/dev/null || true)"; [ "${n:-0}" = "$WANT_LOG_ROWS_TWO" ] || { echo "  log: $n rows, want $WANT_LOG_ROWS_TWO"; fails=$((fails+1)); }
jq -e -s 'length == '"$WANT_LOG_ROWS_TWO"' and all(.[]; (.ts | type == "string") and .repo == "repo" and .moment == "build-started" and .outcome == "ran")
  and (map(.id | tostring) == ["'"$ITEM_FIRST"'", "'"$ITEM_SECOND"'"])' "$log" >/dev/null 2>&1 || { echo "  log: rows are not {ts, repo, moment, id, outcome} for ids $ITEM_FIRST and $ITEM_SECOND: $(head -c "$SHOW_BYTES_MEDIUM" "$log" 2>/dev/null)"; fails=$((fails+1)); }
run landed "$ITEM_THIRD"; n="$(grep -c '' "$log" 2>/dev/null || true)"; [ "${n:-0}" = "$WANT_LOG_ROWS_THREE" ] || { echo "  log: a second run did not append ($n rows, want $WANT_LOG_ROWS_THREE)"; fails=$((fails+1)); }
reset; cfg ask; run build-started "$ITEM_FIRST"
jq -e -s 'length == 1 and .[0].outcome == "proposed" and .[0].moment == "build-started"' "$log" >/dev/null 2>&1 || { echo "  log: ask run is not a 'proposed' row: $(head -c "$SHOW_BYTES_SHORT" "$log" 2>/dev/null)"; fails=$((fails+1)); }
reset; cfg never; run build-started "$ITEM_FIRST"
jq -e -s 'length == 1 and .[0].outcome == "owner"' "$log" >/dev/null 2>&1 || { echo "  log: never run is not an 'owner' row: $(head -c "$SHOW_BYTES_SHORT" "$log" 2>/dev/null)"; fails=$((fails+1)); }
reset; cfg auto; run spec-approved "$ITEM_FIRST"
jq -e -s 'length == 1 and .[0].outcome == "nothing"' "$log" >/dev/null 2>&1 || { echo "  log: null run is not a 'nothing' row: $(head -c "$SHOW_BYTES_SHORT" "$log" 2>/dev/null)"; fails=$((fails+1)); }
reset; cfg auto '.tracker.moments["build-started"] = "sh '"$tmp"'/flaky.sh <N>"'; run build-started "$ITEM_FIRST" "$ITEM_SECOND"
jq -e -s 'length == '"$WANT_LOG_ROWS_TWO"' and (map(.outcome) == ["ran", "failed"])' "$log" >/dev/null 2>&1 || { echo "  log: a failed id is not a 'failed' row: $(head -c "$SHOW_BYTES_SHORT" "$log" 2>/dev/null)"; fails=$((fails+1)); }

# --- autoloop-stopped and autoloop-resumed ----------------------------------------------------------------------------------
# Two more moments the autoloop driver announces. Unlike the eight above, a missing key in tracker.moments is no error for them: the
# line is `nothing`. A present key works as for the others. cfg builds the eight old keys only, so a plain `cfg` is the old adapter.
for m in autoloop-stopped autoloop-resumed; do
  for mode in auto ask never; do
    reset; cfg "$mode"
    run "$m" "$ITEM_FIRST"; check "$m, only the eight old keys, $mode" 0 "$rc"; line_in "$m: a missing key prints nothing ($mode)" "nothing" "$out"
    lines_are "$m: a missing key, one line ($mode)" "$out" 1; nocalls "$m: a missing key ($mode)"
    lacks "$m: a missing key is no error ($mode)" "tracker-moment:" "$out"
    run --run "$m" "$ITEM_FIRST" "$ITEM_SECOND"; check "$m --run, a missing key, two ids, $mode" 0 "$rc"; lines_are "$m --run: two ids, two lines ($mode)" "$out" "$WANT_LINES_TWO"; nocalls "$m --run: a missing key ($mode)"
  done
  reset; cfg auto
  run "$m" "$ITEM_FIRST"; row="$(tail -n 1 "$tmp/state/moments.jsonl" 2>/dev/null)"
  jq -e --arg m "$m" '.moment == $m and (.id | tostring) == "'"$ITEM_FIRST"'" and .outcome == "nothing"' <<<"$row" >/dev/null 2>&1 ||
    { echo "  $m: the log row for a missing key is not {moment, id $ITEM_FIRST, outcome nothing}: ${row:-no row}"; fails=$((fails+1)); }
  # a present key works as for the others
  reset; cfg auto ".tracker.moments[\"$m\"] = \"$rec move <N> stopped\""
  run "$m" "$ITEM_FIRST"; check "$m: a command, auto" 0 "$rc"; line_in "$m: ran line, <N> replaced" "ran: $rec move $ITEM_FIRST stopped" "$out"; lines_are "$m: command, one line" "$out" 1
  [ "$(cat "$CALLS" 2>/dev/null)" = "move $ITEM_FIRST stopped" ] || { echo "  $m: the command was not run with the id: '$(cat "$CALLS" 2>/dev/null)'"; fails=$((fails+1)); }
  reset; cfg ask ".tracker.moments[\"$m\"] = \"$rec move <N> stopped\""
  run "$m" "$ITEM_FIRST"; check "$m: a command, ask" 0 "$rc"; line_in "$m: proposed line" "proposed: $rec move $ITEM_FIRST stopped" "$out"; nocalls "$m: ask without --run"
  run --run "$m" "$ITEM_FIRST"; check "$m: a command, ask --run" 0 "$rc"; line_in "$m: ask --run ran" "ran: $rec move $ITEM_FIRST stopped" "$out"
  reset; cfg never ".tracker.moments[\"$m\"] = \"$rec move <N> stopped\""
  run "$m" "$ITEM_FIRST"; check "$m: a command, never" 0 "$rc"; line_in "$m: owner line" "owner: $rec move $ITEM_FIRST stopped" "$out"; nocalls "$m: never"
  reset; cfg auto ".tracker.moments[\"$m\"] = null"
  run "$m" "$ITEM_FIRST"; check "$m: null" 0 "$rc"; line_in "$m: null prints nothing" "nothing" "$out"; nocalls "$m: null"
  reset; cfg auto ".tracker.moments[\"$m\"] = \"owner: tell the owner about <N>\""
  run "$m" "$ITEM_FIRST"; check "$m: owner: value" 0 "$rc"; line_in "$m: owner: line" "owner: tell the owner about $ITEM_FIRST" "$out"; nocalls "$m: owner: value"
  reset; cfg auto ".tracker.moments[\"$m\"] = \"agent: comment on <N>\""
  run "$m" "$ITEM_FIRST"; check "$m: agent: value" 0 "$rc"; line_in "$m: agent line" "agent: comment on $ITEM_FIRST" "$out"; nocalls "$m: agent: value"
  reset; cfg auto ".tracker.moments[\"$m\"] = \"sh $tmp/fail.sh <N>\""
  run "$m" "$ITEM_FIRST"; check "$m: a failing command" 1 "$rc"; contains "$m: its stderr" "tracker said no: $ITEM_FIRST" "$out"
  reset; cfg auto ".tracker.moments[\"$m\"] = $MOMENT_NUMBER"
  run "$m" "$ITEM_FIRST"; check "$m: a number is not a decision" "$EXIT_USAGE" "$rc"; contains "$m: a bad value names the moment" "$m" "$out"; nocalls "$m: a number"
  # the other eight stay required for these two, and the writes mode too
  for key in planning-started landed sent-back; do
    reset; cfg auto "del(.tracker.moments[\"$key\"])"
    run "$m" "$ITEM_FIRST"; check "$m: the old key $key is still required" "$EXIT_USAGE" "$rc"; contains "$m: names the missing old key $key" "$key" "$out"
  done
  reset; cfg auto 'del(.tracker.writes)'
  run "$m" "$ITEM_FIRST"; check "$m: no writes" "$EXIT_USAGE" "$rc"; contains "$m: no writes names the key" "writes" "$out"
  reset; cfg auto 'del(.tracker.moments)'
  run "$m" "$ITEM_FIRST"; check "$m: no moments map" "$EXIT_USAGE" "$rc"; contains "$m: no moments map names it" "moments" "$out"
  reset; cfg auto
  run "$m" 'a/b'; check "$m: a bad id" "$EXIT_USAGE" "$rc"
  run "$m"; check "$m: no id" "$EXIT_USAGE" "$rc"
  run "$m" "$ITEM_FIRST" "$ITEM_SECOND" "$ITEM_THIRD"; check "$m: three ids" 0 "$rc"; lines_are "$m: three ids, three lines" "$out" "$WANT_LINES_THREE"
  (unset AGENT_KIT_PROJECT; DIR="$tmp" run "$m" "$ITEM_FIRST"; exit "$rc"); rc=$?; check "$m: outside a project, no adapter" "$EXIT_USAGE" "$rc"
done
# both new keys present with commands: each moment runs its own
reset; cfg auto '.tracker.moments["autoloop-stopped"] = "'"$rec"' stopped <N>" | .tracker.moments["autoloop-resumed"] = "'"$rec"' resumed <N>"'
run autoloop-stopped "$ITEM_FIRST"; run autoloop-resumed "$ITEM_FIRST"
[ "$(cat "$CALLS" 2>/dev/null)" = "$(printf 'stopped '"$ITEM_FIRST"'\nresumed '"$ITEM_FIRST"'')" ] || { echo "  both keys: ran '$(tr '\n' ';' <"$CALLS" 2>/dev/null)', want stopped $ITEM_FIRST then resumed $ITEM_FIRST"; fails=$((fails+1)); }
# the old eight still need their keys when the new ones are there
for key in planning-started spec-approved build-started build-finished landed release-checked released sent-back; do
  reset; cfg auto '.tracker.moments["autoloop-stopped"] = null | .tracker.moments["autoloop-resumed"] = null' && jq "del(.tracker.moments[\"$key\"])" "$adapter" >"$adapter.tmp" && mv "$adapter.tmp" "$adapter"
  run "$key" "$ITEM_FIRST"; check "with both new keys present, a missing $key" "$EXIT_USAGE" "$rc"; contains "with both new keys present, a missing $key: names it" "$key" "$out"
done
# the usage text and the error list name the two new moments
helptext="$(bash "$tm" --help 2>&1)"
contains "--help names autoloop-stopped" "autoloop-stopped" "$helptext"; contains "--help names autoloop-resumed" "autoloop-resumed" "$helptext"
reset; cfg auto; run nonsense "$ITEM_FIRST"; check "unknown moment, beside the autoloop moments" "$EXIT_USAGE" "$rc"
contains "the unknown-moment error lists autoloop-stopped" "autoloop-stopped" "$out"; contains "the unknown-moment error lists autoloop-resumed" "autoloop-resumed" "$out"
run autoloop-start "$ITEM_FIRST"; check "a moment name that only looks like the new ones" "$EXIT_USAGE" "$rc"; contains "autoloop-start: names it" "autoloop-start" "$out"
run autoloop "$ITEM_FIRST"; check "autoloop alone is no moment" "$EXIT_USAGE" "$rc"; nocalls "unknown autoloop moments"

# --- sent-back brings the task files back and marks the folder reopened; its lines and exit code stay as they were ----------------
readonly ITEM_BACK=61 SHORT_STATE=12 HELD_KEEP_DAYS=30
export AGENT_KIT_HELD="$tmp/held" AGENT_KIT_SETTINGS="$tmp/settings.json"
d="$repo/private/features/$ITEM_BACK-back"
reset; cfg auto; run sent-back "$ITEM_BACK"; check "sent-back with no folder" 0 "$rc"; plain="$out"
[ ! -e "$d" ] || { echo "  sent-back made a folder for an item that had none"; fails=$((fails+1)); }
mkdir -p "$d"; echo "Title: back" >"$d/item.md"; echo brief >"$d/brief.md"
"$src/kit/bin/stages/held" put --keep "$HELD_KEEP_DAYS" "$d" >/dev/null || { echo "  setup: held put failed"; fails=$((fails+1)); }
mkdir -p "$d"; echo "Title: back" >"$d/item.md"
printf 'State: landed %0*d %s\n' "$SHORT_STATE" 1 "$(date +%s)" >"$d/cleanup.md"
reset; run sent-back "$ITEM_BACK"; check "sent-back on a cleaned folder" 0 "$rc"
[ "$out" = "$plain" ] || { echo "  sent-back: the lines changed: '$out', want '$plain'"; fails=$((fails+1)); }
[ "$(cat "$d/brief.md" 2>/dev/null)" = brief ] || { echo "  sent-back did not bring the brief back"; fails=$((fails+1)); }
grep -Eq '^State: reopened [0-9]+$' "$d/cleanup.md" 2>/dev/null || { echo "  sent-back did not mark the folder reopened: $(head -n 1 "$d/cleanup.md" 2>/dev/null)"; fails=$((fails+1)); }

exit "$fails"
