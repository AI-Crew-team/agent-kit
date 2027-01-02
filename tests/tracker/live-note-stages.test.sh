#!/usr/bin/env bash
# The stages write the notes the Lanify connector reads (kit/bin/stages/live-note), from the scripts they already run: tracker-moment,
# gates/playtest-handoff and gates/next-step. Without the connector, a notes folder that cannot be written, no HOME or no session id,
# every one of them does what it did before: same exit code, same output, no wait. Fixture project, temp HOME, no server.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_REFUSED=1
readonly EXIT_USAGE=2
readonly MODE_READ_ONLY=500
readonly MODE_OPEN=755
readonly ADDED_WAIT_LIMIT_SECONDS=5
readonly SESSION=sess-1
readonly ITEM=LAN-5
readonly SLICE=LAN-7
readonly PARENT=LAN-10
readonly NEW_ITEM=LAN-20
readonly NO_FOLDER_ITEM=LAN-30
readonly BROKEN_ITEM=LAN-31
readonly NUMBER=107
readonly NUMBER_ITEM=DEM-107
readonly LOCAL_SLICE=12.1
readonly JSON_ROLE='.role // "-"'
readonly JSON_TASK='.task // "-"'
readonly JSON_END='.end // "-"'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
unset AGENT_KIT_PROJECT AGENT_KIT_LIVE_NOTE AGENT_KIT_LANIFY_PROJECT CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID ANTIGRAVITY_CONVERSATION_ID
tm="$src/kit/bin/stages/tracker-moment"; gate="$src/kit/bin/gates/playtest-handoff"; next="$src/kit/bin/gates/next-step"
connector="$HOME/.config/lanify-connect"; notes="$connector/notes"
mkdir -p "$connector"; echo '{"/a": {"written": "0"}}' >"$connector/setup.json"
proj="$tmp/proj"; git init -q -b main "$proj"
git -C "$proj" config user.email t@example.com; git -C "$proj" config user.name t; git -C "$proj" config commit.gpgsign false
echo one >"$proj/f"; git -C "$proj" add f; git -C "$proj" commit -q -m first
git -C "$proj" checkout -q -b feat/gate; echo two >>"$proj/f"; git -C "$proj" commit -q -am second
tip="$(git -C "$proj" rev-parse feat/gate)"; git -C "$proj" checkout -q main
write_adapter() {   # write_adapter [JQ-FILTER]: the adapter; every moment says nothing
  jq -n '{tracker: {name: "Lanify", project: "DEM", writes: "auto", moments: {"planning-started": null, "spec-approved": null,
    "build-started": null, "build-finished": null, landed: null, "release-checked": null, released: null, "sent-back": null}}}' \
    | jq "${1:-.}" >"$proj/agent-kit.json"
}
write_adapter
feat="$proj/private/features"
mkdir -p "$feat/$ITEM-big" "$feat/$PARENT-huge" "$feat/$NEW_ITEM-gate"
printf 'Slices: #%s\n' "$SLICE" >"$feat/$ITEM-big/playtest-handoff.md"
printf 'Title: huge\nSize: XL\n' >"$feat/$PARENT-huge/item.md"
printf 'Integration branch: feat/gate\nHead: %s\nManual check: open it\n' "$tip" >"$feat/$NEW_ITEM-gate/playtest-handoff.md"
mkdir -p "$feat/$BROKEN_ITEM-broken"; printf 'Integration branch: feat/gate\nHead: %s\n' "$tip" >"$feat/$BROKEN_ITEM-broken/playtest-handoff.md"

file() { echo "$notes/${1:-$SESSION}.json"; }
field() { jq -r "$1" "$(file "${2:-}")" 2>/dev/null || echo "-"; }
is() { [ "$2" = "$3" ] || { echo "  $1: want '$2', got '$3'"; fails=$((fails+1)); }; }
fresh() { chmod -R u+rwx "$notes" 2>/dev/null; rm -rf "$notes"; }
state() { echo "$(field "$JSON_ROLE") $(field "$JSON_TASK") $(field "$JSON_END")"; }
# the stage kept beside a leave: no role or task (the two dashes), then its role and task under kept_ keys and its new end as `end`
kept_state() { field '[.role // "-", .task // "-", .kept_role, .kept_task, .end] | map(values) | join(" ")'; }
# tm_run ARGS...: tracker-moment as the session SESSION, in the project; OUT and RC hold what it printed and its exit code
tm_run() { OUT="$(cd "$proj" && CLAUDE_CODE_SESSION_ID="${SID:-$SESSION}" "$tm" "$@" 2>&1)"; RC=$?; }
gate_run() { OUT="$(cd "$proj" && CLAUDE_CODE_SESSION_ID="${SID:-$SESSION}" "$gate" "$@" 2>&1)"; RC=$?; }
next_run() { OUT="$(cd "$proj" && CLAUDE_CODE_SESSION_ID="${SID:-$SESSION}" "$next" "$@" 2>&1)"; RC=$?; }

