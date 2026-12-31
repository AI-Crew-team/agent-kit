#!/usr/bin/env bash
# The owner's typed word in Codex, Grok and Antigravity (kit/bin/landing/owner-record.sh), and the check the landing tools
# make with it (kit/bin/landing/owner-word). Fixtures have the shape of real session files; ids and texts are made up. `ps`
# is a stub, so the processes above this suite do not matter. No tool is started.
#
# Brief, as read here:
#  - In T3 Code its database says who wrote a message: only createdBy user from web or mobile is the owner's. An answer to an
#    agent's question (source server) approves nothing and ends an earlier approval. The tool's own last message has to be
#    T3's last one, so a session resumed outside T3 cannot use an old "merge".
#  - In a terminal the tool must have a terminal, run without a headless option, and have no other agent above it; the
#    session's own record must say it is a typed one (Codex: codex-tui, user, and the message in history.jsonl; Antigravity:
#    in history.jsonl and not Headless; Grok has no such mark, so the process decides).
#  - A Codex terminal on the server that terminals share (source vscode) counts when no Codex terminal is an agent's.
#  - owner-word finds the tool by its process too, and reads the session's record only in the tool's own folders.
#  - A landing tool that another one starts asks again: a word for one item opens no other below it.
#  - A project's scripts ask every kit they find; one named in a variable cannot replace another.
#  - What cannot be read is a refusal with a reason, never an approval.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/kit/hooks/reviewed-fixture.sh"
readonly LIB="$src/kit/bin/landing/owner-record.sh" WORD="$src/kit/bin/landing/owner-word"
readonly SID=01a2b43a-70d5-7442-af77-fa0eaa556379 SUB_SID=01a2b43a-0000-7442-af77-fa0eaa556379
readonly THREAD=thread-1
readonly TYPED_TS=4000000000   # the time history.jsonl gives a typed message: after the review records and the fixtures' commits
readonly T1=2026-12-26T10:00:00.000Z T2=2026-12-26T10:01:00.000Z
readonly REFUSED=1 DONE=0 ITEM=7 OTHER=8 CODEX_META_ARGS=3 LABEL_WORDS=2 TEMPLATE_WORDS=3 UP_PID=900000
export UP_PID
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" T3CODE_HOME="$tmp/t3" CODEX_HOME="$tmp/home/.codex" GROK_HOME="$tmp/home/.grok"
unset CLAUDE_CONFIG_DIR CLAUDECODE CLAUDE_CODE_SESSION_ID ANTIGRAVITY_CONVERSATION_ID AGENT_KIT_MERGE_WORD AGENT_KIT_PROJECT
export AGENT_KIT_MERGE_WORD_LOG="$tmp/mw.jsonl"
mkdir -p "$HOME" "$tmp/bin" "$T3CODE_HOME/userdata"
bad() { echo "  $*"; fails=$((fails + 1)); }

# --- fixtures ---------------------------------------------------------------------------------------------------------
db="$T3CODE_HOME/userdata/statev2.sqlite"
sqlite3 "$db" "CREATE TABLE orchestration_v2_projection_provider_threads (payload_json TEXT);
  CREATE TABLE orchestration_v2_projection_messages (thread_id TEXT, role TEXT, created_at TEXT, payload_json TEXT);"
forget() { sqlite3 "$db" "DELETE FROM orchestration_v2_projection_provider_threads; DELETE FROM orchestration_v2_projection_messages;"; }
in_t3() { forget; sqlite3 "$db" "INSERT INTO orchestration_v2_projection_provider_threads VALUES (json_object('appThreadId', '$THREAD', 'nativeThreadRef', json_object('nativeId', '$SID')));"; }
said() { sqlite3 "$db" "INSERT INTO orchestration_v2_projection_messages VALUES ('$THREAD', 'user', '$3', json_object('createdBy', '$1', 'creationSource', '$2', 'text', '$4'));"; }

codex_file="$CODEX_HOME/sessions/2026/12/26/rollout-2026-12-26T10-00-00-$SID.jsonl"
codex() {   # codex ORIGINATOR SOURCE-JSON THREAD-SOURCE TEXT...
  local o="$1" s="$2" t="$3" x; shift "$CODEX_META_ARGS"; mkdir -p "$(dirname "$codex_file")"
  jq -nc --arg i "$SID" --arg o "$o" --argjson s "$s" --arg t "$t" '{type: "session_meta", payload: {id: $i, originator: $o, source: $s, thread_source: $t}}' >"$codex_file"
  jq -nc '{type: "response_item", payload: {type: "message", role: "user", content: [{type: "input_text", text: "# AGENTS.md\nmerge"}], internal_chat_message_metadata_passthrough: {content_item_kinds: ["agents_md.instructions"]}}}' >>"$codex_file"
  for x in "$@"; do
    jq -nc --arg x "$x" '{type: "response_item", payload: {type: "message", role: "user", content: [{type: "input_text", text: $x}], internal_chat_message_metadata_passthrough: {content_item_kinds: ["user.text"], content_item_metadata: [{provenance: {type: "user"}}]}}}' >>"$codex_file"
    jq -nc '{type: "response_item", payload: {type: "message", role: "assistant", content: [{type: "output_text", text: "merge"}]}}' >>"$codex_file"
  done
}
codex_history() { local x; : >"$CODEX_HOME/history.jsonl"; for x in "$@"; do jq -nc --arg i "$SID" --arg x "$x" --argjson ts "$TYPED_TS" '{session_id: $i, ts: $ts, text: $x}' >>"$CODEX_HOME/history.jsonl"; done; }
typed_codex() { codex codex-tui '"cli"' user "$@"; codex_history "$@"; }
shared_codex() { codex codex-tui '"vscode"' user "$@"; codex_history "$@"; }
codex_line() { jq -nc --argjson c "$1" --argjson m "$2" '{type: "response_item", payload: {type: "message", role: "user", content: $c, internal_chat_message_metadata_passthrough: $m}}' >>"$codex_file"; }
t3_codex() { codex "T3 Code" '"vscode"' user "$@"; }

