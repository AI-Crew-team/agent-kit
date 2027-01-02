#!/usr/bin/env bash
# kit/bin/stages/live-note: the small file contract with the Lanify connector. A stage writes the role, the task and the end of its
# session to ~/.config/lanify-connect/notes/<session id>.json; the connector reads it. Fixture project, made-up ids, a temp HOME:
# the real home, the real connector folder and any server are never touched.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly EXIT_NO=1
readonly TWO_NOTES=2
readonly MODE_FILE=600
readonly MODE_DIR=700
readonly MODE_READ_ONLY=500
readonly MODE_OPEN=755
readonly ROLE_MAX=40
readonly ROLE_OVER=41
readonly WAIT_LIMIT_SECONDS=5
readonly HANG_SECONDS=60   # a command still running then is stuck on the pipe: it is killed with its children
readonly SESSION=sess-1
readonly OTHER_SESSION=sess-2
readonly ITEM=LAN-5
readonly OTHER_ITEM=LAN-6
readonly SLICE=LAN-7
readonly ORDER_SLICE=LAN-8
readonly THIRD_ITEM=LAN-9
readonly PARENT=LAN-10
readonly NUMBER=107
readonly NUMBER_ITEM=DEM-107
readonly LOCAL_SLICE=8.1
readonly JSON_ROLE='.role // "-"'
readonly JSON_TASK='.task // "-"'
readonly JSON_END='.end // "-"'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT AGENT_KIT_LIVE_NOTE AGENT_KIT_LANIFY_PROJECT CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID ANTIGRAVITY_CONVERSATION_ID GROK_SESSION_ID
note_bin="$src/kit/bin/stages/live-note"
connector="$HOME/.config/lanify-connect"; notes="$connector/notes"
mkdir -p "$connector"; echo '{"/a": {"written": "0"}}' >"$connector/setup.json"
proj="$tmp/proj"; git init -q -b main "$proj"
set_adapter() { printf '%s\n' "$1" >"$proj/agent-kit.json"; }
set_adapter '{"tracker": {"name": "Lanify", "project": "DEM", "writes": "auto"}}'
feat="$proj/private/features"
mkdir -p "$feat/$ITEM-big"
printf 'Slices: #%s\n' "$SLICE" >"$feat/$ITEM-big/playtest-handoff.md"
# the other item is only mentioned: before the build order, and as what a slice comes after
printf 'Spec: approved\nComes before #%s.\n\n## Build order\n\n- %s The screen (M): `web/`, after %s\n\n## Notes\n\n- %s is related\n' \
  "$OTHER_ITEM" "$ORDER_SLICE" "$OTHER_ITEM" "$OTHER_ITEM" >"$feat/$ITEM-big/planning-handoff.md"
mkdir -p "$feat/$PARENT-huge"; printf 'Title: huge\nSize: XL (owner)\n' >"$feat/$PARENT-huge/item.md"

# nt ARGS...: live-note in the project, as the session SESSION; OUT, ERR and RC hold what it did
nt() { OUT="$(cd "$proj" && CLAUDE_CODE_SESSION_ID="${SID:-$SESSION}" "$note_bin" "$@" 2>"$tmp/err")"; RC=$?; ERR="$(cat "$tmp/err")"; }
file() { echo "$notes/${1:-$SESSION}.json"; }
field() { jq -r "$1" "$(file "${2:-}")" 2>/dev/null || echo "-"; }
is() { [ "$2" = "$3" ] || { echo "  $1: want '$2', got '$3'"; fails=$((fails+1)); }; }
quiet() { [ -z "$OUT$ERR" ] && [ "$RC" -eq 0 ] || { echo "  $1: exit $RC, output '$OUT$ERR'"; fails=$((fails+1)); }; }
none() { [ ! -e "$(file "${2:-}")" ] || { echo "  $1: a note was written: $(cat "$(file "${2:-}")")"; fails=$((fails+1)); }; }
fresh() { rm -rf "$notes"; }

