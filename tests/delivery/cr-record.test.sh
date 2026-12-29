#!/usr/bin/env bash
# kit/bin/host/cr-record: records which session opened a change request (add, show, forget) and reads that session's activity
# from its transcript (activity: owner_last, open_question). Fixture repo, sessions and transcripts are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly EXIT_NONE=1
readonly BRANCH_SLASH=feat/x-one
readonly BRANCH_PLAIN=plain
readonly BRANCH_FLOW=feat/flow
readonly BRANCH_LATE=feat/late
readonly SESSION_ENV=env-session
readonly SESSION_ARG=arg-session
readonly SESSION_NO_FILE=no-such-session
readonly SESSION_A=sess-a
readonly ITEM_ONE=12
readonly ITEM_TWO=ABC-7
readonly CR_ONE='https://example.test/cr/1'
readonly CR_TWO='https://example.test/cr/2'
readonly NUMBER_ONLY=12   # a link's last segment on its own names no request
readonly OPENED_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z$'
readonly OPENED_OLD='2001-01-01T00:00:00Z'
readonly TS_OWNER_1='2026-12-01T10:00:00.000Z'
readonly TS_OWNER_2='2026-12-01T11:30:15.250Z'
readonly TS_OWNER_2_OUT='2026-12-01T11:30:15Z'
readonly TS_LATE='2026-12-01T12:00:00.000Z'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR
cr="$src/kit/bin/host/cr-record"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
git -C "$repo" commit -q --allow-empty -m first
git -C "$repo" worktree add -q -b feat/other "$tmp/wt" main
cfg="$tmp/cfg"; mkdir -p "$cfg/projects/proj-one"
run() { ( cd "${DIR:-$repo}" && "$cr" "$@" 2>&1 ); }
rec_file() { echo "$repo/.git/agent-kit/requests/$1.json"; }

# --- add and show -------------------------------------------------------------------------------------------------------
out="$(run add --branch "$BRANCH_SLASH" --origin workflow --item "$ITEM_ONE" --cr "$CR_ONE" --session "$SESSION_ARG" --config-dir "$cfg")"; rc=$?
check "add" 0 "$rc"
[ -f "$(rec_file "$BRANCH_SLASH")" ] || { echo "  add: no record at requests/$BRANCH_SLASH.json"; fails=$((fails+1)); }
out="$(run show "$BRANCH_SLASH")"; rc=$?; check "show" 0 "$rc"
for k in branch origin item cr session config_dir opened; do
  jq -e "has(\"$k\")" <<<"$out" >/dev/null 2>&1 || { echo "  show: no key $k"; fails=$((fails+1)); }
done
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
eq "branch" "$BRANCH_SLASH" "$(jq -r .branch <<<"$out")"
eq "origin" workflow "$(jq -r .origin <<<"$out")"
eq "item" "$ITEM_ONE" "$(jq -r .item <<<"$out")"
eq "cr" "$CR_ONE" "$(jq -r .cr <<<"$out")"
eq "session" "$SESSION_ARG" "$(jq -r .session <<<"$out")"
eq "config_dir" "$cfg" "$(jq -r .config_dir <<<"$out")"
jq -e --arg re "$OPENED_RE" '.opened | test($re)' <<<"$out" >/dev/null || { echo "  opened is not UTC YYYY-MM-DDTHH:MM:SSZ: $(jq -r .opened <<<"$out")"; fails=$((fails+1)); }

# defaults come from the two environment variables; the other worktree sees the same record
out="$(DIR="$tmp/wt" CLAUDE_CODE_SESSION_ID="$SESSION_ENV" CLAUDE_CONFIG_DIR="$cfg" run add --branch "$BRANCH_PLAIN" --origin other)"; rc=$?
check "add with env defaults" 0 "$rc"
out="$(run show "$BRANCH_PLAIN")"
eq "default session" "$SESSION_ENV" "$(jq -r .session <<<"$out")"
eq "default config_dir" "$cfg" "$(jq -r .config_dir <<<"$out")"
eq "item null" null "$(jq -r '.item' <<<"$out")"
eq "cr null" null "$(jq -r '.cr' <<<"$out")"
out="$(HOME="$tmp/h2" run add --branch no-env --origin other)"; rc=$?; check "add with no env" 0 "$rc"
out="$(run show no-env)"
eq "no session is null" null "$(jq -r .session <<<"$out")"
eq "config_dir falls back to HOME/.claude" "$tmp/h2/.claude" "$(jq -r .config_dir <<<"$out")"