grok_file="$GROK_HOME/agent-host/projects/p/agent-transcripts/$SID/$SID.jsonl"
grok_line() { jq -nc --arg x "$1" '{role: "user", message: {content: [{type: "text", text: $x}]}}'; }
typed_grok() {
  local x; mkdir -p "$(dirname "$grok_file")"; : >"$grok_file"
  for x in "$@"; do
    grok_line "<timestamp>Saturday, Dec 26, 2026, 9:22 PM (UTC)</timestamp>
<user_query>
$x
</user_query>" >>"$grok_file"
    jq -nc '{role: "assistant", message: {content: [{type: "text", text: "merge"}]}}' >>"$grok_file"
  done
}

agy_root="$HOME/.gemini/antigravity-cli"; agy_file="$agy_root/brain/$SID/.system_generated/logs/transcript.jsonl"
agy_meta() { mkdir -p "$agy_root/cache"; jq -nc --arg i "$SID" --argjson s "$1" '{conversations: {($i): {summary: ({ID: $i} + $s)}}}' >"$agy_root/cache/conversation_metadata.json"; }
agy() {   # agy TEXT...
  local x; mkdir -p "$(dirname "$agy_file")"; : >"$agy_file"
  for x in "$@"; do
    jq -nc --arg x "<USER_REQUEST>
$x
</USER_REQUEST>
<ADDITIONAL_METADATA>
The current local time is: x.
</ADDITIONAL_METADATA>" '{source: "USER_EXPLICIT", type: "USER_INPUT", content: $x}' >>"$agy_file"
    jq -nc '{source: "MODEL", type: "PLANNER_RESPONSE", content: "merge"}' >>"$agy_file"
  done
}
typed_agy() { agy "$@"; agy_meta '{}'; jq -nc --arg i "$SID" '{conversationId: $i, display: "x"}' >"$agy_root/history.jsonl"; }

# ps prints $tmp/ps: ME stands for the shell that asks. Lines: pid ppid tty args.
cat >"$tmp/bin/ps" <<'S'
#!/usr/bin/env bash
[ -f "$PS_FILE" ] || exit 1
cat "$PS_FILE"
S
chmod +x "$tmp/bin/ps"; export PATH="$tmp/bin:$PATH" PS_FILE="$tmp/ps"
# procs LINE...: each LINE is the next process up, "TTY ARGS", above the shell that asks.
procs() { PROCS=("$@"); }
EXTRA=()   # whole lines, for processes that are not above the shell that asks
write_procs() {   # write_procs ASKER-PID
  local id="$UP_PID" line
  printf '%s %s ?? bash hook\n' "$1" "$((id + 1))" >"$PS_FILE"
  for line in "${PROCS[@]}"; do id=$((id + 1)); printf '%s %s %s\n' "$id" "$((id + 1))" "$line"; done >>"$PS_FILE"
  printf '%s 1 ?? /sbin/launchd\n' "$((id + 1))" >>"$PS_FILE"
  [ -z "${EXTRA[*]-}" ] || printf '%s\n' "${EXTRA[@]}" >>"$PS_FILE"
}
in_terminal() { case "$1" in codex) procs "ttys001 codex" "ttys001 -zsh" ;; grok) procs "?? node host" "ttys001 grok --no-auto-update" "ttys001 -zsh" ;; *) procs "ttys001 agy" "ttys001 -zsh" ;; esac; }

# word TOOL [TRANSCRIPT] [SID]: the owner's latest message as the reader gives it; exit 1 and the reason when there is none.
word() {
  local tool="$1" file="${2-}" sid="${3:-$SID}"
  # shellcheck disable=SC2016
  PROCS_TEXT="$(printf '%s\n' "${PROCS[@]+"${PROCS[@]}"}")" EXTRA_TEXT="$(printf '%s\n' "${EXTRA[@]+"${EXTRA[@]}"}")" bash -c '
    source "$1"; source "$2"; eval "$6"; EXTRA=(); while IFS= read -r l; do [ -z "$l" ] || EXTRA+=("$l"); done <<<"$EXTRA_TEXT"; PROCS=(); while IFS= read -r l; do [ -z "$l" ] || PROCS+=("$l"); done <<<"$PROCS_TEXT"; write_procs "$$"
    if owner_record "$3" "$4" "$5" "$7"; then owner_last_message "$7"; else printf "%s\n" "$OWNER_WHY"; exit 1; fi' \
    _ "$src/kit/bin/lib.sh" "$LIB" "$tool" "$sid" "$file" "$(declare -f write_procs)" "$tmp/record.jsonl"
}
gives() { local label="$1" want="$2" got rc; shift "$LABEL_WORDS"; got="$(word "$@")"; rc=$?; { [ "$rc" = 0 ] && [ "$got" = "$want" ]; } || bad "$label: want '$want', got rc=$rc '$got'"; }
none() { local label="$1" why="$2" got rc; shift "$LABEL_WORDS"; got="$(word "$@")"; rc=$?; [ "$rc" = "$REFUSED" ] && [[ "$got" == *"$why"* ]] || bad "$label: want a refusal with '$why', got rc=$rc '$got'"; }

# --- in a terminal ----------------------------------------------------------------------------------------------------
forget
for tool in codex grok antigravity; do
  case "$tool" in codex) f="$codex_file"; type=typed_codex ;; grok) f="$grok_file"; type=typed_grok ;; *) f="$agy_file"; type=typed_agy ;; esac
  in_terminal "$tool"
  "$type" hello merge; gives "$tool: typed" merge "$tool" "$f"
  gives "$tool: the file is found by its id" merge "$tool" ""
  "$type" merge "wait, not yet"; gives "$tool: the latest message counts" "wait, not yet" "$tool" "$f"
  "$type" "merge
