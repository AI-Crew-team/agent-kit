#!/usr/bin/env bash
# kit/bin/insights/skill-usage, tool-errors, repeats and check-history (shims over kit/bin/*.mjs, sharing kit/bin/insights/transcripts.mjs):
# read-only reports over <profile>/projects/*/*.jsonl and */subagents/*.jsonl.
# tests/fixtures/transcripts/ is a made-up profile: sessions sess-one (main + one subagent file), sess-two, sess-three. No real text.
source "$(dirname "$0")/../lib/lib.sh"
readonly SNIPPET_CHARS=600
readonly ALPHA_CALLS=2
readonly BETA_TYPED=2
readonly CLEAR_TYPED=2
readonly OLD_TIMESTAMP=202001010000
readonly NO_SUCH_FILE_ERRORS=3
readonly NO_SUCH_FILE_SESSIONS=2
readonly COSTLY_TOP=2
readonly TOKENS_SESS_ONE=100
readonly TOKENS_SESS_TWO=130
readonly TOKENS_UNCOUNTED_A=200
readonly TOKENS_UNCOUNTED_B=300
readonly AGED_BASH_ERRORS=2
readonly CD_SESSIONS=3
readonly CD_USES=4
readonly MASK_SESSIONS=3
readonly SCRIPT_HASH_LEN=10
readonly MIN_SCRIPT_HASHES=2
readonly MIN_SCRIPT_HASHES_ALL=3
readonly MIN_SESSIONS=2
readonly PASS_USES=2
readonly WEEK_NOV_USES=3
readonly WEEK_DEC_USES=5
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset CLAUDE_CONFIG_DIR
fx="$src/kit/bin/../../tests/fixtures/transcripts"; fx="$(cd "$fx" && pwd -P)"
profile="$fx/profile"; project="$fx/project"
bin="$src/kit/bin/insights"
token="tokAbCdEfGhIjKlMnOpQrStUvWxYzAbCd"

has()  { grep -qE -- "$2" <<<"$3" || { echo "  $1: no line matching /$2/ in: $(head -c "$SNIPPET_CHARS" <<<"$3")"; fails=$((fails+1)); }; }
hasnt() { ! grep -qE "kit/bin/[a-z-]+: No such file" <<<"$3" || { echo "  $1: command is missing"; fails=$((fails+1)); return; }
  ! grep -qE -- "$2" <<<"$3" || { echo "  $1: output has a line matching /$2/"; fails=$((fails+1)); }; }
count_lines() { grep -cE -- "$1" <<<"$2"; }
colp() { printf '(^|[[:space:]])%s' "$1"; }
colw() { printf '(^|[[:space:]])%s([[:space:]]|$)' "$1"; }

before="$(cd "$fx" && find . -type f | sort | xargs cat | cksum; cd "$fx" && find . | sort | cksum)"

# --- every command exists and has --help ------------------------------------------------------------------------
for c in skill-usage tool-errors repeats check-history; do
  [ -x "$bin/$c" ] || { echo "  $c: no executable kit/bin/$c"; fails=$((fails+1)); continue; }
  out="$("$bin/$c" --help 2>&1)"; rc=$?; check "$c --help" 0 "$rc"
  contains "$c --help names --since" "--since" "$out"
done
[ -f "$bin/transcripts.mjs" ] || { echo "  no kit/bin/insights/transcripts.mjs"; fails=$((fails+1)); }
for c in skill-usage tool-errors repeats check-history; do
  [ -f "$bin/$c.mjs" ] || { echo "  no kit/bin/$c.mjs behind the shim"; fails=$((fails+1)); }
done