# --- the file ------------------------------------------------------------------------------------------------------------------------
fresh
nt role Build "$ITEM"; quiet "role"
is "the note is the contract's JSON" '{"role": "Build", "task": "LAN-5"}' "$(cat "$(file)")"
is "the file is 0600" "$MODE_FILE" "$(stat -c %a "$(file)" 2>/dev/null || stat -f %Lp "$(file)")"
is "the folder is 0700" "$MODE_DIR" "$(stat -c %a "$notes" 2>/dev/null || stat -f %Lp "$notes")"
is "no temporary file stays" "1" "$(find "$notes" -type f | wc -l | tr -d ' ')"
nt end SUCCEEDED; quiet "end"
is "end keeps the role and the task" "Build LAN-5 SUCCEEDED" "$(field "$JSON_ROLE") $(field "$JSON_TASK") $(field "$JSON_END")"
is "the note with an end" '{"role": "Build", "task": "LAN-5", "end": "SUCCEEDED"}' "$(cat "$(file)")"
nt end FAILED; is "a later end replaces it" FAILED "$(field "$JSON_END")"
nt role Build "$ITEM"; is "the same stage that ended starts again, with no end" "-" "$(field "$JSON_END")"
nt role Build "$ITEM"; nt end SUCCEEDED; nt role Build "$ITEM"; is "a rerun after an end is a fresh note" "-" "$(field "$JSON_END")"
nt role Build "$ITEM"; before="$(cat "$(file)")"; nt role Playtest "$ITEM"
is "the same task that has not ended is one stage that goes on" "$before" "$(cat "$(file)")"
nt end SUCCEEDED; nt role Playtest "$ITEM"; is "a new role after the end starts fresh" "Playtest -" "$(field "$JSON_ROLE") $(field "$JSON_END")"
nt end FAILED; nt role Build "$OTHER_ITEM"; is "a new task starts fresh" "Build LAN-6 -" "$(field "$JSON_ROLE") $(field "$JSON_TASK") $(field "$JSON_END")"
fresh; nt end FAILED --session "$OTHER_SESSION"; is "end with no note before it" '{"end": "FAILED"}' "$(cat "$(file "$OTHER_SESSION")")"
fresh; nt role "Build 2" "$ITEM"; is "a role with a digit and a space" "Build 2" "$(field "$JSON_ROLE")"

# --- the session id ------------------------------------------------------------------------------------------------------------------
fresh
(cd "$proj" && env CODEX_THREAD_ID=codex-1 "$note_bin" role Build "$ITEM"); is "Codex's thread id" Build "$(field "$JSON_ROLE" codex-1)"
(cd "$proj" && env ANTIGRAVITY_CONVERSATION_ID=agy-1 "$note_bin" role Build "$ITEM"); is "Antigravity's conversation id" Build "$(field "$JSON_ROLE" agy-1)"
(cd "$proj" && env -u CLAUDE_CODE_SESSION_ID "$note_bin" role Build "$ITEM"); RC=$?; check "no session id: exit 0" 0 "$RC"
is "no session id: nothing written" "$TWO_NOTES" "$(find "$notes" -type f | wc -l | tr -d ' ')"
(cd "$proj" && env -u CLAUDE_CODE_SESSION_ID "$note_bin" role Build "$ITEM" --session explicit-1); is "--session names the session" Build "$(field "$JSON_ROLE" explicit-1)"
(cd "$proj" && env GROK_SESSION_ID=grok-1 "$note_bin" role Build "$ITEM"); is "Grok's session id" Build "$(field "$JSON_ROLE" grok-1)"
# Two tools' ids at once (Codex started from inside Claude Code): AGENT_KIT_TOOL says which one counts; unset, the first wins.
(cd "$proj" && env CLAUDE_CODE_SESSION_ID=outer-claude CODEX_THREAD_ID=inner-codex AGENT_KIT_TOOL=codex "$note_bin" role Build "$ITEM"); is "AGENT_KIT_TOOL=codex takes the thread id" Build "$(field "$JSON_ROLE" inner-codex)"
[ ! -e "$(file outer-claude)" ] || { echo "  AGENT_KIT_TOOL=codex wrote on the Claude session"; fails=$((fails+1)); }
(cd "$proj" && env CLAUDE_CODE_SESSION_ID=claude-2 CODEX_THREAD_ID=codex-2 AGENT_KIT_TOOL=claude "$note_bin" role Build "$ITEM"); is "AGENT_KIT_TOOL=claude takes Claude's id" Build "$(field "$JSON_ROLE" claude-2)"
[ ! -e "$(file codex-2)" ] || { echo "  AGENT_KIT_TOOL=claude wrote on the Codex session"; fails=$((fails+1)); }
(cd "$proj" && env CLAUDE_CODE_SESSION_ID=claude-3 CODEX_THREAD_ID=codex-3 "$note_bin" role Build "$ITEM"); is "no AGENT_KIT_TOOL: the first id wins" Build "$(field "$JSON_ROLE" claude-3)"
(cd "$proj" && env CLAUDE_CODE_SESSION_ID=outer-6 GROK_SESSION_ID=grok-2 AGENT_KIT_TOOL=grok "$note_bin" role Build "$ITEM"); is "AGENT_KIT_TOOL=grok takes Grok's id" Build "$(field "$JSON_ROLE" grok-2)"
(cd "$proj" && env CLAUDE_CODE_SESSION_ID=claude-4 AGENT_KIT_TOOL=codex "$note_bin" role Build "$ITEM"); RC=$?; check "AGENT_KIT_TOOL=codex with no thread id: exit 0" 0 "$RC"
[ ! -e "$(file claude-4)" ] || { echo "  AGENT_KIT_TOOL=codex fell back to the Claude id"; fails=$((fails+1)); }
(cd "$proj" && env ANTIGRAVITY_CONVERSATION_ID=agy-2 CLAUDE_CODE_SESSION_ID=claude-5 AGENT_KIT_TOOL=gemini "$note_bin" role Build "$ITEM"); is "AGENT_KIT_TOOL=gemini takes Antigravity's id" Build "$(field "$JSON_ROLE" agy-2)"
(cd "$proj" && CLAUDE_CODE_SESSION_ID='../evil' "$note_bin" role Build "$ITEM"); RC=$?; check "a session id with a slash: exit 0" 0 "$RC"
[ ! -e "$connector/evil.json" ] && [ ! -e "$tmp/home/.config/evil.json" ] || { echo "  a session id with a slash wrote outside the folder"; fails=$((fails+1)); }