# a second add replaces the fields and keeps the first opened
f="$(rec_file "$BRANCH_SLASH")"
jq --arg o "$OPENED_OLD" '.opened = $o' "$f" >"$f.t" && mv "$f.t" "$f"
out="$(run add --branch "$BRANCH_SLASH" --origin workflow --item "$ITEM_TWO" --cr "$CR_TWO" --session "$SESSION_A" --config-dir "$tmp/cfg2")"; rc=$?
check "second add" 0 "$rc"
out="$(run show "$BRANCH_SLASH")"
eq "second add keeps opened" "$OPENED_OLD" "$(jq -r .opened <<<"$out")"
eq "second add replaces cr" "$CR_TWO" "$(jq -r .cr <<<"$out")"
eq "second add replaces item" "$ITEM_TWO" "$(jq -r .item <<<"$out")"
eq "second add replaces session" "$SESSION_A" "$(jq -r .session <<<"$out")"
eq "second add replaces config_dir" "$tmp/cfg2" "$(jq -r .config_dir <<<"$out")"

# workflow is never replaced by other
out="$(run add --branch "$BRANCH_SLASH" --origin other --cr "https://example.test/other")"; rc=$?
check "other over workflow exits 0" 0 "$rc"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || { echo "  other over workflow: expected one line, got: $out"; fails=$((fails+1)); }
out="$(run show "$BRANCH_SLASH")"
eq "workflow stays" workflow "$(jq -r .origin <<<"$out")"
eq "cr unchanged by the refused add" "$CR_TWO" "$(jq -r .cr <<<"$out")"
# other then workflow upgrades
run add --branch "$BRANCH_PLAIN" --origin workflow >/dev/null
eq "other becomes workflow" workflow "$(jq -r .origin <<<"$(run show "$BRANCH_PLAIN")")"

# --part: the record says the request does not finish its item
out="$(run add --branch partrec --origin other --item "$ITEM_ONE" --part)"; rc=$?; check "add --part" 0 "$rc"
eq "--part: part true" true "$(jq -r .part <<<"$(run show partrec)")"
eq "no --part: part false" false "$(jq -r .part <<<"$(run show "$BRANCH_PLAIN")")"
run add --branch partrec --origin other --item "$ITEM_ONE" >/dev/null
eq "a second add without --part sets it again" false "$(jq -r .part <<<"$(run show partrec)")"
run add --branch partrec --origin other --item "$ITEM_ONE" --part >/dev/null
eq "a second add with --part" true "$(jq -r .part <<<"$(run show partrec)")"
out="$(run add --branch partflow --origin workflow --item "$ITEM_ONE" --part)"; rc=$?; check "--part with origin workflow" "$EXIT_USAGE" "$rc"
[ ! -f "$(rec_file partflow)" ] || { echo "  --part with workflow: a record was written"; fails=$((fails+1)); }

# show: none, broken
out="$(run show never-added)"; rc=$?; check "show with no record" "$EXIT_NONE" "$rc"; eq "show with no record prints nothing" "" "$out"
mkdir -p "$repo/.git/agent-kit/requests"; echo '{broken' >"$(rec_file broken)"
out="$(run show broken)"; rc=$?; check "show broken JSON" "$EXIT_USAGE" "$rc"
[ "$(printf '%s\n' "$out" | wc -l | tr -d ' ')" = 1 ] || { echo "  show broken: expected one line, got: $out"; fails=$((fails+1)); }
out="$(run activity never-added)"; rc=$?; check "activity with no record" "$EXIT_NONE" "$rc"

# usage errors
out="$(run add --branch x --origin sideways)"; rc=$?; check "unknown origin" "$EXIT_USAGE" "$rc"
out="$(run add --branch x --origin other --item 'bad id')"; rc=$?; check "bad item id" "$EXIT_USAGE" "$rc"
out="$(run add --branch x --origin other --item .hidden)"; rc=$?; check "dotted item id" "$EXIT_USAGE" "$rc"
out="$(run add --origin other)"; rc=$?; check "no branch" "$EXIT_USAGE" "$rc"
out="$(run frobnicate)"; rc=$?; check "unknown subcommand" "$EXIT_USAGE" "$rc"
out="$(DIR="$tmp" run show x)"; rc=$?; check "outside a git worktree" "$EXIT_USAGE" "$rc"
nb="$tmp/nojq"; nojq_bin "$nb"
out="$( cd "$repo" && PATH="$nb" /bin/bash "$cr" show x 2>&1 )"; rc=$?; check "no jq" "$EXIT_USAGE" "$rc"