# --- skill-usage -----------------------------------------------------------------------------------------------------
out="$("$bin/skill-usage" --profile "$profile" 2>&1)"; rc=$?; check "skill-usage" 0 "$rc"
# columns: skill, model calls, typed commands
has "alpha: $ALPHA_CALLS model calls (t-a1 twice across files, t-a2; the api-request line is skipped), 1 typed (uuid u1 three times)" "$(colp alpha)[[:space:]]+${ALPHA_CALLS}[[:space:]]+1([[:space:]]|$)" "$out"
has "beta: 0 model calls, $BETA_TYPED typed" "$(colp beta)[[:space:]]+0[[:space:]]+$BETA_TYPED([[:space:]]|$)" "$out"
has "gamma: used only in the subagent file" "$(colp gamma)[[:space:]]+1[[:space:]]+0([[:space:]]|$)" "$out"
has "plugin skill keeps its plugin:name form" "$(colp plug:helper)[[:space:]]+1[[:space:]]+0([[:space:]]|$)" "$out"
has "zero-use skill is listed" "$(colw unused)" "$out"
hasnt "zero-use skill: a <command-name> tag in assistant, system and non-string user lines does not count" "$(colw unused).*[1-9]" "$out"
[ "$(count_lines "$(colw alpha)" "$out")" = 1 ] || { echo "  alpha is listed $(count_lines "$(colw alpha)" "$out") times, expected once (it has uses, so not in the zero-use list)"; fails=$((fails+1)); }
has "other typed commands: /clear typed twice" "$(colp '/?clear')[[:space:]]+$CLEAR_TYPED([[:space:]]|$)" "$out"
has "other typed commands: /model typed once" "$(colp '/?model')[[:space:]]+1([[:space:]]|$)" "$out"
hasnt "a typed command that is an installed skill is not an 'other' command" "/alpha|/beta" "$out"
hasnt "project skill is unknown without --project" "projskill" "$out"
hasnt "no home path in the output" "/home/u|/Users/" "$out"
out="$("$bin/skill-usage" --profile "$profile" --project "$project" 2>&1)"; rc=$?; check "skill-usage --project" 0 "$rc"
has "--project adds the project's skill as zero-use" "$(colw projskill)" "$out"
has "--project keeps the profile counts" "$(colp alpha)[[:space:]]+${ALPHA_CALLS}[[:space:]]+1([[:space:]]|$)" "$out"
out="$(CLAUDE_CONFIG_DIR="$profile" "$bin/skill-usage" 2>&1)"; rc=$?; check "skill-usage with CLAUDE_CONFIG_DIR and no --profile" 0 "$rc"
has "profile defaults to CLAUDE_CONFIG_DIR" "$(colp alpha)[[:space:]]+${ALPHA_CALLS}[[:space:]]+1([[:space:]]|$)" "$out"

# --since skips files whose mtime is older than the date: age sess-two on a copy
cp -R "$profile" "$tmp/aged"
touch -t "$OLD_TIMESTAMP" "$tmp/aged/projects/-home-u-proj-b/sess-two.jsonl"
out="$("$bin/skill-usage" --profile "$tmp/aged" --since 2026-01-01 2>&1)"; rc=$?; check "skill-usage --since" 0 "$rc"
has "--since drops the old file: beta typed once, not twice" "$(colp beta)[[:space:]]+0[[:space:]]+1([[:space:]]|$)" "$out"
has "--since keeps newer files" "$(colp alpha)[[:space:]]+${ALPHA_CALLS}[[:space:]]+1([[:space:]]|$)" "$out"
out="$("$bin/skill-usage" --profile "$tmp/aged" 2>&1)"
has "without --since the old file counts" "$(colp beta)[[:space:]]+0[[:space:]]+$BETA_TYPED([[:space:]]|$)" "$out"
out="$("$bin/skill-usage" --profile "$profile" --since 2999-01-01 2>&1)"; rc=$?; check "skill-usage --since in the future" 0 "$rc"
hasnt "--since in the future: no uses" "$(colp alpha)[[:space:]]+${ALPHA_CALLS}[[:space:]]+1([[:space:]]|$)" "$out"
has "--since in the future: installed skills are still listed" "$(colw alpha)" "$out"