# --- the values ----------------------------------------------------------------------------------------------------------------------
fresh
nt role "$(printf 'A%.0s' $(seq 1 "$ROLE_MAX"))" "$ITEM"; check "a role of 40 characters" 0 "$RC"
nt role "$(printf 'A%.0s' $(seq 1 "$ROLE_OVER"))" "$ITEM"; check "a role of 41 characters" "$EXIT_USAGE" "$RC"
nt role "" "$ITEM"; check "an empty role" "$EXIT_USAGE" "$RC"
nt role 'Bu;ild' "$ITEM"; check "a role with a mark" "$EXIT_USAGE" "$RC"
nt role 'Bu"ild' "$ITEM"; check "a role with a quote" "$EXIT_USAGE" "$RC"
nt end DONE; check "an end that is not SUCCEEDED or FAILED" "$EXIT_USAGE" "$RC"
nt end succeeded; check "an end in lower case" "$EXIT_USAGE" "$RC"
nt end SUCCEEDED --role 'Bu;ild'; check "a bad role filter" "$EXIT_USAGE" "$RC"
nt; check "no command" "$EXIT_USAGE" "$RC"; nt nothing; check "an unknown command" "$EXIT_USAGE" "$RC"
nt role Build; check "a role with no task" "$EXIT_USAGE" "$RC"
nt role Build "$ITEM" extra; check "an extra argument" "$EXIT_USAGE" "$RC"
nt role Build "$ITEM" --nope; check "an unknown option" "$EXIT_USAGE" "$RC"
nt end; check "end with no value" "$EXIT_USAGE" "$RC"
nt stopped; check "stopped with no id" "$EXIT_USAGE" "$RC"
fresh; nt role Build lan-5; is "a lower-case id" LAN-5 "$(field "$JSON_TASK")"
fresh; nt role Build '#LAN-5'; is "an id with a hash" LAN-5 "$(field "$JSON_TASK")"
fresh; nt role Build "$NUMBER"; is "a number alone takes the project key" "$NUMBER_ITEM" "$(field "$JSON_TASK")"
fresh; nt role Build "#$NUMBER"; is "a number with a hash" "$NUMBER_ITEM" "$(field "$JSON_TASK")"
fresh; (cd "$proj" && CLAUDE_CODE_SESSION_ID=$SESSION AGENT_KIT_LANIFY_PROJECT=ZZ "$note_bin" role Build "$NUMBER"); is "the project key of the environment first" ZZ-$NUMBER "$(field "$JSON_TASK")"
fresh; nt role Build "$LOCAL_SLICE"; quiet "a local slice"; none "a local slice has no card"
fresh; nt role Build 8-1; quiet "8-1"; none "8-1 is no item"
set_adapter '{"tracker": {"name": "Lanify", "writes": "auto"}}'
fresh; nt role Build "$NUMBER"; quiet "a number with no project key"; none "no key: no guess"
nt role Build "$ITEM"; is "a full id needs no key" LAN-5 "$(field "$JSON_TASK")"
set_adapter '{"tracker": {"name": "Lanify", "project": "DEM", "writes": "auto"}}'