# --- tracker-moment: the moments that start and end a stage ------------------------------------------------------------------------
fresh
tm_run planning-started "$ITEM"; check "planning-started" 0 "$RC"; is "its output is what it was" "nothing" "$OUT"
is "planning-started: Planning" "Planning LAN-5 -" "$(state)"
tm_run build-finished "$ITEM"; is "build-finished does not end a planning stage" "Planning LAN-5 -" "$(state)"
tm_run landed "$ITEM"; is "landed does not end a planning stage: it has its own gate" "Planning LAN-5 -" "$(state)"
fresh
tm_run build-started "$ITEM"; is "build-started: Build" "Build LAN-5 -" "$(state)"
tm_run build-started "$ITEM"; is "build-started again changes nothing" "Build LAN-5 -" "$(state)"
tm_run build-finished "$SLICE"; is "build-finished of a slice does not end its parent" "Build LAN-5 -" "$(state)"
tm_run build-finished "$ITEM"; is "build-finished: end SUCCEEDED" "Build LAN-5 SUCCEEDED" "$(state)"
tm_run build-started "$ITEM"; is "a Build that ended and starts again is fresh" "Build LAN-5 -" "$(state)"
tm_run landed "$ITEM"; is "landed: end SUCCEEDED" "Build LAN-5 SUCCEEDED" "$(state)"
fresh; tm_run planning-started "$ITEM"; tm_run spec-approved "$ITEM"; tm_run release-checked "$ITEM"; tm_run released "$ITEM"; tm_run sent-back "$ITEM"
tm_run autoloop-stopped "$ITEM"; tm_run autoloop-resumed "$ITEM"
is "the other moments change nothing" "Planning LAN-5 -" "$(state)"
# a stage's end after a leave keeps the leave: the session still takes itself off the task
fresh; (cd "$proj" && CLAUDE_CODE_SESSION_ID="$SESSION" "$src/kit/bin/stages/live-note" leave "$ITEM")
tm_run build-finished "$ITEM"; check "build-finished after a leave" 0 "$RC"
is "build-finished after a leave keeps it" "$ITEM" "$(field '.leave // "-"')"
# a launch for another item changes nothing for the old stage: its own end still applies
fresh; tm_run build-started "$ITEM"; (cd "$proj" && CLAUDE_CODE_SESSION_ID="$SESSION" "$src/kit/bin/stages/live-note" leave "$SLICE")
tm_run build-finished "$ITEM"; is "build-finished after a launch for another item" "- - Build $ITEM SUCCEEDED" "$(kept_state)"
is "that end keeps the leave" "$SLICE" "$(field '.leave // "-"')"
# the moments of the item left are not the old stage's: they end nothing here
launched() { fresh; tm_run "$1" "$ITEM"; (cd "$proj" && CLAUDE_CODE_SESSION_ID="$SESSION" "$src/kit/bin/stages/live-note" leave "$NEW_ITEM"); }
launched build-started; before="$(cat "$(file)")"
tm_run build-finished "$NEW_ITEM"; is "build-finished of the item left ends nothing" "$before" "$(cat "$(file)")"
tm_run landed "$NEW_ITEM"; is "landed of the item left ends nothing" "$before" "$(cat "$(file)")"
tm_run build-started "$ITEM"; is "the old stage's build-started again writes nothing" "$before" "$(cat "$(file)")"
launched planning-started; next_run build "$ITEM"; check "next-step after a launch" 0 "$RC"
is "a pass ends the planning stage kept beside a leave" "- - Planning $ITEM SUCCEEDED" "$(kept_state)"
fresh; tm_run build-started "$NUMBER"; is "a number alone takes the project key" "Build $NUMBER_ITEM -" "$(state)"
tm_run build-finished "$NUMBER"; is "a moment with the number alone" "Build $NUMBER_ITEM SUCCEEDED" "$(state)"
fresh; tm_run build-started "$LOCAL_SLICE"; check "a local slice" 0 "$RC"; [ ! -e "$(file)" ] || { echo "  a local slice got a note"; fails=$((fails+1)); }
fresh; tm_run build-started "$ITEM" "$SLICE"; is "several ids: the item, and its slice stays on it" "Build LAN-5 -" "$(state)"
fresh; tm_run build-started "$PARENT"; [ ! -e "$(file)" ] || { echo "  an XL parent got a Build note"; fails=$((fails+1)); }
tm_run planning-started "$NEW_ITEM"; tm_run build-started "$PARENT"; is "an XL parent's build-started in a planning session" "Planning LAN-20 -" "$(state)"
fresh; tm_run planning-started "$SLICE"; tm_run build-started "$ITEM"
is "the parent of the item being planned: build-started only moves it on the board" "Planning LAN-7 -" "$(state)"
fresh; tm_run planning-started "$ITEM"; tm_run build-started "$NEW_ITEM"; is "another item is the next one" "Build LAN-20 -" "$(state)"
write_adapter '.tracker.parent_only = true'
fresh; tm_run build-started "$ITEM"; tm_run build-finished "$ITEM" "$SLICE"; is "parent_only: the parent's build-finished ends it" "Build LAN-5 SUCCEEDED" "$(state)"
write_adapter
write_adapter '.tracker.name = "the file tracker"'
fresh; tm_run build-started "$ITEM"; [ ! -e "$(file)" ] || { echo "  a project with another tracker got a note"; fails=$((fails+1)); }
write_adapter '.tracker.writes = "never"'
fresh; tm_run build-started "$ITEM"; is "tracker.writes never changes no note" "Build LAN-5 -" "$(state)"
write_adapter
write_adapter '.tracker.moments["build-started"] = "false"'
fresh; tm_run build-started "$ITEM"; check "a moment command that fails: exit 1 as before" "$EXIT_REFUSED" "$RC"; is "and the note is still there" "Build LAN-5 -" "$(state)"
write_adapter

