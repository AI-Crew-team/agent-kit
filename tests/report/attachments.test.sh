#!/usr/bin/env bash
# /report-bug attachments: files the person picked, and the copy of the CURRENT session. Nothing else is read.
# Covers kit/bin/report/bug-report and kit/bin/report/session-text.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/helpers.sh"   # tests/report/helpers.sh
readonly EXIT_UNAVAILABLE=3
readonly SMALL_MAX_FILES=2
readonly SMALL_MAX_BYTES=100
readonly DEFAULT_MAX_FILES=5
readonly SESSION_MAX_BYTES=1048576
readonly BIG_MESSAGES=600
readonly BIG_MESSAGE_CHARS=4000
readonly PICKED_FILES=4
readonly TAKEN_SUFFIX=-2
readonly SIXTY_BYTES=60
readonly CUT_LINE_WITHIN=5
files="$tmp/files"; mkdir -p "$files"
key="ghp_""$(printf 'b%.0s' {1..36})"
att() { find "$draft/attachments" -type f -name "$1" 2>/dev/null | head -1; }
count_att() { find "$draft/attachments" -type f 2>/dev/null | wc -l | tr -d ' '; }

# --- several selected files: text is redacted, the rest waits for the person's look
printf 'token is %s\nplain line\n' "$key" >"$files/app.log"
printf 'PNG\0\1\2%s' "$key" >"$files/shot.png"
printf 'bad utf8 \xff\xfe here\n' >"$files/latin.txt"
printf 'second file\n' >"$files/my notes (1).txt"
new_draft
run attach "$ID" "$files/app.log"; check "attach text" 0 "$rc"
contains "attach prints the name" "app.log" "$out"; contains "attach counts redactions" "1" "$out"
f="$(att app.log)"; [ -n "$f" ] || bad "no prepared app.log"
lacks "text is redacted" "$key" "$(cat "$f" 2>/dev/null)"; contains "text keeps the rest" "plain line" "$(cat "$f" 2>/dev/null)"
contains "the original is untouched" "$key" "$(cat "$files/app.log")"
run attach "$ID" "$files/shot.png"; check "attach binary" 0 "$rc"
cmp -s "$files/shot.png" "$(att shot.png)" || bad "a binary file was changed"
run attach "$ID" "$files/latin.txt"; check "attach invalid UTF-8" 0 "$rc"
cmp -s "$files/latin.txt" "$(att latin.txt)" || bad "an invalid UTF-8 file was changed"
run attach "$ID" "$files/my notes (1).txt"; check "attach a name with spaces" 0 "$rc"
while IFS= read -r p; do
  grep -qE '^[A-Za-z0-9._-]+$' <<<"${p##*/}" || bad "unsafe attachment name: ${p##*/}"
done < <(find "$draft/attachments" -type f)

run preview "$ID"; check "preview with unacked manual files" 1 "$rc"; lacks "no confirm line yet" "confirm: " "$out"
run ack "$ID" shot.png; check "ack" 0 "$rc"
run preview "$ID"; check "preview with one file still unacked" 1 "$rc"
run ack "$ID" latin.txt; check "ack second" 0 "$rc"
run ack "$ID" nothing.bin; [ "$rc" -ne 0 ] || bad "ack of a missing name passed"
preview_of "$ID"
contains "preview says redacted" "redacted" "$out"; contains "preview says manual" "manual" "$out"
for n in app.log shot.png latin.txt; do contains "preview lists $n" "$n" "$out"; contains "preview has the sha of $n" "$(sha "$(att "$n")")" "$out"; done
[ "$(jq '.attachments | length' "$draft/payload.json")" = "$PICKED_FILES" ] || bad "payload does not hold the four selected files"
lacks "payload has no key in text files" "$key" "$(jq -r '.attachments[] | select(.name == "app.log") | .content_base64' "$draft/payload.json" | base64 -d)"