# --- where it writes -----------------------------------------------------------------------------------------------------------------
set_adapter '{"tracker": {"name": "the file tracker", "project": "DEM"}}'
fresh; nt role Build "$ITEM"; quiet "a project with another tracker"; none "another tracker"
set_adapter '{"tracker": {"name": "LANIFY (hosted)", "project": "DEM"}}'
fresh; nt role Build "$ITEM"; is "the name says Lanify in any case" Build "$(field "$JSON_ROLE")"
set_adapter '{"tracker": {"project": "DEM"}}'
fresh; nt role Build "$ITEM"; quiet "no tracker name"; none "no tracker name"
rm -f "$proj/agent-kit.json"
fresh; nt role Build "$ITEM"; quiet "no agent-kit.json"; none "no agent-kit.json"
set_adapter '{"tracker": {"name": "Lanify", "project": "DEM", "writes": "auto"}}'
mv "$connector" "$connector.off"
nt role Build "$ITEM"; quiet "no connector folder"
[ ! -e "$connector" ] && [ ! -e "$HOME/.config/lanify-connect" ] || { echo "  no connector folder: something was made"; fails=$((fails+1)); }
mv "$connector.off" "$connector"
rm "$connector/setup.json"; printf 'claude\t/a\n' >"$connector/tool-folders"
fresh; nt role Build "$ITEM"; quiet "a folder without setup.json"; none "a folder without setup.json"
echo '{}' >"$connector/setup.json"; fresh; nt role Build "$ITEM"; quiet "a setup.json with no tool"; none "a setup.json with no tool"
echo '{"/a": {"written": "0"}}' >"$connector/setup.json"; rm "$connector/tool-folders"
fresh; AGENT_KIT_LIVE_NOTE=off nt role Build "$ITEM"; quiet "AGENT_KIT_LIVE_NOTE=off"; none "AGENT_KIT_LIVE_NOTE=off"
fresh; mkdir "$tmp/outside"; (cd "$tmp/outside" && CLAUDE_CODE_SESSION_ID=$SESSION "$note_bin" role Build "$ITEM"); RC=$?; check "outside a repo: exit 0" 0 "$RC"; none "outside a repo"