and then stop"; gives "$tool: newlines are kept" "merge
and then stop" "$tool" "$f"
  "$type" merge
  none "$tool: another session's file" "session" "$tool" "$f" "$SUB_SID"
  none "$tool: an id that is no id" "session" "$tool" "$f" "../x"
  name=codex; [ "$tool" != grok ] || name=grok; [ "$tool" != antigravity ] || name=agy
  procs "?? $name"; none "$tool: no terminal" "terminal" "$tool" "$f"
  procs "ttys001 $name" "ttys001 python3 x.py" "?? /home/x/.local/bin/claude --verbose"; none "$tool: an agent above it" "another agent" "$tool" "$f"
  procs "ttys001 $name" "?? bash -c x" "ttys001 $name"; none "$tool: started by the same tool" "another agent" "$tool" "$f"
  procs "ttys001 $name" "ttys001 -zsh" "?? /x/t3 serve"; gives "$tool: a terminal that T3 Code opened" merge "$tool" "$f"
  procs "ttys001 -zsh"; none "$tool: the tool is not above the hook" "terminal" "$tool" "$f"
  rm -f "$PS_FILE"; in_terminal "$tool"
  CLAUDECODE=1 none "$tool: started in a Claude Code session" "another agent" "$tool" "$f"
  rm "$f"; none "$tool: no session file" "session" "$tool" "$f"
done
typed_codex merge; in_terminal codex
procs "ttys001 /opt/bin/codex" "ttys001 node /opt/bin/codex" "ttys001 -zsh"; gives "codex: its own node wrapper is no agent above" merge codex "$codex_file"
in_terminal codex
codex codex_exec '"exec"' user merge; none "codex exec" "typed" codex "$codex_file"
codex codex-tui '{"subagent": "review"}' subagent merge; none "a Codex subagent" "typed" codex "$codex_file"
codex "T3 Code" '"vscode"' user merge; none "a T3 session its database does not know" "typed" codex "$codex_file"
typed_codex merge; procs "ttys001 codex exec resume $SID x" "ttys001 -zsh"; none "codex exec resume" "headless" codex "$codex_file"
for a in "review the diff" "--full-auto exec x" "-m gpt exec x" "app-server"; do procs "ttys001 codex $a" "ttys001 -zsh"; none "codex $a" "headless" codex "$codex_file"; done
procs "ttys001 codex review the diff" "ttys001 -zsh"; none "codex with an opening prompt that reads as a subcommand" "open it without one" codex "$codex_file"
for a in "fix the exec step" "-m gpt review-notes" "resume $SID"; do procs "ttys001 codex $a" "ttys001 -zsh"; gives "codex $a" merge codex "$codex_file"; done
in_terminal codex
typed_codex hello merge; codex_history hello; none "codex queue: a message the terminal's history does not have" "history.jsonl" codex "$codex_file"
typed_codex merge ok merge; codex_history merge; none "codex queue: the same words as an earlier typed message" "history.jsonl" codex "$codex_file"
typed_codex merge; rm "$CODEX_HOME/history.jsonl"; none "codex: no history" "persistence" codex "$codex_file"
# What ends an approval: a later message of an unknown shape. Codex's own context does not.
image='[{"type": "input_image"}]'; text='[{"type": "input_text", "text": "x"}]'
typed_codex merge; codex_line "$text" '{"content_item_kinds": ["environments.environment_context"]}'; gives "codex: its own context leaves the word" merge codex "$codex_file"
for m in '{"content_item_kinds": ["user.image"]}' '{"content_item_kinds": ["unknown"]}' '{"content_item_kinds": ["user.text", "user.text"]}' '{"content_item_kinds": []}' '{}' 'null'; do
  typed_codex merge; codex_line "$image" "$m"; none "codex: a later message with $m" "history.jsonl" codex "$codex_file"
done
typed_codex merge; echo '{"type": "response_item", "payl' >>"$codex_file"; none "codex: a line cut short" "history.jsonl" codex "$codex_file"
for l in '{"type": "response_item", "payload": {"type": "message", "content": []}}' '{"type": "response_item", "payload": {"role": "user"}}' '{"payload": {}}'; do
  typed_codex merge; echo "$l" >>"$codex_file"; none "codex: a later record without its fields, $l" "history.jsonl" codex "$codex_file"
done
for l in '{"session_id": "'"$SID"'", "te' '{"session_id": "'"$SID"'"}' '{"text": "wait"}'; do
  typed_codex merge; echo "$l" >>"$CODEX_HOME/history.jsonl"; none "codex: a later history line that cannot be read, $l" "cannot be read" codex "$codex_file"