# --- tool-errors -----------------------------------------------------------------------------------------------------
out="$("$bin/tool-errors" --profile "$profile" 2>&1)"; rc=$?; check "tool-errors" 0 "$rc"
# columns: tool, count, sessions, ... one example project-folder/session-id
line="$(grep "No such file or directory" <<<"$out")"
has "Bash 'No such file' group: tool name" "Bash" "$line"
has "Bash 'No such file' group: $NO_SUCH_FILE_ERRORS errors (string and array content, is_error false skipped), $NO_SUCH_FILE_SESSIONS sessions" "$(colp "$NO_SUCH_FILE_ERRORS")[[:space:]]+$NO_SUCH_FILE_SESSIONS([[:space:]]|$)" "$line"
has "the example is project-folder/session-id" "-home-u-proj-[ab]/sess-(one|two)" "$out"
hasnt "no home path in the output" "/home/u/|/Users/" "$out"
has "error whose tool_use is unknown joins as 'unknown'" "unknown.*Request interrupted|Request interrupted.*unknown" "$out"
has "Edit error is its own group" "Edit.*String to replace not found|String to replace not found.*Edit" "$out"
[ "$(count_lines "No such file or directory" "$out")" = 1 ] || { echo "  'No such file or directory' is not exactly one group row (a non-error result must not count)"; fails=$((fails+1)); }
hasnt "a long token is masked" "$token" "$out"
has "a 24-character run is masked" "ref <masked> done" "$out"
has "a 23-character run is kept" "ref ABCDEFGHIJKLMNOPQRSTUVW done" "$out"
has "the token inside an error text is masked" "auth failed for <masked>" "$out"
out="$("$bin/tool-errors" --profile "$profile" --top 1 2>&1)"; rc=$?; check "tool-errors --top 1" 0 "$rc"
has "--top 1 keeps the biggest group" "No such file or directory" "$out"
hasnt "--top 1 drops the rest" "String to replace not found|Request interrupted" "$out"
# --costly: output tokens summed per session, deduplicated by message.id. sess-one: m1 (100) on two lines and in the subagent file; sess-two: m3 (130).
out="$("$bin/tool-errors" --profile "$profile" --costly "$COSTLY_TOP" 2>&1)"; rc=$?; check "tool-errors --costly $COSTLY_TOP" 0 "$rc"
has "--costly: sess-two has $TOKENS_SESS_TWO" "sess-two.*$(colw "$TOKENS_SESS_TWO")|$(colw "$TOKENS_SESS_TWO").*sess-two" "$out"
has "--costly: sess-one has $TOKENS_SESS_ONE (m1 counted once)" "sess-one.*$(colw "$TOKENS_SESS_ONE")|$(colw "$TOKENS_SESS_ONE").*sess-one" "$out"
hasnt "--costly: no double counting ($TOKENS_UNCOUNTED_A, $TOKENS_UNCOUNTED_B)" "$(colw "$TOKENS_UNCOUNTED_A")|$(colw "$TOKENS_UNCOUNTED_B")" "$out"
order="$(grep -nE "sess-(one|two).*$(colw "($TOKENS_SESS_ONE|$TOKENS_SESS_TWO)")|$(colw "($TOKENS_SESS_ONE|$TOKENS_SESS_TWO)").*sess-(one|two)" <<<"$out" | head -n "$COSTLY_TOP" | grep -oE 'sess-(one|two)' | tr '\n' ' ')"
[ "$order" = "sess-two sess-one " ] || { echo "  --costly: expected sess-two before sess-one, got: $order"; fails=$((fails+1)); }
out="$("$bin/tool-errors" --profile "$profile" --costly 1 2>&1)"
hasnt "--costly 1 lists one session only" "sess-one.*$(colw "$TOKENS_SESS_ONE")|$(colw "$TOKENS_SESS_ONE").*sess-one" "$out"
out="$("$bin/tool-errors" --profile "$tmp/aged" --since 2026-01-01 2>&1)"
line="$(grep "No such file or directory" <<<"$out")"
has "--since: Bash errors from the aged file are gone ($AGED_BASH_ERRORS errors, 1 session)" "$(colp "$AGED_BASH_ERRORS")[[:space:]]+1([[:space:]]|$)" "$line"

# --- repeats -----------------------------------------------------------------------------------------------------
out="$("$bin/repeats" --profile "$profile" 2>&1)"; rc=$?; check "repeats" 0 "$rc"
# columns: sessions, total, normalized command
has "cd X && and cd X; dropped; deduplicated by id across files: $CD_SESSIONS sessions, $CD_USES uses" "$(colp "$CD_SESSIONS")[[:space:]]+$CD_USES([[:space:]]+)git status[[:space:]]*\$" "$out"
hasnt "no cd left in any form" "(^|[[:space:]])cd " "$out"
has "absolute, ~ and /tmp paths become P" "$(colp "$MASK_SESSIONS")[[:space:]]+${MASK_SESSIONS}[[:space:]]+cat P[[:space:]]*\$" "$out"
has "numbers become N" "$(colp "$MASK_SESSIONS")[[:space:]]+${MASK_SESSIONS}[[:space:]]+sleep N[[:space:]]*\$" "$out"
has "quoted strings become \"S\"" "$(colp "$MASK_SESSIONS")[[:space:]]+${MASK_SESSIONS}[[:space:]]+echo \"S\"[[:space:]]*\$" "$out"
n="$(grep -oE "<script:[0-9a-f]{$SCRIPT_HASH_LEN}>" <<<"$out" | sort -u | wc -l | tr -d ' ')"
[ "$n" -ge "$MIN_SCRIPT_HASHES" ] || { echo "  default run: expected at least 2 distinct script hashes (a heredoc body and a python3 -c argument, each in 3 sessions), got $n"; fails=$((fails+1)); }
has "python3 -c argument is hashed and the hash survives number masking" "python[3N] -c .*<script:[0-9a-f]{$SCRIPT_HASH_LEN}>" "$out"
hasnt "no raw script body is printed" 'print\(|solo body' "$out"
hasnt "default --min-sessions 3 hides a command seen in 2 sessions" "ls -la" "$out"
hasnt "the token is masked" "$token" "$out"
has "export with a secret: masked" "export <masked>" "$out"
hasnt "rows are sorted, most sessions first: no row with fewer than 3 sessions at the default" "^[[:space:]]*[0-2][[:space:]]" "$out"
out="$("$bin/repeats" --profile "$profile" --min-sessions "$MIN_SESSIONS" 2>&1)"; rc=$?; check "repeats --min-sessions $MIN_SESSIONS" 0 "$rc"
has "--min-sessions $MIN_SESSIONS shows ls -la ($MIN_SESSIONS sessions, $MIN_SESSIONS uses)" "$(colp "$MIN_SESSIONS")[[:space:]]+${MIN_SESSIONS}[[:space:]]+ls -la[[:space:]]*\$" "$out"
out="$("$bin/repeats" --profile "$profile" --min-sessions 1 2>&1)"
n="$(grep -oE "<script:[0-9a-f]{$SCRIPT_HASH_LEN}>" <<<"$out" | sort -u | wc -l | tr -d ' ')"
[ "$n" -ge "$MIN_SCRIPT_HASHES_ALL" ] || { echo "  --min-sessions 1: expected at least 3 distinct script hashes (two heredocs, one -c), got $n"; fails=$((fails+1)); }
hasnt "--min-sessions 1: no raw script body is printed" 'print\(|solo body' "$out"
out="$("$bin/repeats" --profile "$profile" --ignore '^sleep' 2>&1)"; rc=$?; check "repeats --ignore" 0 "$rc"
hasnt "--ignore drops matching normalized commands" "sleep" "$out"
has "--ignore keeps the rest" "git status" "$out"
out="$("$bin/repeats" --profile "$profile" --since 2999-01-01 2>&1)"; rc=$?; check "repeats --since in the future" 0 "$rc"
hasnt "--since in the future: no rows" "git status" "$out"