# --- never fails its caller ----------------------------------------------------------------------------------------------------------
fresh; mkdir -p "$notes"; chmod "$MODE_READ_ONLY" "$notes"
nt role Build "$ITEM"; quiet "a read-only notes folder"; nt end FAILED; quiet "a read-only notes folder, end"
is "a read-only folder holds no note" "0" "$(find "$notes" -type f | wc -l | tr -d ' ')"
chmod "$MODE_OPEN" "$notes"
fresh; chmod "$MODE_READ_ONLY" "$connector"; nt role Build "$ITEM"; quiet "a read-only connector folder"; chmod "$MODE_OPEN" "$connector"
fresh; mkdir -p "$notes"; mkfifo "$notes/$SESSION.json"
ntb() {
  OUT="$(cd "$proj" && CLAUDE_CODE_SESSION_ID="$SESSION" perl "$src/tests/lib/bounded.pl" "$HANG_SECONDS" "$note_bin" "$@" 2>"$tmp/err")"; RC=$?; ERR="$(cat "$tmp/err")"
}
start="$(date +%s)"; ntb role Build "$ITEM"; ntb end FAILED
[ $(($(date +%s) - start)) -lt "$WAIT_LIMIT_SECONDS" ] || { echo "  a pipe where the note goes held live-note"; fails=$((fails+1)); }
quiet "a pipe where the note goes"; rm -f "$notes/$SESSION.json"
fresh; mkdir -p "$notes"; printf "not json at all {{{" >"$(file)"
nt end FAILED; quiet "a note that is not JSON"; is "its end is written whole" '{"end": "FAILED"}' "$(cat "$(file)")"
(cd "$proj" && env -u HOME CLAUDE_CODE_SESSION_ID=$SESSION "$note_bin" role Build "$ITEM") >"$tmp/o" 2>&1; RC=$?
check "HOME unset: exit 0" 0 "$RC"; is "HOME unset: no output" "" "$(cat "$tmp/o")"
(cd "$proj" && env -u HOME CLAUDE_CODE_SESSION_ID=$SESSION "$note_bin" end FAILED) >"$tmp/o" 2>&1; RC=$?; check "HOME unset: end" 0 "$RC"
(cd "$proj" && env -u HOME "$note_bin" stopped "$SESSION"); RC=$?; check "HOME unset: stopped says no" "$EXIT_NO" "$RC"
fresh; mkdir -p "$tmp/nojq"; for t in bash git sh env dirname basename sed awk grep head tail cat tr wc cut sort mkdir rm mv chmod date; do ln -sf "$(command -v "$t")" "$tmp/nojq/$t"; done
OUT="$(cd "$proj" && PATH="$tmp/nojq" CLAUDE_CODE_SESSION_ID=$SESSION /bin/bash "$note_bin" role Build "$ITEM" 2>&1)"; RC=$?; ERR=""; quiet "no jq"

# --- end: filters --------------------------------------------------------------------------------------------------------------------
fresh; nt role Build "$ITEM"
nt end SUCCEEDED --role Planning; is "a role filter that does not match" "-" "$(field "$JSON_END")"
nt end SUCCEEDED --task "$OTHER_ITEM"; is "a task filter that does not match" "-" "$(field "$JSON_END")"
nt end SUCCEEDED --task "$ITEM" --role Playtest,Build; is "both filters match" SUCCEEDED "$(field "$JSON_END")"
fresh; nt role Build "$NUMBER"; nt end SUCCEEDED --task "$NUMBER"; is "a number in the task filter" SUCCEEDED "$(field "$JSON_END")"
fresh; nt end SUCCEEDED --role Build; none "a role filter with no note"

# --- leave: the session takes itself off a task --------------------------------------------------------------------------------------
note_is() { is "$1" "$(jq -cS . <<<"$2")" "$(jq -cS . "$(file "${3:-}")" 2>/dev/null || echo none)"; }   # note_is LABEL JSON [SESSION]
fresh; nt leave "$ITEM"; quiet "leave"
note_is "leave with no note before it" '{"leave": "LAN-5"}'
is "leave: the file is 0600" "$MODE_FILE" "$(stat -c %a "$(file)" 2>/dev/null || stat -f %Lp "$(file)" 2>/dev/null)"
fresh; nt role Build "$ITEM"; nt leave "$ITEM"; note_is "leave drops the role and the task" '{"leave": "LAN-5"}'
fresh; nt role Build "$ITEM"; nt end FAILED; nt leave "$OTHER_ITEM"
note_is "leave of another item moves the old stage and its end aside" \
  '{"kept_role": "Build", "kept_task": "LAN-5", "kept_end": "FAILED", "leave": "LAN-6"}'