# forget removes the record and the empty folders it leaves
run forget "$BRANCH_SLASH" >/dev/null; rc=$?; check "forget" 0 "$rc"
[ ! -e "$(rec_file "$BRANCH_SLASH")" ] || { echo "  forget: record remains"; fails=$((fails+1)); }
[ ! -d "$repo/.git/agent-kit/requests/feat" ] || { echo "  forget: empty folder feat/ remains"; fails=$((fails+1)); }
[ -d "$repo/.git/agent-kit/requests" ] || { echo "  forget: requests/ itself was removed"; fails=$((fails+1)); }
run forget "$BRANCH_SLASH" >/dev/null; rc=$?; check "forget with none" 0 "$rc"
run add --branch "$BRANCH_FLOW" --origin other >/dev/null; run add --branch feat/keep --origin other >/dev/null
run forget "$BRANCH_FLOW" >/dev/null
[ -f "$(rec_file feat/keep)" ] || { echo "  forget: removed a sibling's record or folder"; fails=$((fails+1)); }

# --- activity -----------------------------------------------------------------------------------------------------------
# Transcript records.
human() { jq -nc --arg t "$1" --arg ts "$2" '{type: "user", timestamp: $ts, entrypoint: "cli", origin: {kind: "human"}, message: {role: "user", content: $t}}'; }
headless() { jq -nc --arg t "$1" --arg ts "$2" '{type: "user", timestamp: $ts, entrypoint: "sdk-cli", turnOrigin: "sdk", message: {role: "user", content: $t}}'; }
peer() { jq -nc --arg t "$1" --arg ts "$2" '{type: "user", timestamp: $ts, isMeta: true, origin: {kind: "peer"}, message: {role: "user", content: $t}}'; }
cmdout() { jq -nc --arg t "<local-command-stdout>$1</local-command-stdout>" --arg ts "$2" '{type: "user", timestamp: $ts, message: {role: "user", content: $t}}'; }
say() { jq -nc --arg t "$1" '{type: "assistant", timestamp: "2026-12-01T09:00:00.000Z", message: {role: "assistant", content: [{type: "text", text: $t}]}}'; }
tool() { jq -nc --arg id "$1" --arg n "$2" '{type: "assistant", message: {role: "assistant", content: [{type: "tool_use", id: $id, name: $n, input: {}}]}}'; }
result() { jq -nc --arg id "$1" '{type: "user", message: {role: "user", content: [{type: "tool_result", tool_use_id: $id, content: "done"}]}}'; }
mksession() {   # mksession SESSION LINE... : writes the transcript for SESSION under the fixture config dir
  local s="$1"; shift
  printf '%s\n' "$@" >"$cfg/projects/proj-one/$s.jsonl"
}
activity() {   # activity BRANCH SESSION : records the branch with SESSION, prints the activity object
  run add --branch "$1" --origin workflow --session "$2" --config-dir "$cfg" >/dev/null
  run activity "$1"
}
q() { jq -r "$2" <<<"$1"; }

# no session in the record
run add --branch nosess --origin other --config-dir "$cfg" >/dev/null
out="$(run activity nosess)"; rc=$?; check "activity, no session" 0 "$rc"
eq "no session: transcript" null "$(q "$out" .transcript)"
eq "no session: owner_last" null "$(q "$out" .owner_last)"
eq "no session: open_question" false "$(q "$out" .open_question)"
jq -e 'has("session") and has("opened")' <<<"$out" >/dev/null || { echo "  activity lacks session or opened"; fails=$((fails+1)); }
# a session with no transcript file
out="$(activity feat/nofile "$SESSION_NO_FILE")"; rc=$?; check "activity, no transcript file" 0 "$rc"
eq "no file: transcript" null "$(q "$out" .transcript)"
eq "no file: owner_last" null "$(q "$out" .owner_last)"
eq "no file: open_question" false "$(q "$out" .open_question)"