# --- a taken name, --name, detach
run attach "$ID" "$files/app.log"; check "attach a taken name" 0 "$rc"
[ "$(find "$draft/attachments" -type f -name "app*$TAKEN_SUFFIX*" | wc -l | tr -d ' ')" = 1 ] || bad "a taken name did not get $TAKEN_SUFFIX: $(ls "$draft/attachments")"
new_draft
run attach "$ID" "$files/app.log" --name "renamed.log"; check "--name" 0 "$rc"; [ -n "$(att renamed.log)" ] || bad "--name ignored"
for evil in "../../escape.txt" "a/b.txt" ".." "."; do
  run attach "$ID" "$files/app.log" --name "$evil"
  [ -z "$(find "$reports" "$HOME" -name escape.txt ! -path "*/attachments/*" 2>/dev/null)" ] || bad "--name $evil left the attachments folder"
  [ ! -e "$draft/attachments/a/b.txt" ] && [ -f "$draft/report.json" ] || bad "--name $evil made a path"
done
[ -z "$(find "$draft/attachments" -mindepth 1 ! -type f)" ] || bad "attachments/ holds something that is not a file"
run detach "$ID" renamed.log; check "detach" 0 "$rc"; [ -z "$(att renamed.log)" ] || bad "detach left the file"
preview_of "$ID"; lacks "detached file not previewed" "renamed.log" "$out"
run detach "$ID" ../report.json; [ "$rc" -ne 0 ] || bad "detach of a path passed"
[ -f "$draft/report.json" ] || bad "detach removed the report"

# --- no attachments
new_draft; preview_of "$ID"
[ "$(jq -c .attachments "$draft/payload.json")" = "[]" ] || bad "a draft with no choice has attachments"

# --- links, folders and missing files are refused
new_draft; mkdir -p "$files/dir"; ln -s "$files/app.log" "$files/link.log"; ln -s "$files/dir" "$files/dirlink"; mkfifo "$files/pipe"
for p in "$files/link.log" "$files/dir" "$files/dirlink" "$files/pipe" "$files/absent"; do
  run attach "$ID" "$p"; check "refused: ${p##*/}" 1 "$rc"
done
[ "$(count_att)" = 0 ] || bad "a refused file was copied"

# --- too many and too large, naming the limit
new_draft
for ((i = 1; i <= DEFAULT_MAX_FILES; i++)); do printf '%s\n' "$i" >"$files/n$i.txt"; run attach "$ID" "$files/n$i.txt"; check "file $i" 0 "$rc"; done
printf 'x\n' >"$files/extra.txt"
run attach "$ID" "$files/extra.txt"; check "one file too many" 1 "$rc"; contains "names the count limit" "$DEFAULT_MAX_FILES" "$out"
[ "$(count_att)" = "$DEFAULT_MAX_FILES" ] || bad "too many: the file was copied"
jq -n --argjson f "$SMALL_MAX_FILES" --argjson b "$SMALL_MAX_BYTES" '{max_files:$f, max_total_bytes:$b}' >"$tmp/limits.json"
export AGENT_KIT_REPORT_CONFIG="$tmp/limits.json"
new_draft
head -c "$SIXTY_BYTES" /dev/zero | tr '\0' 'y' >"$files/sixty.txt"; cp "$files/sixty.txt" "$files/sixty2.txt"
run attach "$ID" "$files/sixty.txt"; check "within the size" 0 "$rc"
run attach "$ID" "$files/sixty2.txt"; check "over the total size" 1 "$rc"; contains "names the size limit" "$SMALL_MAX_BYTES" "$out"
[ "$(count_att)" = 1 ] || bad "oversized: the file was copied"
printf 'a\n' >"$files/a.txt"; run attach "$ID" "$files/a.txt"; check "second small file" 0 "$rc"
run attach "$ID" "$files/extra.txt"; check "over the configured count" 1 "$rc"
unset AGENT_KIT_REPORT_CONFIG