# --- gates/playtest-handoff: the first gate of /playtest ----------------------------------------------------------------------------
fresh
gate_run "$NEW_ITEM"; check "the handoff gate passes" 0 "$RC"; is "playtest-handoff: Playtest" "Playtest LAN-20 -" "$(state)"
gate_run "$NEW_ITEM"; is "a second run changes nothing" "Playtest LAN-20 -" "$(state)"
tm_run landed "$NEW_ITEM"; is "landed ends the playtest" "Playtest LAN-20 SUCCEEDED" "$(state)"
fresh; tm_run build-started "$NEW_ITEM"; gate_run "$NEW_ITEM"; is "the hand-over of a build is no playtest" "Build LAN-20 -" "$(state)"
tm_run build-finished "$NEW_ITEM"; next_run playtest "$NEW_ITEM"; check "next-step playtest passes" 0 "$RC"
is "the run-next check after build-finished leaves the Build and its end alone" "Build LAN-20 SUCCEEDED" "$(state)"
fresh; gate_run "$BROKEN_ITEM"; check "a gate that refuses" "$EXIT_REFUSED" "$RC"; [ ! -e "$(file)" ] || { echo "  a refused handoff gate wrote a note"; fails=$((fails+1)); }
fresh; tm_run build-started "$ITEM"; tm_run build-finished "$ITEM"; gate_run "$NEW_ITEM"; is "a gate for another item after an end: fresh" "Playtest LAN-20 -" "$(state)"