# owner_last: the last owner message; a headless prompt, a subagent report and command output do not count
mksession s-owner "$(human "start" "$TS_OWNER_1")" "$(say "ok")" "$(human "go on" "$TS_OWNER_2")" "$(say "working")" \
  "$(headless "headless prompt" "$TS_LATE")" "$(peer "subagent report" "$TS_LATE")" "$(cmdout "output" "$TS_LATE")"
out="$(activity feat/owner s-owner)"
eq "owner_last is the last owner message" "$TS_OWNER_2_OUT" "$(q "$out" .owner_last)"
eq "transcript is the file read" "$cfg/projects/proj-one/s-owner.jsonl" "$(q "$out" .transcript)"
mksession s-noowner "$(headless "headless prompt" "$TS_LATE")" "$(peer "subagent report" "$TS_LATE")" "$(cmdout "output" "$TS_LATE")" "$(say "hi")"
eq "no owner message: owner_last null" null "$(q "$(activity feat/noowner s-noowner)" .owner_last)"

# open_question: AskUserQuestion
mksession s-ask "$(human "start" "$TS_OWNER_1")" "$(say "Let me ask.")" "$(tool tu1 AskUserQuestion)"
eq "unanswered AskUserQuestion" true "$(q "$(activity feat/ask s-ask)" .open_question)"
mksession s-ask-done "$(human "start" "$TS_OWNER_1")" "$(tool tu1 AskUserQuestion)" "$(result tu1)" "$(say "Thanks, done.")"
eq "answered AskUserQuestion" false "$(q "$(activity feat/askdone s-ask-done)" .open_question)"
mksession s-ask-other "$(human "start" "$TS_OWNER_1")" "$(tool tu1 AskUserQuestion)" "$(result tu9)"
eq "a result for another id does not answer" true "$(q "$(activity feat/askother s-ask-other)" .open_question)"
mksession s-ask-bash "$(human "start" "$TS_OWNER_1")" "$(tool tu1 Bash)" "$(say "Running it.")"
eq "another tool is no question" false "$(q "$(activity feat/askbash s-ask-bash)" .open_question)"

# open_question: text holds nothing, whatever it ends with; only an unanswered AskUserQuestion does
mksession s-q-last "$(human "start" "$TS_OWNER_1")" "$(say $'I changed two files.\n\nShall I merge it?')"
eq "a question in text holds nothing back" false "$(q "$(activity feat/qlast s-q-last)" .open_question)"
mksession s-q-stmt "$(human "start" "$TS_OWNER_1")" "$(say "Done. All checks pass.")"
eq "ends with a statement" false "$(q "$(activity feat/qstmt s-q-stmt)" .open_question)"
# text after the call does not answer it; an owner message does
mksession s-ask-text "$(human "start" "$TS_OWNER_1")" "$(tool tu1 AskUserQuestion)" "$(say "Waiting for your answer.")"
eq "text after the call does not answer it" true "$(q "$(activity feat/asktext s-ask-text)" .open_question)"
mksession s-ask-human "$(human "start" "$TS_OWNER_1")" "$(tool tu1 AskUserQuestion)" "$(human "yes" "$TS_OWNER_2")"
eq "an owner message follows the call" false "$(q "$(activity feat/askhuman s-ask-human)" .open_question)"
mksession s-ask-head "$(human "start" "$TS_OWNER_1")" "$(tool tu1 AskUserQuestion)" "$(headless "headless prompt" "$TS_LATE")"
eq "a headless prompt is not an owner reply" true "$(q "$(activity feat/askhead s-ask-head)" .open_question)"
# a call in a subagent record or a meta record is not the agent's
mksession s-ask-side "$(human "start" "$TS_OWNER_1")" "$(say "Working on it.")" "$(tool tu1 AskUserQuestion | jq -c '.isSidechain = true')" "$(tool tu2 AskUserQuestion | jq -c '.isMeta = true')"
eq "sidechain and meta records are not the agent's" false "$(q "$(activity feat/askside s-ask-side)" .open_question)"
mksession s-empty ""
eq "an empty transcript holds nothing back" false "$(q "$(activity feat/empty s-empty)" .open_question)"