# --- session: Claude Code, this session only
export CLAUDE_CONFIG_DIR="$tmp/claude"
sid=11111111-2222-3333-4444-555555555555
proj="$CLAUDE_CONFIG_DIR/projects/-work-app"; other="$CLAUDE_CONFIG_DIR/projects/-work-other"; mkdir -p "$proj" "$other"
line() { jq -cn --arg t "$1" --argjson c "$2" '{type:$t, message:{role:$t, content:$c}}'; }
{
  line user '"please fix the build"'
  line assistant '[{"type":"text","text":"I will look at it."},{"type":"tool_use","id":"t1","name":"Bash","input":{"command":"cat TOOL-INPUT-MARK"}}]'
  line user '[{"type":"tool_result","tool_use_id":"t1","content":"TOOL-RESULT-MARK"}]'
  line assistant "[{\"type\":\"text\",\"text\":\"Found the key $key in the config.\"}]"
  line user '[{"type":"text","text":"thanks, that was it"}]'
} >"$proj/$sid.jsonl"
line user '"OTHER-SESSION-MARK"' >"$proj/99999999-0000-0000-0000-000000000000.jsonl"
line user '"OTHER-PROJECT-MARK"' >"$other/88888888-0000-0000-0000-000000000000.jsonl"
chmod 000 "$proj/99999999-0000-0000-0000-000000000000.jsonl"
mkfifo "$other/77777777-0000-0000-0000-000000000000.jsonl"   # reading it would hang the run

status_is() {   # status_is LABEL true|false: session-status answers with that availability
  run session-status; check "$1: session-status" 0 "$rc"
  jq -e --argjson a "$2" '.available == $a and (keys | index("reason") != null and index("messages") != null and index("bytes") != null)' <<<"$out" >/dev/null ||
    bad "$1: want available $2, got: $out"
}
status_is "no session id" false
export CLAUDE_CODE_SESSION_ID="$sid"
status_is "claude" true
jq -e '.messages > 0 and .bytes > 0' <<<"$out" >/dev/null || bad "claude: no messages or bytes: $out"
lacks "status shows no other session" "OTHER" "$out"; lacks "status does not read others" "denied" "$out"
new_draft; run session "$ID"; check "session" 0 "$rc"; lacks "session does not read others" "denied" "$out"
s="$(cat "$(att session.md)" 2>/dev/null)"
for w in "please fix the build" "I will look at it." "Bash" "thanks, that was it" "[tool output left out]"; do contains "session keeps '$w'" "$w" "$s"; done
for w in TOOL-INPUT-MARK TOOL-RESULT-MARK OTHER-SESSION-MARK OTHER-PROJECT-MARK "$key"; do lacks "session drops $w" "$w" "$s"; done
a="${s%%please fix the build*}"; b="${s%%thanks, that was it*}"; [ "${#a}" -lt "${#b}" ] || bad "session is out of order"
preview_of "$ID"   # a redacted session copy needs no ack
[ "$(jq -r '[.attachments[].name] | join(",")' "$draft/payload.json")" = session.md ] || bad "session only: the payload holds something else"

unset CLAUDE_CODE_SESSION_ID; export CLAUDE_SESSION_ID="$sid"
status_is "CLAUDE_SESSION_ID" true
unset CLAUDE_SESSION_ID

# a session id is a name, never a pattern
for evil in '*' '../-work-app/*' '?*'; do export CLAUDE_CODE_SESSION_ID="$evil"; status_is "pattern '$evil'" false; done

# unavailable: no file, two files
export CLAUDE_CODE_SESSION_ID=00000000-aaaa-bbbb-cccc-000000000000
status_is "no file" false
new_draft; run session "$ID"; check "session without a file" "$EXIT_UNAVAILABLE" "$rc"; [ "$(count_att)" = 0 ] || bad "unavailable session attached something"
export CLAUDE_CODE_SESSION_ID="$sid"
mkdir -p "$CLAUDE_CONFIG_DIR/projects/-work-twin"; cp "$proj/$sid.jsonl" "$CLAUDE_CONFIG_DIR/projects/-work-twin/"
status_is "two matching files" false
new_draft; run session "$ID"; check "two matching files" "$EXIT_UNAVAILABLE" "$rc"; [ "$(count_att)" = 0 ] || bad "two files: something was attached"

