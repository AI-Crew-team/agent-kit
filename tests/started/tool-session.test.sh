#!/usr/bin/env bash
# kit/bin/stages/started --session picks the session id by the tool that runs the command, as `agent_word_time` in kit/bin/lib.sh
# does, not by a fixed order of variables: a tool started from another inherits that one's session variables, so with
# CODEX_THREAD_ID inherited two Claude Code sessions must not share an id (one would stop the other's server). When the tool
# cannot be told for sure and more than one id is set, it exits 2 and names `--item`. The hook's explicit id (AGENT_KIT_SESSION_ID)
# wins. The suites' own `ps` shows no agent; a made `ps` first on PATH shows `claude` or `codex` above the command, the way
# tests/delivery/reviewed-landing.test.sh makes the real tool detectable. The processes are `sleep 4242`, stopped here by PID.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/started/lib.sh"
readonly CLAUDE_ONE=claude-sess-one CLAUDE_TWO=claude-sess-two
readonly CODEX_INHERITED=codex-inherited-thread
readonly CODEX_ONE=codex-thread-one CODEX_TWO=codex-thread-two
readonly CLAUDE_STALE=claude-stale-id GROK_INHERITED=grok-inherited-id
readonly HOOK_ID=hook-explicit-id
readonly GRACE=1
readonly TOOL_CLAUDE=claude TOOL_CODEX=codex
readonly AGENT_PID=900001 SHELL_PID=900002

# The made `ps`: the real one, plus a listing in which the ancestors of the caller are followed by the agent named in AGENT_NAME.
mkdir -p "$tmp/agent-bin"
cat >"$tmp/agent-bin/ps" <<S
#!/usr/bin/env bash
case "\$1 \$2" in
  "-axo pid=,ppid=,tty=,args=")
    /bin/ps -axo pid=,ppid= | awk -v me="\$PPID" '{p[\$1] = \$2} END {while (me in p && me > 1) {print me, (p[me] > 1 ? p[me] : $AGENT_PID), "??", "bash"; me = p[me]}}'
    echo "$AGENT_PID $SHELL_PID ttys001 \$AGENT_NAME"; echo "$SHELL_PID 1 ttys001 -zsh" ;;
  *) exec /bin/ps "\$@" ;;
esac
S
chmod +x "$tmp/agent-bin/ps"
# in_tool TOOL COMMAND...: runs COMMAND as a session of that tool (a process of that name above it; Claude Code also sets CLAUDECODE).
in_tool() {
  local tool="$1"; shift
  ( export PATH="$tmp/agent-bin:$PATH" AGENT_NAME="$tool"; [ "$tool" != "$TOOL_CLAUDE" ] || export CLAUDECODE=1; "$@" )
}
# claude_with ID COMMAND...: a Claude Code session with that id, which inherited a Codex thread and a Grok session.
claude_with() { local id="$1"; shift; ( export CLAUDE_CODE_SESSION_ID="$id" CODEX_THREAD_ID="$CODEX_INHERITED" GROK_SESSION_ID="$GROK_INHERITED"; in_tool "$TOOL_CLAUDE" "$@" ); }
owners() { [ -f "$state_file" ] || return 0; awk -F'\t' '{ print $1 }' "$state_file" | sort -u | tr '\n' ' '; }
st_in() { ( cd "$nogit" && "$st" "$@" 2>&1 ); }

# --- two Claude Code sessions that inherited the same Codex thread are two sessions -------------------------------------------------------------------
p1="$(spawn)"; p2="$(spawn)"; bystander="$(spawn)"
out="$(claude_with "$CLAUDE_ONE" st_in add --session --label one "$p1")"; rc=$?; check "claude session one: add" 0 "$rc"
out="$(claude_with "$CLAUDE_TWO" st_in add --session --label two "$p2")"; rc=$?; check "claude session two: add" 0 "$rc"
same "the rows are owned by the Claude Code session ids" "$CLAUDE_ONE $CLAUDE_TWO " "$(owners)"
out="$(claude_with "$CLAUDE_ONE" st_in list --session)"
contains "session one sees its own row" "$p1" "$out"; lacks "...and not session two's" "$p2" "$out"
out="$(claude_with "$CLAUDE_TWO" st_in list --session)"
contains "session two sees its own row" "$p2" "$out"; lacks "...and not session one's" "$p1" "$out"
out="$(claude_with "$CLAUDE_ONE" st_in stop --session --grace "$GRACE")"; rc=$?; check "claude session one: stop" 0 "$rc"
contains "session one stopped its own server" "stopped $p1 one" "$out"
gone_check "session one's process" "$p1"
alive_check "session two's process (the other session with the same inherited Codex thread)" "$p2"
alive_check "an unrecorded process" "$bystander"
out="$(claude_with "$CLAUDE_TWO" st_in list --session)"; contains "session two still has its row" "$p2" "$out"
claude_with "$CLAUDE_TWO" st_in stop --session --grace "$GRACE" >/dev/null
rm -f "$state_file"