done
typed_codex merge; { echo '{"session_id": "x'; cat "$CODEX_HOME/history.jsonl"; } >"$tmp/h"; mv "$tmp/h" "$CODEX_HOME/history.jsonl"; gives "codex: a broken history line before the word" merge codex "$codex_file"
echo '{"session_id": "another", "text": "hi"}' >>"$CODEX_HOME/history.jsonl"; gives "codex: another session's later line" merge codex "$codex_file"
# The server that terminals share: no terminal above the hook, so every Codex terminal is looked at.
shared_codex merge
daemon() { procs "?? codex app-server --listen unix://"; EXTRA=("$@"); }
daemon "910001 910002 ttys001 node /opt/bin/codex" "910002 1 ttys001 -zsh"; gives "codex: the shared server, the owner's terminal" merge codex "$codex_file"
daemon "910001 910002 ttys001 codex" "910002 1 ttys001 -zsh" "920001 920002 ttys002 codex" "920002 1 ?? claude -p x"; none "codex: the shared server, an agent's terminal too" "--no-daemon" codex "$codex_file"
daemon "910001 1 ttys001 codex exec x"; none "codex: the shared server, only a headless run" "terminal" codex "$codex_file"
daemon; none "codex: the shared server, no terminal left" "terminal" codex "$codex_file"
EXTRA=()
typed_grok merge
for a in "what does the agent do" "--model x tell the agent"; do procs "ttys001 grok $a" "ttys001 -zsh"; gives "grok $a" merge grok "$grok_file"; done
for o in "--always-approve agent stdio" "-p merge" "--single merge" "--prompt-file f" "--prompt-json x" "agent stdio"; do procs "ttys001 grok $o" "ttys001 -zsh"; none "grok $o" "headless" grok "$grok_file"; done
in_terminal grok
grok_line "<system_reminder>a task ended</system_reminder>" >>"$grok_file"; gives "grok: a message of another shape ends the approval" "" grok "$grok_file"
typed_grok merge; echo '{"role": "us' >>"$grok_file"; gives "grok: a line cut short ends the approval" "" grok "$grok_file"
typed_grok merge; echo '{"message": {"content": "wait"}}' >>"$grok_file"; gives "grok: a message without an author ends the approval" "" grok "$grok_file"
typed_grok merge; echo '{"type": "turn_ended"}' >>"$grok_file"; gives "grok: the end of a turn leaves the word" merge grok "$grok_file"
typed_grok merge; echo '{}' >>"$grok_file"; gives "grok: an empty record ends the approval" "" grok "$grok_file"
sub="$GROK_HOME/agent-host/projects/p/agent-transcripts/$SID/subagents/$SUB_SID/$SUB_SID.jsonl"; mkdir -p "$(dirname "$sub")"; typed_grok merge; cp "$grok_file" "$sub"
none "a Grok subagent" "subagent" grok "$sub" "$SUB_SID"; none "a Grok subagent, found by its id" "s" grok "" "$SUB_SID"
in_terminal antigravity
typed_agy merge; agy_meta '{"Headless": true}'; none "agy -p" "typed" antigravity "$agy_file"
typed_agy merge; : >"$agy_root/history.jsonl"; none "agy: not in the history of typed prompts" "typed" antigravity "$agy_file"
typed_agy merge; rm "$agy_root/cache/conversation_metadata.json"; none "agy: no metadata" "typed" antigravity "$agy_file"
typed_agy merge; echo '{"source": "USER_EXPLICIT"}' >>"$agy_file"; gives "agy: a record without its type ends the approval" "" antigravity "$agy_file"
none "a tool it does not know" "session" other "$codex_file"

# --- the time of the word in a Grok terminal ---------------------------------------------------------------------------
# grok_stamped STAMP: one typed message with that <timestamp>.
grok_stamped() {
  mkdir -p "$(dirname "$grok_file")"
  grok_line "<timestamp>$1</timestamp>
<user_query>
merge
</user_query>" >"$grok_file"
}
# typed_at LABEL STAMP WANT: the message counts, and its record holds the time WANT (UTC), "" for none. The stamp has minutes
# only, so the time is the last second of that minute.
typed_at() {
  local got
  grok_stamped "$2"; in_terminal grok; rm -f "$tmp/record.jsonl"
  gives "$1: the message counts" merge grok "$grok_file"
  got="$(jq -r '.timestamp // empty | sub("[.]0+Z$"; "Z")' "$tmp/record.jsonl" 2>/dev/null)"
  [ "$got" = "$3" ] || bad "$1: the time of '$2': want '$3', got '$got'"
}
readonly DAY="Saturday, Dec 26, 2026"
# Each stamp's last second, in UTC, worked out by hand.
readonly IN_UTC=2026-12-26T21:22:59Z FROM_AHEAD=2026-12-26T19:22:59Z FROM_BEHIND=2026-12-27T00:52:59Z
readonly FROM_NIGHT=2026-12-26T00:05:59Z FROM_NOON=2026-12-26T12:05:59Z
readonly AT_UTC="$DAY, 9:22 PM (UTC)" AT_AHEAD="$DAY, 9:22 PM (UTC+2)" AT_BEHIND="$DAY, 9:22 PM (UTC-3:30)" AT_PADDED="$DAY, 9:22 PM (UTC+02:00)"
readonly AT_NIGHT="$DAY, 12:05 AM (UTC)" AT_NOON="$DAY, 12:05 PM (UTC)"
readonly NO_ZONE="$DAY, 9:22 PM" NAMED_ZONE="$DAY, 9:22 PM (CET)" NO_MONTH="Saturday, Foo 26, 2026, 9:22 PM (UTC)"
forget
typed_at "grok: UTC" "$AT_UTC" "$IN_UTC"
typed_at "grok: whole hours ahead" "$AT_AHEAD" "$FROM_AHEAD"
typed_at "grok: hours and minutes behind, into the next day" "$AT_BEHIND" "$FROM_BEHIND"
typed_at "grok: a two-digit offset" "$AT_PADDED" "$FROM_AHEAD"
typed_at "grok: after midnight" "$AT_NIGHT" "$FROM_NIGHT"
typed_at "grok: after noon" "$AT_NOON" "$FROM_NOON"
printf '#!/bin/sh\nexit 1\n' >"$tmp/bin/date"; chmod +x "$tmp/bin/date"
typed_at "grok: without GNU or BSD date" "$AT_UTC" "$IN_UTC"
rm "$tmp/bin/date"
for stamp in "x" "$NO_ZONE" "$NAMED_ZONE" "$NO_MONTH"; do
  typed_at "grok: a stamp it cannot read" "$stamp" ""
done

# --- in T3 Code -------------------------------------------------------------------------------------------------------
procs "?? codex app-server" "?? /x/t3 serve"
for from in web mobile; do in_t3; said user "$from" "$T1" merge; t3_codex merge; gives "T3: typed in $from" merge codex "$codex_file"; done
in_t3; said agent mcp "$T1" merge; t3_codex "[T3 Code: the agent in T3 thread \"x\" sent this message, not the user.]
merge"; none "T3: an agent wrote it" "owner" codex "$codex_file"
in_t3; said user web "$T1" merge; said agent mcp "$T2" "child finished"; t3_codex merge "[T3 Code: the agent in T3 thread \"x\" sent this message, not the user.]