# --- check-history ----------------------------------------------------------------------------------------------
out="$("$bin/check-history" --profile "$profile" 2>&1)"; rc=$?; check "check-history" 0 "$rc"
# rows: label, count. 8 check-commit calls; tc-2 is also in a subagent file, and git log's result says 'passed' but is not a check-commit call.
has "pass-recorded (passed before)" "$(colp pass-recorded)[[:space:]]+1([[:space:]]|$)" "$out"
has "pass (passed), deduplicated by tool-use id" "$(colp pass)[[:space:]]+$PASS_USES([[:space:]]|$)" "$out"
has "fail (the check failed)" "$(colp fail)[[:space:]]+1([[:space:]]|$)" "$out"
has "refused/head-mismatch (HEAD is)" "$(colp refused/head-mismatch)[[:space:]]+1([[:space:]]|$)" "$out"
has "refused/dirty-tree (not clean)" "$(colp refused/dirty-tree)[[:space:]]+1([[:space:]]|$)" "$out"
has "refused/no-check-key" "$(colp refused/no-check-key)[[:space:]]+1([[:space:]]|$)" "$out"
has "unknown" "$(colp unknown)[[:space:]]+1([[:space:]]|$)" "$out"
# weeks: 2026-11-25 is ISO week 48 (Monday 2026-11-23): 3 calls; 2026-12-02 is week 49 (Monday 2026-11-30): 5 calls
has "week of 2026-11-25 has $WEEK_NOV_USES" "(2026-W48|2026-11-23).*$(colw "$WEEK_NOV_USES")" "$out"
has "week of 2026-12-02 has $WEEK_DEC_USES" "(2026-W49|2026-11-30).*$(colw "$WEEK_DEC_USES")" "$out"
out="$("$bin/check-history" --profile "$profile" --since 2999-01-01 2>&1)"; rc=$?; check "check-history --since in the future" 0 "$rc"
hasnt "--since overrides the default and skips every file" "$(colp pass)[[:space:]]+[1-9]" "$out"
out="$("$bin/check-history" --profile "$tmp/aged" --since 2026-01-01 2>&1)"
has "--since: calls in the aged file are gone (pass 1)" "$(colp pass)[[:space:]]+1([[:space:]]|$)" "$out"
hasnt "--since: the aged file's refusals are gone" "$(colp refused/dirty-tree)[[:space:]]+1" "$out"

# --- nothing is written ------------------------------------------------------------------------------------------------
after="$(cd "$fx" && find . -type f | sort | xargs cat | cksum; cd "$fx" && find . | sort | cksum)"
[ "$before" = "$after" ] || { echo "  the fixture folder changed while the commands ran"; fails=$((fails+1)); }
[ -z "$(find "$HOME" -type f 2>/dev/null)" ] || { echo "  a command wrote a file under HOME"; fails=$((fails+1)); }

exit "$fails"