# --- gates/next-step: a pass ends a planning stage ------------------------------------------------------------------------------------
fresh
tm_run planning-started "$NO_FOLDER_ITEM"; next_run build "$NO_FOLDER_ITEM"; check "next-step build passes" 0 "$RC"
is "a pass ends planning" "Planning LAN-30 SUCCEEDED" "$(state)"
fresh; tm_run planning-started "$NO_FOLDER_ITEM"; next_run playtest "$NO_FOLDER_ITEM"; check "a refused gate" "$EXIT_REFUSED" "$RC"
is "a refused gate does not end planning" "Planning LAN-30 -" "$(state)"
fresh; tm_run planning-started "$NO_FOLDER_ITEM"; next_run planning "$NO_FOLDER_ITEM"; is "next-step planning passes, and ends it" "Planning LAN-30 SUCCEEDED" "$(state)"
fresh; tm_run build-started "$NO_FOLDER_ITEM"; next_run build "$NO_FOLDER_ITEM"; is "a pass in a Build session ends nothing" "Build LAN-30 -" "$(state)"
fresh; next_run build "$NO_FOLDER_ITEM"; [ ! -e "$(file)" ] || { echo "  a pass with no note wrote one"; fails=$((fails+1)); }
fresh; tm_run planning-started "$NO_FOLDER_ITEM"; next_run bogus "$NO_FOLDER_ITEM"; check "an unknown stage" "$EXIT_USAGE" "$RC"; is "a usage error ends nothing" "Planning LAN-30 -" "$(state)"

# --- the same as before, without the connector --------------------------------------------------------------------------------------------
# Each command runs with the notes on (the situation under test) and with AGENT_KIT_LIVE_NOTE=off; the exit code and the output must be
# the same, and the notes may add no wait: a limit on the whole command would fail on a busy machine.
# A first run with a working connector proves that the notes would otherwise be written.
differ() {   # differ LABEL ENV-ASSIGNMENT... -- COMMAND...: the command as is, and with notes off, under the environment
  local label="$1" envs=() on off t0 with_notes without_notes added
  shift
  while [ "$1" != -- ]; do envs+=("$1"); shift; done
  shift
  t0="$(date +%s)"
  on="$(cd "$proj" && env ${envs[@]+"${envs[@]}"} "$@" 2>&1; echo "rc=$?")"
  with_notes=$(($(date +%s) - t0)); t0="$(date +%s)"
  off="$(cd "$proj" && env ${envs[@]+"${envs[@]}"} AGENT_KIT_LIVE_NOTE=off "$@" 2>&1; echo "rc=$?")"
  without_notes=$(($(date +%s) - t0)); added=$((with_notes - without_notes))
  [ "$on" = "$off" ] || { echo "  $label: the output or exit code changed: '$on' against '$off'"; fails=$((fails+1)); }
  [ "$added" -lt "$ADDED_WAIT_LIMIT_SECONDS" ] || { echo "  $label: the notes added ${added}s"; fails=$((fails+1)); }
}
commands() {   # commands ENV-ASSIGNMENT...: every stage script that writes a note, under the environment
  differ "tracker-moment ($*)" "$@" -- "$tm" build-started "$ITEM"
  differ "tracker-moment slices ($*)" "$@" -- "$tm" landed "$ITEM" "$SLICE"
  differ "playtest-handoff ($*)" "$@" -- "$gate" "$NEW_ITEM"
  differ "playtest-handoff refused ($*)" "$@" -- "$gate" "$BROKEN_ITEM"
  differ "next-step ($*)" "$@" -- "$next" build "$NO_FOLDER_ITEM"
  differ "next-step refused ($*)" "$@" -- "$next" playtest "$NO_FOLDER_ITEM"
}
S="CLAUDE_CODE_SESSION_ID=$SESSION"
# the control: with a connector, the notes are written
fresh; commands "$S"; [ -f "$(file)" ] || { echo "  the control: no note was written with a connector, so the cases below prove nothing"; fails=$((fails+1)); }
fresh; mv "$connector" "$connector.off"; commands "$S"
[ ! -e "$connector" ] || { echo "  no connector folder: a folder was made"; fails=$((fails+1)); }
mv "$connector.off" "$connector"
fresh; mkdir -p "$notes"; chmod "$MODE_READ_ONLY" "$notes"; commands "$S"; chmod "$MODE_OPEN" "$notes"
is "a read-only notes folder holds nothing" "0" "$(find "$notes" -type f | wc -l | tr -d ' ')"
fresh; commands "$S" "-u" "HOME"
fresh; commands "-u" "CLAUDE_CODE_SESSION_ID"
[ ! -e "$notes" ] || { echo "  no session id: a note was written"; fails=$((fails+1)); }
fresh; mkdir -p "$notes"; mkfifo "$notes/$SESSION.json"; commands "$S"; rm -f "$notes/$SESSION.json"

exit "$fails"