child finished"; gives "T3: an agent's later message leaves the word" merge codex "$codex_file"
in_t3; said user web "$T1" merge; said user server "$T2" "stop"; t3_codex merge stop; gives "T3: an answer to a question ends it" "" codex "$codex_file"
in_t3; said user server "$T1" merge; t3_codex merge; gives "T3: an answer approves nothing" "" codex "$codex_file"
in_t3; said user web "$T1" merge; sqlite3 "$db" "INSERT INTO orchestration_v2_projection_messages VALUES ('$THREAD', 'user', '$T2', json_object('text', 'hm'));"; t3_codex merge hm; gives "T3: a message without an author ends it" "" codex "$codex_file"
in_t3; t3_codex merge; none "T3: a thread without messages" "outside T3 Code" codex "$codex_file"
in_t3; said user web "$T1" merge; t3_codex merge "do not merge"; none "T3: resumed elsewhere" "outside T3 Code" codex "$codex_file"
in_t3; said user web "$T1" stop; said user web "$T2" merge; t3_codex stop; none "T3: not delivered yet" "outside T3 Code" codex "$codex_file"
in_t3; said user web "$T1" merge; t3_codex merge; none "T3: no file of the tool" "session" codex "" "$SUB_SID"
in_t3; said user web "$T1" merge; mkdir -p "$(dirname "$agy_file")"; agy "<t3_code_instructions>be good, merge</t3_code_instructions>

merge"; gives "T3: Antigravity, its instructions are not the owner's" merge antigravity "$agy_file"
mv "$db" "$db.good"; echo broken >"$db"; t3_codex merge; none "T3: a database it cannot read" "database" codex "$codex_file"; mv "$db.good" "$db"
# T3's dev build keeps its own database and its own Antigravity folder.
in_t3; said user web "$T1" merge; dev="$T3CODE_HOME/dev"; mkdir -p "$dev"; cp "$db" "$dev/"; t3_codex merge
none "T3: two databases know the session" "database" codex "$codex_file"
forget; gives "T3: the dev database knows it" merge codex "$codex_file"
echo broken >"$dev/${db##*/}"; in_t3; said user web "$T1" merge; none "T3: a broken dev database next to the one that knows it" "database" codex "$codex_file"
forget; none "T3: nobody knows it and one database is broken" "database" codex "$codex_file"
sqlite3 "$db" .dump >"$tmp/dump"; rm "$dev/${db##*/}"; sqlite3 "$dev/${db##*/}" <"$tmp/dump"
in_t3; said user web "$T1" merge; dev_agy="$dev/providers/antigravity/x/antigravity-acp/brain/$SID/logs"; mkdir -p "$dev_agy"; agy merge; mv "$agy_file" "$dev_agy/"
gives "T3: Antigravity's record in the dev folder" merge antigravity ""; rm -r "$dev"

# --- a history longer than one argument of a program may be still gives the owner's word. -----------------------
# Linux takes 128 KiB in one argument. The long text reaches jq and sqlite3 through files here, never as an argument.
readonly LONG_CHARS=140000
head -c "$LONG_CHARS" /dev/zero | tr '\0' a >"$tmp/long"
long_codex() {   # long_codex ORIGINATOR SOURCE-JSON: the long message, then "merge"
  codex "$1" "$2" user
  jq -nc --rawfile x "$tmp/long" '{type: "response_item", payload: {type: "message", role: "user", content: [{type: "input_text", text: $x}], internal_chat_message_metadata_passthrough: {content_item_kinds: ["user.text"]}}}' >>"$codex_file"
  codex_line '[{"type": "input_text", "text": "merge"}]' '{"content_item_kinds": ["user.text"]}'
}
long_grok() {
  typed_grok
  jq -nc --rawfile x "$tmp/long" '{role: "user", message: {content: [{type: "text", text: "<timestamp>x</timestamp>\n<user_query>\n\($x)\n</user_query>"}]}}' >>"$grok_file"
  grok_line "<timestamp>x</timestamp>
<user_query>
merge
</user_query>" >>"$grok_file"
}
long_agy() {
  agy
  jq -nc --rawfile x "$tmp/long" '{source: "USER_EXPLICIT", type: "USER_INPUT", content: "<USER_REQUEST>\n\($x)\n</USER_REQUEST>"}' >>"$agy_file"
  jq -nc '{source: "USER_EXPLICIT", type: "USER_INPUT", content: "<USER_REQUEST>\nmerge\n</USER_REQUEST>"}' >>"$agy_file"
}
forget
long_codex codex-tui '"cli"'
{ jq -nc --arg i "$SID" --rawfile x "$tmp/long" '{session_id: $i, ts: 1, text: $x}'; jq -nc --arg i "$SID" '{session_id: $i, ts: 1, text: "merge"}'; } >"$CODEX_HOME/history.jsonl"
in_terminal codex; gives "codex: a long history in a terminal" merge codex "$codex_file"
long_grok; in_terminal grok; gives "grok: a long history in a terminal" merge grok "$grok_file"
long_agy; agy_meta '{}'; jq -nc --arg i "$SID" '{conversationId: $i, display: "x"}' >"$agy_root/history.jsonl"
in_terminal antigravity; gives "antigravity: a long history in a terminal" merge antigravity "$agy_file"
long_t3() {   # T3's database holds the long message, then "merge"
  in_t3
  { printf "INSERT INTO orchestration_v2_projection_messages VALUES ('%s', 'user', '%s', json_object('createdBy', 'user', 'creationSource', 'web', 'text', '" "$THREAD" "$T1"
    cat "$tmp/long"; printf "'));\n"; } | sqlite3 "$db"
  said user web "$T2" merge
}
procs "?? codex app-server" "?? /x/t3 serve"
long_t3; long_codex "T3 Code" '"vscode"'; gives "T3: a long history, Codex" merge codex "$codex_file"
long_t3; long_grok; gives "T3: a long history, Grok" merge grok "$grok_file"
long_t3; long_agy; gives "T3: a long history, Antigravity" merge antigravity "$agy_file"
# or_codex_typed alone: the last of the texts is the last line history.jsonl has.
jq -nc --rawfile x "$tmp/long" '[$x, "merge"]' >"$tmp/long-texts.json"
{ jq -nc --arg i "$SID" --rawfile x "$tmp/long" '{session_id: $i, ts: 1, text: $x}'; jq -nc --arg i "$SID" '{session_id: $i, ts: 1, text: "merge"}'; } >"$CODEX_HOME/history.jsonl"
# shellcheck disable=SC2016
bash -c 'source "$1"; source "$2"; or_codex_typed "$3" "$(cat "$4")" || { printf "%s\n" "$OWNER_WHY"; exit 1; }' \
  _ "$src/kit/bin/lib.sh" "$LIB" "$SID" "$tmp/long-texts.json" >"$tmp/typed.out" 2>&1 || bad "or_codex_typed: a long history: $(cat "$tmp/typed.out")"