fresh; nt role Build "$ITEM"; nt end FAILED; nt leave "$ITEM"; note_is "leave of the note's task keeps the end" '{"leave": "LAN-5", "end": "FAILED"}'
fresh; nt role Build "$NUMBER_ITEM"; nt leave "#$NUMBER"; note_is "leave of the note's task, by number" '{"leave": "DEM-107"}'
# A leave of another item keeps the old stage under kept_ keys: the connector applies every field of a changed note again, and does not
# know those keys. The stage's own ends still apply, and no end of the item left reaches it.
readonly KEPT='{"kept_role": "Build", "kept_task": "LAN-5", "leave": "LAN-6"}'
readonly KEPT_ENDED='{"kept_role": "Build", "kept_task": "LAN-5", "kept_end": "FAILED", "leave": "LAN-6"}'
readonly KEPT_THEN_END='{"kept_role": "Build", "kept_task": "LAN-5", "end": "SUCCEEDED", "leave": "LAN-6"}'
kept() { fresh; nt role Build "$ITEM"; nt leave "$OTHER_ITEM"; }   # a Build on the item, then a launch for the other one
kept_ended() { fresh; nt role Build "$ITEM"; nt end FAILED; nt leave "$OTHER_ITEM"; }
kept; quiet "leave of another item"; note_is "leave of another item" "$KEPT"
nt leave "$THIRD_ITEM"; note_is "a later leave keeps the old stage too" '{"kept_role": "Build", "kept_task": "LAN-5", "leave": "LAN-9"}'
kept_ended; nt leave "$THIRD_ITEM"
note_is "a later leave keeps the old stage and its end" '{"kept_role": "Build", "kept_task": "LAN-5", "kept_end": "FAILED", "leave": "LAN-9"}'
kept; nt leave "$ITEM"; note_is "leave of the kept stage's own item keeps no stage" '{"leave": "LAN-5"}'
kept_ended; nt leave "$ITEM"; note_is "leave of the kept stage's item keeps its end" '{"leave": "LAN-5", "end": "FAILED"}'
kept; nt end SUCCEEDED --role Build --task "$ITEM"; quiet "the old stage's end after a leave"
note_is "the old stage's end after a leave" "$KEPT_THEN_END"
kept; nt end SUCCEEDED --task "$ITEM"; note_is "the old stage's task end after a leave" "$KEPT_THEN_END"
kept; nt end SUCCEEDED --role Build; note_is "the old stage's role end after a leave" "$KEPT_THEN_END"
kept; nt end SUCCEEDED; note_is "an end with no filter after a leave" "$KEPT_THEN_END"
kept_ended; nt end SUCCEEDED; note_is "a later end replaces the kept one" "$KEPT_THEN_END"
kept; nt end SUCCEEDED --task "$OTHER_ITEM"; quiet "end --task of the item left, beside a kept stage"
note_is "end --task of the item left does not end the old stage" "$KEPT"
nt end SUCCEEDED --role Build,Playtest --task "$OTHER_ITEM"; note_is "the landing of the item left does not end the old stage" "$KEPT"
nt end SUCCEEDED --role Build --task "$OTHER_ITEM"; note_is "the build end of the item left does not end the old stage" "$KEPT"
nt end SUCCEEDED --role Planning; note_is "another role's end does not end the old stage" "$KEPT"
nt end SUCCEEDED --role Build --task "$THIRD_ITEM"; note_is "another task's end does not end the old stage" "$KEPT"
kept_ended; nt end SUCCEEDED --task "$OTHER_ITEM"; note_is "end --task of the item left keeps the kept end" "$KEPT_ENDED"
# a note that names the old stage as plain fields beside a leave
fresh; mkdir -p "$notes"; printf '{"role": "Build", "task": "%s", "leave": "%s"}\n' "$ITEM" "$OTHER_ITEM" >"$(file)"; before="$(cat "$(file)")"
nt end SUCCEEDED --task "$OTHER_ITEM"; quiet "end --task of the item left, beside a plain task"
is "a note with a task is not matched by its leave" "$before" "$(cat "$(file)")"
# the kept stage is read as the plain one was: the same item with no end goes on
kept; before="$(cat "$(file)")"; nt role Build "$ITEM"; quiet "role of the kept stage"
is "the kept stage goes on: nothing is written" "$before" "$(cat "$(file)")"
nt role Playtest "$ITEM"; is "a hand-over of the kept stage writes nothing" "$before" "$(cat "$(file)")"
kept; nt role Build "$THIRD_ITEM"; note_is "a role for a new task starts fresh" '{"role": "Build", "task": "LAN-9"}'
kept_ended; nt role Build "$ITEM"; note_is "the kept stage that ended starts again" '{"role": "Build", "task": "LAN-5"}'
kept; nt end SUCCEEDED; nt role Build "$ITEM"; note_is "the kept stage that ended after the leave starts again" '{"role": "Build", "task": "LAN-5"}'
fresh; nt leave "$ITEM"; nt leave "$OTHER_ITEM"; note_is "a later leave replaces it" '{"leave": "LAN-6"}'
fresh; nt leave lan-5; note_is "leave: a lower-case id" '{"leave": "LAN-5"}'
fresh; nt leave "#$NUMBER"; note_is "leave: a number takes the project key" '{"leave": "DEM-107"}'
fresh; nt leave "$LOCAL_SLICE"; quiet "leave of a local slice"; none "a local slice has no card to leave"
nt role Build "$ITEM"; before="$(cat "$(file)")"; nt leave "$LOCAL_SLICE"; is "a local slice changes no note" "$before" "$(cat "$(file)")"
fresh; nt leave "$ITEM" --session "$OTHER_SESSION"; note_is "leave --session" '{"leave": "LAN-5"}' "$OTHER_SESSION"; none "only that session"
# an end written after a leave keeps both
fresh; nt leave "$ITEM"; nt end SUCCEEDED; note_is "end after a leave" '{"leave": "LAN-5", "end": "SUCCEEDED"}'
nt end FAILED; note_is "a later end after a leave" '{"leave": "LAN-5", "end": "FAILED"}'
fresh; nt leave "$ITEM"; nt end SUCCEEDED --task "$ITEM"; note_is "end --task of the task left" '{"leave": "LAN-5", "end": "SUCCEEDED"}'
fresh; nt leave "$NUMBER_ITEM"; nt end SUCCEEDED --task "$NUMBER"; note_is "end --task with a number" '{"leave": "DEM-107", "end": "SUCCEEDED"}'
fresh; nt leave "$ITEM"; nt end SUCCEEDED --task "$OTHER_ITEM"; note_is "end --task of another task" '{"leave": "LAN-5"}'
# on a note that holds only a leave, a role filter needs --task of the task left: gates/next-step ends the Planning role with no task
fresh; nt leave "$ITEM"; nt end SUCCEEDED --role Planning; quiet "end --role after a leave, no --task"
note_is "a role filter alone writes nothing on a leave" '{"leave": "LAN-5"}'
nt end SUCCEEDED --role Build; note_is "another role alone writes nothing on a leave" '{"leave": "LAN-5"}'
nt end FAILED; nt end SUCCEEDED --role Planning; note_is "a role filter alone keeps the end a leave has" '{"leave": "LAN-5", "end": "FAILED"}'
fresh; nt leave "$ITEM"; nt end SUCCEEDED --role Build --task "$ITEM"; quiet "end --role --task after a leave"
note_is "a role filter with the task left writes the end" '{"leave": "LAN-5", "end": "SUCCEEDED"}'
fresh; nt leave "$NUMBER_ITEM"; nt end SUCCEEDED --task "$NUMBER" --role Playtest,Build
note_is "a role filter with the number of the task left" '{"leave": "DEM-107", "end": "SUCCEEDED"}'
fresh; nt leave "$ITEM"; nt end SUCCEEDED --role Build --task "$OTHER_ITEM"; note_is "end --role for another task" '{"leave": "LAN-5"}'
# a task chosen after the launch wins
fresh; nt leave "$ITEM"; nt role Build "$ITEM"; note_is "a later role replaces the leave" '{"role": "Build", "task": "LAN-5"}'
fresh; nt leave "$ITEM"; nt end SUCCEEDED; nt role Planning "$OTHER_ITEM"
note_is "a later role replaces the leave and its end" '{"role": "Planning", "task": "LAN-6"}'
nt leave; check "leave with no task" "$EXIT_USAGE" "$RC"; contains "the usage line names leave" "leave" "$ERR"
nt leave "$ITEM" extra; check "leave with an extra argument" "$EXIT_USAGE" "$RC"
nt leave "$ITEM" --role Build; check "leave takes no --role" "$EXIT_USAGE" "$RC"
nt leave "$ITEM" --task "$ITEM"; check "leave takes no --task" "$EXIT_USAGE" "$RC"
set_adapter '{"tracker": {"name": "the file tracker", "project": "DEM"}}'
fresh; nt leave "$ITEM"; quiet "leave in a project with another tracker"; none "leave: another tracker"
set_adapter '{"tracker": {"name": "Lanify", "project": "DEM", "writes": "auto"}}'
fresh; AGENT_KIT_LIVE_NOTE=off nt leave "$ITEM"; quiet "leave with the switch off"; none "leave: switch off"
mv "$connector/setup.json" "$connector/setup.off"
fresh; nt leave "$ITEM"; quiet "leave with no setup.json"; none "leave: no setup.json"
mv "$connector/setup.off" "$connector/setup.json"

