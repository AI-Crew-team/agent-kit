#!/usr/bin/env bash
# kit/bin/stages/started with --session: rows of one session, kept in $HOME/.local/state/agent-kit/started.tsv (or
# AGENT_KIT_STARTED_FILE), so a session with no item and no git repository can record a process and stop exactly it. Also
# `keep`. The processes are `sleep 4242`, started here and stopped here by PID. Docker is tests/delivery/started-docker.test.sh.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/started/lib.sh"
readonly CODEX_ID=codex-thread-1
readonly GROK_ID=grok-session-1
readonly WHY_TEXT="the owner asked to keep the preview open"
readonly ITEM_ID=21
readonly GRACE=1 WANT_COLUMNS=4

# --- usage errors ------------------------------------------------------------------------------------------------------------
p="$(spawn)"
usage "add with both --item and --session" add --item "$ITEM_ID" --session "$p"
DIR="$repo" usage "stop with both" stop --item "$ITEM_ID" --session
DIR="$repo" usage "forget with both" forget --item "$ITEM_ID" --session
DIR="$repo" usage "list with both" list --item "$ITEM_ID" --session
check "add with neither" "$EXIT_USAGE" "$(rcof add "$p")"
check "stop with neither" "$EXIT_USAGE" "$(rcof stop)"
check "forget with neither" "$EXIT_USAGE" "$(rcof forget)"
usage "--session takes no value: a PID after it is the target, add without a PID is a usage error" add --session

# --- no session id: exit 2, and the line says to use --item ------------------------------------------------------------------
out="$( ( unset CLAUDE_CODE_SESSION_ID CODEX_THREAD_ID GROK_SESSION_ID ANTIGRAVITY_CONVERSATION_ID; run add --session "$p" ) )"; rc=$?
( unset CLAUDE_CODE_SESSION_ID; usage "add --session without a session id" add --session "$p" )
contains "the line says to use --item" "--item" "$out"
( unset CLAUDE_CODE_SESSION_ID; usage "list --session without a session id" list --session )
( unset CLAUDE_CODE_SESSION_ID; usage "stop --session without a session id" stop --session )

# --- add and list outside a git repository -----------------------------------------------------------------------------------
p1="$(spawn)"
out="$(run add --session --label web "$p1")"; rc=$?; check "add --session outside a git repository" 0 "$rc"
[ -f "$state_file" ] || { echo "  no rows file at $state_file"; fails=$((fails+1)); }
check "one row" 1 "$(rows_in "$state_file")"
out="$(run list --session)"; rc=$?; check "list --session outside a git repository" 0 "$rc"
same "list --session: the PID, the label and alive" "$(printf '%s\tweb\talive' "$p1")" "$(list_line "$out" "$p1")"
check "list --session prints four columns" "$WANT_COLUMNS" "$(awk -F'\t' 'NR == 1 { print NF }' <<<"$out")"
out="$(AGENT_KIT_STARTED_FILE="$tmp/other.tsv" run add --session --label elsewhere "$p1")"; rc=$?
check "add with AGENT_KIT_STARTED_FILE" 0 "$rc"
check "the override file got the row" 1 "$(rows_in "$tmp/other.tsv")"
check "the default file did not" 1 "$(rows_in "$state_file")"
out="$(AGENT_KIT_STARTED_FILE="$tmp/other.tsv" run list --session)"; contains "list reads the override file" elsewhere "$out"
rm -f "$tmp/other.tsv"

# --- one session never sees or stops another's rows --------------------------------------------------------------------------
p2="$(spawn)"
out="$(as "$SESSION_B" run add --session --label theirs "$p2")"; rc=$?; check "add from another session" 0 "$rc"
out="$(run list --session)"; lacks "session A does not see B's row" "$p2" "$out"; contains "session A still sees its own" "$p1" "$out"
out="$(as "$SESSION_B" run list --session)"; contains "session B sees its own" "$p2" "$out"; lacks "session B does not see A's row" "$p1" "$out"
# plain list keeps today's output: the item rows of the repository
p3="$(spawn)"; DIR="$repo" run add --item "$ITEM_ID" --label item-row "$p3" >/dev/null
out="$(DIR="$repo" run list)"
contains "plain list shows the item row" "$(printf '%s\t%s\titem-row\talive' "$p3" "$ITEM_ID")" "$out"
lacks "plain list does not show a session row" web "$out"; lacks "nor another session's" theirs "$out"
out="$(DIR="$repo" run list --item "$ITEM_ID")"; lacks "list --item lacks session rows" web "$out"
alive_check "an item row" "$p3"