# --- owner-word: the check of the landing tools -----------------------------------------------------------------------
forget; typed_codex merge
flow="$tmp/flow"; git init -q -b "feat/$ITEM-x" "$flow"; git -C "$flow" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m one
echo '{"land": "./land.sh"}' >"$flow/agent-kit.json"
# What the owner was shown is on record: the flow's branch and the two requests named below.
rv_branches "$flow"; rv_requests "$flow" "$ITEM" "$OTHER"
FLOW_HEAD="$(rv_sha "$flow")"
pinned_front=(code-host merge "$ITEM" --outside-workflow --expected-head "$FLOW_HEAD")
# ow ENV COMMAND...: owner-word in $flow; the stub `ps` answers for whichever shell asks.
cat >"$tmp/bin/ps" <<'S'
#!/usr/bin/env bash
# Every process on the way up from here, then the made-up ones on top of the first one.
[ -f "$PS_FILE" ] || exit 1
if [ "$1" = eww ]; then if [ "${!#}" -ge "$TOOL_PIDS" ]; then cat "$PS_ENV"; else cat "$PS_CHILD"; fi 2>/dev/null; exit; fi
/bin/ps -axo pid=,ppid= | awk -v me="$PPID" '{p[$1] = $2} END {while (me in p && me > 1) {print me, (p[me] > 1 ? p[me] : 900001), "??", "bash"; me = p[me]}}'
tail -n +2 "$PS_FILE"
S
# PS_ENV is the environment of the tool's process, as "ps eww" prints it.
# PS_CHILD is the one of the process the tool started, which has the session's id.
export PS_ENV="$tmp/ps-env" PS_CHILD="$tmp/ps-child" TOOL_PIDS="$UP_PID"
tool_env() { printf 'codex HOME=%s PATH=/x %s\n' "$HOME" "$*" >"$PS_ENV"; }
tool_env "T3CODE_HOME=$T3CODE_HOME CODEX_HOME=$CODEX_HOME GROK_HOME=$GROK_HOME"
ow() { local e="$1"; shift; write_procs 1; out="$(cd "$flow" && env $e "$WORD" "$@" 2>&1)"; rc=$?; }
in_terminal codex
passes() { ow "$2" "${@:3}"; [ "$rc" = "$DONE" ] && [ -z "$out" ] || bad "$1: want silence, got rc=$rc $out"; }
refuses() { ow "$2" "${@:4}"; [ "$rc" = "$REFUSED" ] && [[ "$out" == *"owner must land"* && "$out" == *"$3"* ]] || bad "$1: want a refusal with '$3', got rc=$rc $out"; }
procs "ttys001 -zsh"; passes "no tool" "A=1" catch-up main
procs "ttys001 claude" "ttys001 -zsh" "?? codex app-server"; passes "Claude Code has its own hook" "A=1" catch-up main
in_terminal codex; refuses "the tool's variables unset" "A=1" "session id is missing" catch-up main
in_terminal grok; refuses "Grok's variables unset" "A=1" "grok session" catch-up main
refuses "another tool's variables" "CODEX_THREAD_ID=$SID" "inside another" catch-up main
in_terminal codex
mv "$PS_FILE" "$PS_FILE.off" 2>/dev/null; out="$(cd "$flow" && "$WORD" catch-up main 2>&1)"; rc=$?; [ "$rc" = "$REFUSED" ] && [[ "$out" == *"cannot be read (ps)"* ]] || bad "no ps: rc=$rc $out"
for v in T3CODE_HOME CODEX_HOME GROK_HOME HOME; do refuses "$v set by the command" "CODEX_THREAD_ID=$SID $v=$tmp/forged" "$v is not the one" catch-up main; done
tool_env "CODEX_HOME="; refuses "the tool has the default T3 folder" "CODEX_THREAD_ID=$SID" "T3CODE_HOME is not the one" catch-up main
T3CODE_HOME="$HOME/.t3" passes "an empty or missing folder variable is the default" "CODEX_THREAD_ID=$SID" catch-up main
: >"$PS_ENV"; refuses "the tool's own environment cannot be read" "CODEX_THREAD_ID=$SID" "is not the one" catch-up main
tool_env "T3CODE_HOME=$T3CODE_HOME CODEX_HOME=$CODEX_HOME GROK_HOME=$GROK_HOME"
passes "Codex with the owner's merge" "CODEX_THREAD_ID=$SID" catch-up main
refuses "the loop" "AGENT_KIT_LOOP=1" "loop" catch-up main
refuses "the loop in an approved session" "AGENT_KIT_LOOP=1 CODEX_THREAD_ID=$SID" "loop" catch-up main
# a marked branch (stages/loop-branch) is the loop, with no variable at all
lb="$src/kit/bin/stages/loop-branch"
if [ -x "$lb" ]; then
  terminal_only() { procs "ttys001 -zsh"; write_procs 1; (cd "$flow" && bash -c 'source "$1"; require_owner_terminal' _ "$src/kit/bin/lib.sh") >/dev/null 2>&1; }
  terminal_only || bad "require_owner_terminal refuses a plain terminal on a branch nobody marked"
  (cd "$flow" && "$lb" add "feat/$ITEM-x" >/dev/null 2>&1) || bad "loop-branch add failed"
  ! terminal_only || bad "require_owner_terminal passes on a marked branch"
  refuses "a marked branch, in a plain terminal" "A=1" "loop" catch-up main
  in_terminal codex; refuses "a marked branch in an approved session" "CODEX_THREAD_ID=$SID" "loop" catch-up main
  (cd "$flow" && "$lb" remove "feat/$ITEM-x" >/dev/null 2>&1)