# --- stopped -------------------------------------------------------------------------------------------------------------------------
fresh; mkdir -p "$notes"
nt stopped "$SESSION"; check "no .stopped file" "$EXIT_NO" "$RC"; quiet_out="$OUT$ERR"; is "stopped prints nothing" "" "$quiet_out"
: >"$notes/$SESSION.stopped"
nt stopped "$SESSION"; check "the .stopped file is there" 0 "$RC"; is "stopped prints nothing when yes" "" "$OUT$ERR"
nt stopped "$OTHER_SESSION"; check "another session's .stopped" "$EXIT_NO" "$RC"
nt stopped '../notes/sess-1'; check "a path in place of an id" "$EXIT_NO" "$RC"
mkdir "$notes/dir.stopped"; nt stopped dir; check "a folder is no .stopped file" "$EXIT_NO" "$RC"
AGENT_KIT_LIVE_NOTE=off nt stopped "$SESSION"; check "the switch does not hide a stop" 0 "$RC"

# --- the stages: a slice, an XL parent, a parent of what is planned -------------------------------------------------------------------
fresh; nt role Playtest "$ITEM"
nt role Build "$SLICE"; is "a slice named on the Slices: line stays on its parent" "Playtest LAN-5" "$(field "$JSON_ROLE") $(field "$JSON_TASK")"
nt role Build "$ORDER_SLICE"; is "a slice of the build order stays on its parent" "LAN-5" "$(field "$JSON_TASK")"
nt role Build "$ITEM"; is "the current item changes nothing" "Playtest LAN-5" "$(field "$JSON_ROLE") $(field "$JSON_TASK")"
nt role Build "$OTHER_ITEM"; is "an item only mentioned in the handoff is the next one" "Build LAN-6" "$(field "$JSON_ROLE") $(field "$JSON_TASK")"
fresh; nt role Planning "$THIRD_ITEM"; nt role Build "$PARENT"
is "an XL item gets no Build (it only moves on the board)" "Planning LAN-9" "$(field "$JSON_ROLE") $(field "$JSON_TASK")"
nt role Planning "$PARENT"; is "an XL item can be planned" "Planning LAN-10" "$(field "$JSON_ROLE") $(field "$JSON_TASK")"
fresh; nt role Planning "$SLICE"; nt role Build "$ITEM"
is "a parent that files the item being planned gets no Build" "Planning LAN-7" "$(field "$JSON_ROLE") $(field "$JSON_TASK")"
nt role Planning "$ITEM"; is "that parent can be planned" "Planning LAN-5" "$(field "$JSON_ROLE") $(field "$JSON_TASK")"
fresh; nt role Build "$PARENT"; none "an XL item with no note before it gets no Build"
fresh; nt role Planning "$ITEM"; nt end SUCCEEDED; nt role Build "$ITEM"; is "planning ended, then the build of the same item" "Build -" "$(field "$JSON_ROLE") $(field "$JSON_END")"
fresh; nt role Build "$ITEM"; nt role Planning "$SLICE"; is "a slice of the current item is not planned on its own card either" "Build LAN-5" "$(field "$JSON_ROLE") $(field "$JSON_TASK")"
fresh; mkdir -p "$feat/lan-12-lower"; printf 'Size: XL\n' >"$feat/lan-12-lower/item.md"
nt role Build LAN-12; none "a handoff folder in lower case is found"
rm -rf "$feat/lan-12-lower"; mkdir -p "$feat/LAN-13-sized"; printf 'Size: XLarge\n' >"$feat/LAN-13-sized/item.md"
nt role Build LAN-13; is "Size: XLarge is no XL" LAN-13 "$(field "$JSON_TASK")"

exit "$fails"