# --- the session id comes from the tool's own variable ----------------------------------------------------------------------
p4="$(spawn)"; p5="$(spawn)"
out="$( ( unset CLAUDE_CODE_SESSION_ID; export CODEX_THREAD_ID="$CODEX_ID"; run add --session --label codex-row "$p4"; run list --session ) )"
contains "CODEX_THREAD_ID is a session id" "$p4" "$out"
out="$( ( unset CLAUDE_CODE_SESSION_ID; export GROK_SESSION_ID="$GROK_ID"; run add --session --label grok-row "$p5"; run list --session ) )"
contains "GROK_SESSION_ID is a session id" "$p5" "$out"; lacks "...and not the Codex session's row" "$p4" "$out"

# --- stop --session: exactly this session's recorded PIDs --------------------------------------------------------------------
bystander="$(spawn)"   # same command line, never recorded
out="$(run stop --session --grace "$GRACE")"; rc=$?; check "stop --session" 0 "$rc"
contains "stopped, with its label" "stopped $p1 web" "$out"
gone_check "the recorded process" "$p1"
alive_check "another session's process" "$p2"
alive_check "an item row's process" "$p3"
alive_check "an unrecorded process with the same command line" "$bystander"
out="$(run list --session)"; same "the session has no rows left" "" "$out"
out="$(as "$SESSION_B" run list --session)"; contains "session B keeps its row" "$p2" "$out"
out="$(run stop --session)"; rc=$?; check "stop with nothing recorded" 0 "$rc"; same "prints nothing" "" "$out"
out="$(as "$SESSION_B" run stop --session --grace "$GRACE")"; contains "session B stops its own" "stopped $p2 theirs" "$out"
gone_check "session B's process" "$p2"

# --- gone and reused -----------------------------------------------------------------------------------------------------------
pg="$(spawn)"; run add --session --label tmp "$pg" >/dev/null
kill -KILL "$pg"; wait_gone "$pg"
out="$(run list --session)"; same "list: gone" "$(printf '%s\ttmp\tgone' "$pg")" "$(list_line "$out" "$pg")"
out="$(run stop --session)"; contains "stop: gone" "gone $pg tmp" "$out"
pr="$(spawn)"; run add --session --label svc "$pr" >/dev/null
fake_lstart "$pr" "$state_file"
out="$(run list --session)"; same "list: reused" "$(printf '%s\tsvc\treused' "$pr")" "$(list_line "$out" "$pr")"
out="$(run stop --session --grace "$GRACE")"; rc=$?; check "stop of a reused PID" 0 "$rc"
contains "reused is named" "reused $pr svc: start time differs, left alone" "$out"
lacks "reused is not stopped" "stopped $pr" "$out"
alive_check "the process with a reused PID" "$pr"

# --- forget --session: rows only --------------------------------------------------------------------------------------------------
pf="$(spawn)"; run add --session --label keepme "$pf" >/dev/null
out="$(run forget --session)"; rc=$?; check "forget --session" 0 "$rc"
alive_check "forget leaves the process running" "$pf"
same "forget removed the rows" "" "$(run list --session)"

# --- item rows and the repository file are not affected ---------------------------------------------------------------------------
out="$(DIR="$repo" run stop --item "$ITEM_ID" --grace "$GRACE")"; contains "item stop as before" "stopped $p3 item-row" "$out"
gone_check "the item row's process" "$p3"

# --- keep -----------------------------------------------------------------------------------------------------------------------
pk1="$(spawn)"; pk2="$(spawn)"
run add --session --label one "$pk1" >/dev/null; run add --session --label two "$pk2" >/dev/null
usage "keep without --why" keep --session
usage "keep with an empty --why" keep --session --why ""
usage "keep without --session" keep --why "$WHY_TEXT"
DIR="$repo" usage "keep --item" keep --item "$ITEM_ID" --why "$WHY_TEXT"
DIR="$repo" usage "keep with both" keep --item "$ITEM_ID" --session --why "$WHY_TEXT"
( unset CLAUDE_CODE_SESSION_ID; usage "keep without a session id" keep --session --why "$WHY_TEXT" )
out="$(run keep --session --why "$WHY_TEXT")"; rc=$?; check "keep --session --why (all rows)" 0 "$rc"
out="$(run keep --session --why "$WHY_TEXT" "$pk1")"; rc=$?; check "keep with a named target" 0 "$rc"
out="$(run list --session)"
same "keep leaves the rows: one" "$(printf '%s\tone\talive' "$pk1")" "$(list_line "$out" "$pk1")"
same "keep leaves the rows: two" "$(printf '%s\ttwo\talive' "$pk2")" "$(list_line "$out" "$pk2")"
alive_check "keep leaves the process one" "$pk1"; alive_check "keep leaves the process two" "$pk2"
out="$(run stop --session --grace "$GRACE")"; contains "a kept row can still be stopped: one" "stopped $pk1 one" "$out"; contains "two" "stopped $pk2 two" "$out"

# --- help names the new words -------------------------------------------------------------------------------------------------------
out="$(run --help)"
contains "--help names --session" "--session" "$out"; contains "--help names keep" "keep" "$out"
contains "--help names container:" "container:" "$out"; contains "--help names compose:" "compose:" "$out"

exit "$fails"