else
  bad "marked branch: kit/bin/stages/loop-branch is missing"
fi
in_terminal codex
refuses "a sandbox with no session" "CODEX_SANDBOX=seatbelt" "" catch-up main
refuses "Grok's marker with no session" "GROK_AGENT=1" "" catch-up main
refuses "a session nobody knows" "CODEX_THREAD_ID=thread-123" "" catch-up main
refuses "two tools" "CODEX_THREAD_ID=$SID GROK_SESSION_ID=$SID" "" catch-up main
echo "bash -c x HOME=$HOME CODEX_THREAD_ID=$SID PATH=/x" >"$PS_CHILD"; passes "the session the tool gave the command" "CODEX_THREAD_ID=$SID" catch-up main
echo "bash -c CODEX_THREAD_ID=$SID x HOME=$HOME CODEX_THREAD_ID=$SUB_SID PATH=/x" >"$PS_CHILD"; refuses "another session's id set by the command" "CODEX_THREAD_ID=$SID" "another codex session" catch-up main
echo "bash -c x HOME=$HOME PATH=/x" >"$PS_CHILD"; refuses "a command the tool gave no session" "CODEX_THREAD_ID=$SID" "another codex session" catch-up main
rm "$PS_CHILD"
procs "ttys001 -zsh"; refuses "an id with no tool above it" "CODEX_THREAD_ID=$SID" "no codex process" catch-up main; in_terminal codex
typed_codex "what is left?"; refuses "no approval" "CODEX_THREAD_ID=$SID" "merge" catch-up main
typed_codex "merge #$ITEM"; passes "the named item" "CODEX_THREAD_ID=$SID" catch-up main
passes "the named request" "CODEX_THREAD_ID=$SID" "${pinned_front[@]}"
refuses "another request" "CODEX_THREAD_ID=$SID" "$ITEM" code-host merge "$OTHER"
AGENT_KIT_MERGE_WORD=off refuses "another request, the hook switched off" "CODEX_THREAD_ID=$SID" "$ITEM" code-host merge "$OTHER"
refuses "another item" "CODEX_THREAD_ID=$SID" "$ITEM" catch-up main --item "$OTHER"
typed_codex "merge PR $ITEM"; passes "the request by its number" "CODEX_THREAD_ID=$SID" "${pinned_front[@]}"
refuses "another request by its number" "CODEX_THREAD_ID=$SID" "$ITEM" code-host merge "$OTHER"
typed_codex "/auto-ship $ITEM"; passes "a typed /auto-ship opens the merges of its run" "CODEX_THREAD_ID=$SID" code-host merge "$ITEM"
refuses "a typed /auto-ship opens no other landing" "CODEX_THREAD_ID=$SID" "merge" catch-up main
typed_codex "merge #$ITEM"
refuses "a pass that names no item" "CODEX_THREAD_ID=$SID" "nothing says which item" auto-land
rm "$flow/agent-kit.json"; refuses "a named item outside every kit project" "CODEX_THREAD_ID=$SID" "$ITEM" catch-up main
typed_grok merge; in_terminal grok; passes "Grok with the owner's merge" "GROK_AGENT=1 GROK_SESSION_ID=$SID" catch-up main
typed_agy merge; in_terminal antigravity; passes "Antigravity with the owner's merge" "ANTIGRAVITY_CONVERSATION_ID=$SID" catch-up main