# over 1 MB: the oldest part goes, with a line that says so
big=00000000-1111-2222-3333-444444444444
node -e 'const [n, size] = process.argv.slice(1).map(Number);
for (let i = 0; i < n; i += 1) console.log(JSON.stringify({type:"user",message:{role:"user",content:`MSG-${i}-END ` + "word ".repeat(size / "word ".length)}}));' \
  "$BIG_MESSAGES" "$BIG_MESSAGE_CHARS" >"$proj/$big.jsonl"
export CLAUDE_CODE_SESSION_ID="$big"
new_draft; run session "$ID"; check "big session" 0 "$rc"
f="$(att session.md)"
[ -n "$f" ] && [ "$(wc -c <"$f")" -le "$SESSION_MAX_BYTES" ] || bad "big session is over 1 MB"
grep -qF "MSG-$((BIG_MESSAGES - 1))-END" "$f" 2>/dev/null || bad "big session lost the newest message"
! grep -qF "MSG-0-END" "$f" 2>/dev/null || bad "big session kept the oldest message"
head -n "$CUT_LINE_WITHIN" "$f" 2>/dev/null | grep -qiE 'cut|left out|removed|omitted' || bad "big session does not say it was cut"
unset CLAUDE_CODE_SESSION_ID CLAUDE_CONFIG_DIR

# default config folder
mkdir -p "$HOME/.claude/projects/p"; cp "$proj/$sid.jsonl" "$HOME/.claude/projects/p/"
export CLAUDE_CODE_SESSION_ID="$sid"; status_is "default ~/.claude" true; unset CLAUDE_CODE_SESSION_ID

# --- session: Codex
export CODEX_HOME="$tmp/codex" CODEX_THREAD_ID=0199aaaa-bbbb-cccc-dddd-eeeeeeeeeeee
day="$CODEX_HOME/sessions/2026/12/28"; mkdir -p "$day"
item() { jq -cn --argjson p "$1" '{type:"response_item", payload:$p}'; }
{
  item '{"type":"message","role":"user","content":[{"type":"input_text","text":"codex question here"}]}'
  item '{"type":"function_call","name":"shell","arguments":"{\"command\":\"TOOL-INPUT-MARK\"}","call_id":"c1"}'
  item '{"type":"function_call_output","call_id":"c1","output":"TOOL-RESULT-MARK"}'
  item '{"type":"message","role":"assistant","content":[{"type":"output_text","text":"codex answer here"}]}'
} >"$day/rollout-2026-12-28T10-00-00-$CODEX_THREAD_ID.jsonl"
item '{"type":"message","role":"user","content":[{"type":"input_text","text":"OTHER-SESSION-MARK"}]}' >"$day/rollout-2026-12-28T09-00-00-0199ffff-0000-0000-0000-000000000000.jsonl"
status_is "codex" true
PROVIDER=codex
new_draft; run session "$ID"; check "codex session" 0 "$rc"
s="$(cat "$(att session.md)" 2>/dev/null)"
for w in "codex question here" "codex answer here" "shell" "[tool output left out]"; do contains "codex session keeps '$w'" "$w" "$s"; done
for w in TOOL-INPUT-MARK TOOL-RESULT-MARK OTHER-SESSION-MARK; do lacks "codex session drops $w" "$w" "$s"; done
unset CODEX_HOME CODEX_THREAD_ID PROVIDER

# --- other tools: no session, with the reason
export GROK_SESSION_ID=abc
status_is "grok" false
jq -e '.reason | length > 0' <<<"$out" >/dev/null || bad "no reason given: $out"

exit "$((fails > 0))"