# --- the other direction: a Codex session that inherited a Claude Code id (a guard: Codex was first before too) ------------------------------------
c1="$(spawn)"; c2="$(spawn)"
in_tool "$TOOL_CODEX" env CODEX_THREAD_ID="$CODEX_ONE" CLAUDE_CODE_SESSION_ID="$CLAUDE_STALE" CLAUDECODE=1 "$st" add --session --label c1 "$c1" >/dev/null 2>&1
in_tool "$TOOL_CODEX" env CODEX_THREAD_ID="$CODEX_TWO" CLAUDE_CODE_SESSION_ID="$CLAUDE_STALE" CLAUDECODE=1 "$st" add --session --label c2 "$c2" >/dev/null 2>&1
same "codex sessions: the rows are owned by the Codex thread ids" "$CODEX_ONE $CODEX_TWO " "$(owners)"
rm -f "$state_file"

# --- the hook's explicit id wins ------------------------------------------------------------------------------------------------------------------------
h1="$(spawn)"
( export AGENT_KIT_SESSION_ID="$HOOK_ID"; claude_with "$CLAUDE_ONE" "$st" add --session --label hooked "$h1" >/dev/null 2>&1 )
same "AGENT_KIT_SESSION_ID is the owner, whatever the tool" "$HOOK_ID " "$(owners)"
out="$(in_tool "$TOOL_CODEX" env AGENT_KIT_SESSION_ID="$HOOK_ID" CODEX_THREAD_ID="$CODEX_ONE" CLAUDE_CODE_SESSION_ID="$CLAUDE_ONE" "$st" list --session 2>&1)"
contains "...also under Codex" "$h1" "$out"
rm -f "$state_file"

# --- the tool cannot be told, more than one id is set: exit 2, and the line names --item ------------------------------------------------------------------
q="$(spawn)"
for sub in "add --session --label amb $q" "list --session" "stop --session" "keep --session --why x"; do
  out="$( ( export CLAUDE_CODE_SESSION_ID="$CLAUDE_ONE" CODEX_THREAD_ID="$CODEX_INHERITED"; cd "$nogit" && "$st" $sub 2>&1 ) )"; rc=$?
  check "ambiguous ids, no tool above ($sub): exit 2" "$EXIT_USAGE" "$rc"
  contains "...the line names --item ($sub)" "--item" "$out"
  lacks "...not an unknown argument ($sub)" "unknown argument" "$out"
done
[ ! -s "$state_file" ] || { echo "  an ambiguous add recorded a row"; fails=$((fails+1)); }
out="$( ( export CLAUDE_CODE_SESSION_ID="$CLAUDE_ONE" GROK_SESSION_ID="$GROK_INHERITED"; cd "$nogit" && "$st" add --session "$q" 2>&1 ) )"; rc=$?
check "Claude and Grok ids, no tool above: exit 2" "$EXIT_USAGE" "$rc"
alive_check "the process" "$q"

# --- one id set: that one, with or without a tool above (a guard) ----------------------------------------------------------------------------------------
rm -f "$state_file"; q="$(spawn)"
out="$( ( export CODEX_THREAD_ID="$CODEX_ONE"; unset CLAUDE_CODE_SESSION_ID; cd "$nogit" && "$st" add --session --label only "$q" 2>&1 ) )"; rc=$?
check "only CODEX_THREAD_ID, no tool above: it is the id" 0 "$rc"
same "...the owner" "$CODEX_ONE " "$(owners)"
rm -f "$state_file"
out="$(in_tool "$TOOL_CLAUDE" env CLAUDE_CODE_SESSION_ID="$CLAUDE_ONE" "$st" add --session --label only "$q" 2>&1)"; rc=$?
check "only CLAUDE_CODE_SESSION_ID, Claude Code above: it is the id" 0 "$rc"
same "...the owner" "$CLAUDE_ONE " "$(owners)"

exit "$fails"