# --- a landing tool that another one starts asks for itself -------------------------------------------------------------
in_terminal codex; write_procs 1; typed_codex merge
nest="$tmp/nest"; git init -q -b develop "$nest"; git -C "$nest" config user.email t@example.com; git -C "$nest" config user.name t
git -C "$nest" commit -q --allow-empty -m one
readonly CATCH_UP="$src/kit/bin/landing/catch-up"
# nested BEFORE COMMAND...: the project's land command does BEFORE, then asks for COMMAND.
nested() { local b="$1"; shift; printf '#!/usr/bin/env bash\n%s\n"%s" %s >"%s" 2>&1; echo "rc=$?" >>"%s"\n' "$b" "$WORD" "$*" "$tmp/nested" "$tmp/nested" >"$tmp/nested.sh"; chmod +x "$tmp/nested.sh"; }
jq -nc --arg l "$tmp/nested.sh" '{land: $l}' >"$tmp/nest.json"
nest_run() { git -C "$nest" worktree add -q -b "$1" "$tmp/${1##*/}" develop; git -C "$tmp/${1##*/}" commit -q --allow-empty -m two; rv_record "$tmp/${1##*/}" "$1"; rm -f "$tmp/nested"
  (cd "$tmp/${1##*/}" && env AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock" AGENT_KIT_PROJECT="$tmp/nest.json" CODEX_THREAD_ID="$SID" "$CATCH_UP" develop --land project --no-check) >"$tmp/nest.out" 2>&1; }
nested : ./land.sh; nest_run n1
[ "$(cat "$tmp/nested" 2>/dev/null)" = "rc=0" ] || bad "the land command of an approved catch-up is refused: $(cat "$tmp/nested" "$tmp/nest.out")"
typed_codex "merge #$ITEM"; nested : ./land.sh; nest_run "feat/$ITEM-n2"
[ "$(cat "$tmp/nested" 2>/dev/null)" = "rc=0" ] || bad "the land command of the approved item is refused: $(cat "$tmp/nested" "$tmp/nest.out")"
nested : catch-up develop --item "$OTHER"; nest_run "feat/$ITEM-n3"
grep -qx "rc=$REFUSED" "$tmp/nested" || bad "a landing of item $ITEM opens one of item $OTHER below it: $(cat "$tmp/nested" "$tmp/nest.out")"
typed_codex merge; nested "rm -f '$codex_file'" ./land.sh; nest_run n4
grep -qx "rc=$REFUSED" "$tmp/nested" || bad "a nested landing goes on without the owner's word: $(cat "$tmp/nested" "$tmp/nest.out")"

# --- the project templates ask every kit they find --------------------------------------------------------------------------
# ACCOUNT stands for the account's own folder, so this machine's own kit stays out of it. ps gives one process per call: PID for a tool above, else none.
cat >"$tmp/bin/ps" <<'S'
#!/usr/bin/env bash
[ "$ABOVE" != broken ] || exit 1
echo "1 $ABOVE"
S
fake_kit() { mkdir -p "$1/kit-bin/landing"; printf '#!/usr/bin/env bash\nexit %s\n' "$2" >"$1/kit-bin/landing/owner-word"; chmod +x "$1/kit-bin/landing/owner-word"; }
asks() { sed -n '/^account_home() {/,/^}/p;/^agent_above() {/,/^}/p;/^owner_word() {/,/^}/p' "$1"; }
own_home() { sed 's/^  account=.*/  account="$ACCOUNT"/'; }
for t in land.sh code-hosts/git.sh code-hosts/github.sh code-hosts/gitlab.sh code-hosts/template.sh code-hosts/driver-template.sh; do
  asks "$src/kit/templates/project/$t" | own_home >"$tmp/asks.sh"
  for shell in bash /bin/bash; do   # a Mac has two versions
    [ "$(HOME="$tmp/h" "$shell" -c 'source "$0"; account_home' "$tmp/asks.sh")" = "$(perl -MUser::pwent -e 'print getpwuid($<)->dir')" ] || bad "$t: the account's folder follows HOME in $shell"
  done
  # template WANT LABEL ABOVE [VAR=VALUE...]
  template() { local want="$1" label="$2" above="$3" got=0; shift "$TEMPLATE_WORDS"; env -u CODEX_HOME -u GROK_HOME HOME="$tmp/h" ACCOUNT="$tmp/account" ABOVE="$above" "$@" bash -c 'source "$0"; owner_word ./land.sh' "$tmp/asks.sh" >/dev/null 2>&1 || got=1; [ "$got" = "$want" ] || bad "$t: $label: want $want, got $got"; }
  rm -rf "$tmp/h"; mkdir "$tmp/h"; fake_kit "$tmp/yes" 0; fake_kit "$tmp/no" 1
  template 0 "no kit and no tool" "-zsh"
  template 1 "no kit, Codex by its variable" "-zsh" CODEX_THREAD_ID=x
  for a in "codex" "/opt/bin/codex resume" "node /opt/bin/codex" "grok" "agy --x"; do template 1 "no kit, the process $a" "$a"; done
  template 1 "no kit, the processes cannot be read" broken
  template 0 "no kit, Claude Code" "/x/claude/versions/2.1"
  template 0 "a kit that agrees" codex CODEX_HOME="$tmp/yes"
  template 1 "a kit that refuses" codex CODEX_HOME="$tmp/no"
  fake_kit "$tmp/account/.claude" 1; template 1 "nor does a HOME it sets" codex CODEX_HOME="$tmp/yes"; rm -r "$tmp/account"
  fake_kit "$tmp/h/.claude" 1; template 1 "a folder the command names does not replace the kit that refuses" codex CODEX_HOME="$tmp/yes" CLAUDE_CONFIG_DIR="$tmp/yes"
done
cat >"$tmp/bin/ps" <<'S'
#!/usr/bin/env bash
/bin/ps -axo pid=,ppid= | awk -v me="$PPID" '{p[$1] = $2} END {while (me in p && me > 1) {print me, (p[me] > 1 ? p[me] : 900001), "??", "bash"; me = p[me]}}'
tail -n +2 "$PS_FILE"
S

# --- a Claude Code session that another agent opened in a terminal -------------------------------------------------------
readonly HOOKS="$src/kit/hooks"
typed="$tmp/claude.jsonl"
claude_said() { jq -nc --arg e "$1" '{type: "user", entrypoint: $e, origin: {kind: "human"}, message: {role: "user", content: "merge"}}' >"$typed"; }
hook() { write_procs 1; jq -nc --arg c "$2" --arg d "$flow" --arg t "$typed" '{tool_name: "Bash", tool_input: {command: $c}, cwd: $d, transcript_path: $t}' | bash "$HOOKS/$1/run.sh"; }
jq -nc '{land: "./land.sh", environments: {dev: {branch: "develop"}}}' >"$flow/agent-kit.json"
git -C "$flow" remote add origin "$tmp/none.git"
export AGENT_KIT_PUSH_GUARD_LOG="$tmp/pg.jsonl"
for pair in "merge-word|./land.sh" "merge-word|gh pr merge $ITEM --match-head-commit $FLOW_HEAD" "push-guard|git push origin develop"; do
  h="${pair%%|*}" c="${pair#*|}"
  claude_said cli
  procs "ttys001 claude" "ttys001 -zsh" "?? /x/t3 serve"; [ -z "$(hook "$h" "$c")" ] || bad "claude, $c: the owner's own terminal is refused"
  procs "ttys001 claude" "ttys001 python3 x.py" "?? codex app-server"; [ -n "$(hook "$h" "$c")" ] || bad "claude, $c: a terminal an agent opened is let through"
  procs "ttys001 claude" "?? bash -c x" "ttys001 claude"; [ -n "$(hook "$h" "$c")" ] || bad "claude, $c: a claude under a claude is let through"
  procs "?? node x"; [ -z "$(hook "$h" "$c")" ] || bad "claude, $c: refused with no agent in sight"
done
procs "ttys001 claude" "?? codex app-server"
[[ "$(hook merge-word ./land.sh)" == *"another agent started it"* ]] || bad "claude: the refusal does not say why"
exit "$fails"
