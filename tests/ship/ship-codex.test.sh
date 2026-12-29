#!/usr/bin/env bash
# `$auto-ship <plan path>` typed in Codex opens the plan's item only, and `$approve-ship` with the same plan opens nothing. The
# session file has the shape of a real one and `ps` is a stub, as in tests/delivery/owner-record.test.sh. All made up.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/kit/hooks/reviewed-fixture.sh"
readonly WORD="$src/kit/bin/landing/owner-word"
readonly SID=01a2b43a-70d5-7442-af77-fa0eaa556379 TYPED_TS=4000000000 REFUSED=1 ITEM=7 OTHER=8 ITEM_CR=27 OTHER_CR=31 BRANCH_CR=9 FIRST_TOOL_PID=900000
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" T3CODE_HOME="$tmp/t3" CODEX_HOME="$tmp/home/.codex"
unset CLAUDECODE CLAUDE_CODE_SESSION_ID AGENT_KIT_MERGE_WORD AGENT_KIT_PROJECT
export AGENT_KIT_MERGE_WORD_LOG="$tmp/mw.jsonl"
mkdir -p "$HOME" "$tmp/bin" "$T3CODE_HOME/userdata" "$CODEX_HOME/sessions/2026/12/26"
cat >"$tmp/bin/ps" <<'S'
#!/usr/bin/env bash
# Every process on the way up from here, then a Codex terminal on top of the first one.
if [ "$1" = eww ]; then if [ "${!#}" -ge "$TOOL_PIDS" ]; then cat "$PS_ENV"; else cat "$PS_CHILD"; fi 2>/dev/null; exit; fi
/bin/ps -axo pid=,ppid= | awk -v me="$PPID" '{p[$1] = $2} END {while (me in p && me > 1) {print me, (p[me] > 1 ? p[me] : 900001), "??", "bash"; me = p[me]}}'
printf '900001 900002 ttys001 codex\n900002 900003 ttys001 -zsh\n900003 1 ?? /sbin/launchd\n'
S
chmod +x "$tmp/bin/ps"; export PATH="$tmp/bin:$PATH" PS_FILE="$tmp/ps.txt" PS_ENV="$tmp/ps-env" PS_CHILD="$tmp/ps-child" TOOL_PIDS="$FIRST_TOOL_PID"
: >"$PS_FILE"
printf 'codex HOME=%s PATH=/x T3CODE_HOME=%s CODEX_HOME=%s\n' "$HOME" "$T3CODE_HOME" "$CODEX_HOME" >"$PS_ENV"

repo="$tmp/repo"; git init -q -b feat/typo "$repo"
git -C "$repo" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m one
git -C "$repo" remote add origin https://github.com/o/r.git
record() {
  mkdir -p "$(dirname "$repo/.git/agent-kit/requests/$1.json")"
  jq -nc --arg b "$1" --arg i "$2" --arg c "https://github.com/o/r/pull/$3" '{branch: $b, cr: $c} + (if $i == "" then {} else {item: $i} end)' >"$repo/.git/agent-kit/requests/$1.json"
}
record feat/typo "" "$BRANCH_CR"
record "feat/$OTHER-two" "$OTHER" "$OTHER_CR"
record "feat/$ITEM-one" "$ITEM" "$ITEM_CR"
rv_branches "$repo"; rv_requests "$repo" "$ITEM_CR" "$OTHER_CR" "$BRANCH_CR"
mkdir -p "$repo/private/ship"
printf '# Plan\n\nItem: %s\n' "$ITEM" >"$repo/private/ship/a plan.md"
touch -d '2026-01-01' "$repo/private/ship/a plan.md"

file="$CODEX_HOME/sessions/2026/12/26/rollout-2026-12-26T10-00-00-$SID.jsonl"
typed() {   # typed TEXT: a Codex terminal session whose one typed message is TEXT
  jq -nc --arg i "$SID" '{type: "session_meta", payload: {id: $i, originator: "codex-tui", source: "cli", thread_source: "user"}}' >"$file"
  jq -nc --arg x "$1" '{type: "response_item", payload: {type: "message", role: "user", content: [{type: "input_text", text: $x}], internal_chat_message_metadata_passthrough: {content_item_kinds: ["user.text"], content_item_metadata: [{provenance: {type: "user"}}]}}}' >>"$file"
  jq -nc --arg i "$SID" --arg x "$1" --argjson ts "$TYPED_TS" '{session_id: $i, ts: $ts, text: $x}' >"$CODEX_HOME/history.jsonl"
}
ow() { out="$(cd "$repo" && env "CODEX_THREAD_ID=$SID" "$WORD" code-host merge "$1" 2>&1)"; rc=$?; }
passes() { ow "$2"; [ "$rc" = 0 ] && [ -z "$out" ] || { echo "  $1: want silence, got rc=$rc $out"; fails=$((fails+1)); }; }
refuses() { ow "$2"; check "$1" "$REFUSED" "$rc"; }

typed "\$auto-ship $ITEM"; passes "control: a typed \$auto-ship with an id" "$ITEM_CR"
refuses "control: it opens no other item" "$OTHER_CR"
for text in "\$auto-ship private/ship/a plan.md" "\$auto-ship \"private/ship/a plan.md\"" "\$auto-ship '$repo/private/ship/a plan.md'"; do
  typed "$text"
  passes "$text: the plan's item" "$ITEM_CR"
  refuses "$text: another item" "$OTHER_CR"
done
typed "\$approve-ship private/ship/a plan.md"; refuses "\$approve-ship opens nothing" "$ITEM_CR"

exit "$fails"