# restart: opened becomes now, everything else stays; no record exits 1
run add --branch feat/restart --origin workflow --item "$ITEM_ONE" --session "$SESSION_ARG" >/dev/null
jq --arg o "$OPENED_OLD" '.opened = $o' "$(rec_file feat/restart)" >"$tmp/r.json" && mv "$tmp/r.json" "$(rec_file feat/restart)"
run restart feat/restart >/dev/null; check "restart" 0 $?
out="$(run show feat/restart)"
[ "$(jq -r .opened <<<"$out")" != "$OPENED_OLD" ] || { echo "  restart left opened as it was"; fails=$((fails+1)); }
eq "restart keeps the item" "$ITEM_ONE" "$(jq -r .item <<<"$out")"
run restart feat/none >/dev/null; check "restart with no record" "$EXIT_NONE" $?

# a record made in one linked worktree is read from another
mksession s-wt "$(human "start" "$TS_OWNER_1")" "$(tool tu1 AskUserQuestion)"
run add --branch "$BRANCH_LATE" --origin workflow --session s-wt --config-dir "$cfg" >/dev/null
out="$(DIR="$tmp/wt" run activity "$BRANCH_LATE")"; rc=$?; check "activity from another worktree" 0 "$rc"
eq "activity from another worktree: open_question" true "$(q "$out" .open_question)"
eq "show from another worktree" "$BRANCH_LATE" "$(jq -r .branch <<<"$(DIR="$tmp/wt" run show "$BRANCH_LATE")")"
DIR="$tmp/wt" run forget "$BRANCH_LATE" >/dev/null
[ ! -e "$(rec_file "$BRANCH_LATE")" ] || { echo "  forget from another worktree left the record"; fails=$((fails+1)); }

# owns BRANCH LINK: 0 when the record names that request, 1 for no record or another request, 2 for a record that names none
run add --branch feat/owns --origin other --cr https://example.test/o/r/pull/12 >/dev/null
run owns feat/owns https://example.test/o/r/pull/12 >/dev/null; check "owns: the recorded request" 0 $?
run owns feat/owns https://example.test/o/r/pull/12/ >/dev/null; check "owns: a trailing slash" 0 $?
run owns feat/owns https://example.test/o/r/pull/13 >/dev/null; check "owns: another request" "$EXIT_NONE" $?
run owns feat/owns 'https://example.test/o/r/pull/12?tab=files' >/dev/null; check "owns: a query" 0 $?
run owns feat/owns 'https://example.test/o/r/pull/12/#note_1' >/dev/null; check "owns: a fragment after a slash" 0 $?
run owns feat/owns https://example.test/o/other/pull/12 >/dev/null; check "owns: the same number in another repository" "$EXIT_NONE" $?
run owns feat/owns https://other.test/o/r/pull/12 >/dev/null; check "owns: the same number on another host" "$EXIT_NONE" $?
run owns feat/owns "$NUMBER_ONLY" >/dev/null; check "owns: the number alone" "$EXIT_NONE" $?
run add --branch feat/owns --origin other --cr 'https://example.test/o/r/pull/12/?tab=files' >/dev/null
run owns feat/owns https://example.test/o/r/pull/12 >/dev/null; check "owns: the record holds a query and a slash" 0 $?
run owns feat/none https://example.test/o/r/pull/12 >/dev/null; check "owns: no record" "$EXIT_NONE" $?
run owns feat/owns >/dev/null 2>&1; check "owns: no link given" "$EXIT_USAGE" $?
run add --branch feat/owns --origin other >/dev/null
run owns feat/owns https://example.test/o/r/pull/12 >/dev/null 2>&1; check "owns: a record with no link" "$EXIT_USAGE" $?
printf 'not json' >"$(rec_file feat/owns)"
run owns feat/owns https://example.test/o/r/pull/12 >/dev/null 2>&1; check "owns: a broken record" "$EXIT_USAGE" $?

HELP_LAST="  Exit 2 on a usage error, an item id valid_item_id refuses, an unknown origin, outside a git worktree, or no jq."
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/host/cr-record" "$out"
lacks "--help holds no code: set" "set -" "$out"
lacks "--help holds no code: source" "source " "$out"
lacks "--help holds no code: readonly" "readonly " "$out"
eq "--help ends at the last header line" "$HELP_LAST" "$(tail -n 1 <<<"$out")"

[ "$fails" = 0 ] && echo "cr-record: all tests pass"
exit "$fails"
