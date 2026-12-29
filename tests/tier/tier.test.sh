#!/usr/bin/env bash
# kit/bin/models/tier: a tier and a tool in, a model (or with --effort an effort) out, from kit/tiers.json.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
tier="$src/kit/bin/models/tier"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
[ -x "$tier" ] || { echo "  kit/bin/models/tier is missing or not executable"; exit 1; }
unset AGENT_KIT_TOOL AGENT_KIT_TIERS CLAUDECODE
# run ARGS...: kit/bin/models/tier with no tool markers in its environment; sets out and rc
run() { out="$(env -u CLAUDECODE -u CODEX_THREAD_ID -u CODEX_SANDBOX -u AGENT_KIT_TOOL "$tier" "$@" 2>&1)"; rc=$?; }
same() {   # same LABEL WANT GOT
  [ "$2" = "$3" ] || { echo "  $1: want '$2', got '$3'"; fails=$((fails+1)); }
}

# The kit's own file.
run strong --tool codex; check "codex strong" 0 "$rc"; same "codex strong model" "fixture-sol" "$out"
run strong --tool codex --effort; check "codex strong effort" 0 "$rc"; same "codex strong effort" "high" "$out"
run standard --tool codex --effort; check "codex standard effort" 0 "$rc"; same "no effort prints nothing" "" "$out"
run inherit --tool codex; check "codex inherit" 0 "$rc"; same "codex inherit is unset" "" "$out"
run standard --tool claude; same "claude standard" "sonnet" "$out"
run light --tool gemini; same "gemini light" "fixture-helium" "$out"
run top --tool grok; same "grok top" "grok-build" "$out"

# Unknown tier or tool: exit 2, one line naming it.
run huge --tool codex; check "unknown tier" "$EXIT_USAGE" "$rc"; contains "unknown tier named" "huge" "$out"
same "unknown tier is one line" 1 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
run strong --tool cursor; check "unknown tool" "$EXIT_USAGE" "$rc"; contains "unknown tool named" "cursor" "$out"
same "unknown tool is one line" 1 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
out="$(env -u CLAUDECODE -u CODEX_THREAD_ID -u CODEX_SANDBOX AGENT_KIT_TOOL=cursor "$tier" strong 2>&1)"; rc=$?
check "AGENT_KIT_TOOL=cursor refused" "$EXIT_USAGE" "$rc"; contains "cursor named" "cursor" "$out"
run; check "no tier" "$EXIT_USAGE" "$rc"

# Which tool: --tool, else AGENT_KIT_TOOL, else the markers of the running tool; both markers or none is a refusal.
pick() { out="$(env -u CLAUDECODE -u CODEX_THREAD_ID -u CODEX_SANDBOX -u GROK_AGENT -u GROK_SESSION_ID -u AGENT_KIT_TOOL "$@" 2>&1)"; rc=$?; }
pick CODEX_THREAD_ID=t1 "$tier" strong; check "codex marker" 0 "$rc"; same "codex marker gives codex" "fixture-sol" "$out"
pick CODEX_SANDBOX=seatbelt "$tier" strong; check "codex sandbox marker" 0 "$rc"; same "sandbox marker gives codex" "fixture-sol" "$out"
pick CLAUDECODE=1 "$tier" strong; check "claude marker" 0 "$rc"; same "claude marker gives claude" "opus" "$out"
pick CLAUDECODE=1 CODEX_THREAD_ID=t1 "$tier" strong; check "both markers" "$EXIT_USAGE" "$rc"; contains "both markers ask for the tool" "AGENT_KIT_TOOL" "$out"
for marker in GROK_AGENT=1 GROK_SESSION_ID=s1; do
  pick "$marker" "$tier" strong; check "grok marker $marker" 0 "$rc"; same "$marker gives grok" "$("$tier" strong --tool grok)" "$out"
  pick CLAUDECODE=1 "$marker" "$tier" strong; check "claude and grok markers" "$EXIT_USAGE" "$rc"; contains "both markers ask for the tool ($marker)" "AGENT_KIT_TOOL" "$out"
done
pick CODEX_THREAD_ID=t1 GROK_AGENT=1 "$tier" strong; check "codex and grok markers" "$EXIT_USAGE" "$rc"
# GROK_AGENT is also Grok's setting for the default agent: only the value 1 marks a Grok session.
pick GROK_AGENT=reviewer "$tier" strong; check "GROK_AGENT naming an agent is no marker" "$EXIT_USAGE" "$rc"
pick CLAUDECODE=1 GROK_AGENT=reviewer "$tier" strong; check "claude with a default Grok agent set" 0 "$rc"; same "that is claude" "opus" "$out"
pick "$tier" strong; check "no marker" "$EXIT_USAGE" "$rc"; contains "no marker asks for the tool" "--tool" "$out"
pick CLAUDECODE=1 CODEX_THREAD_ID=t1 AGENT_KIT_TOOL=codex "$tier" strong; check "AGENT_KIT_TOOL wins" 0 "$rc"; same "AGENT_KIT_TOOL beats markers" "fixture-sol" "$out"
pick AGENT_KIT_TOOL=codex "$tier" strong --tool claude; check "--tool wins" 0 "$rc"; same "--tool beats AGENT_KIT_TOOL" "opus" "$out"

# AGENT_KIT_TIERS points at another file.
echo '{"claude": {"strong": {"model": "claude-opus-5-5"}}}' >"$tmp/t.json"
pick AGENT_KIT_TIERS="$tmp/t.json" "$tier" strong --tool claude; check "other tiers file" 0 "$rc"; same "other file read" "claude-opus-5-5" "$out"

exit $((fails > 0))
