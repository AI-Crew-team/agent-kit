#!/usr/bin/env bash
# Tests for run.sh: feed PreToolUse JSON for a Bash command, check deny or allow.
# Run directly or through kit/bin/doctor. Exit code = number of failures.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_BG_JOB_LOG="$tmp/state/bg-job.jsonl"
unset AGENT_KIT_BG_JOB
fails=0
readonly CMD_SLEEP_BG='sleep 100 &'
readonly CMD_DEV_SERVER='npm run dev & p=$!; sleep 6; curl localhost:3000; kill $p'
readonly CMD_CURL_AMP='curl http://x?a=1&b=2'
readonly CMD_QUOTED_SLEEP='echo "it'"'"'s" ; sleep 9 &'
readonly CMD_CURL_SQ="curl 'http://x?a=1&b=2'"
readonly CMD_CURL_DQ='curl "http://x?a=1&b=2"'
readonly CMD_ARITH_AND='echo $(( 6 & 3 ))'
readonly CMD_FOR_WAIT='for f in 1 2; do work $f & done; wait'

# run CMD [RUN_IN_BACKGROUND] [TOOL]: prints the deny reason, "" for allow.
run() {
  local input out rc
  input="$(jq -nc --arg c "$1" --argjson b "${2:-false}" --arg t "${3:-Bash}" \
    '{hook_event_name: "PreToolUse", tool_name: $t, cwd: "/", tool_input: {command: $c, run_in_background: $b}}')"
  out="$(bash "$here/run.sh" <<<"$input")"; rc=$?
  [ "$rc" = 0 ] || { echo "  exit $rc for: $1"; fails=$((fails + 1)); }
  [ -z "$out" ] || jq -r 'select(.hookSpecificOutput.permissionDecision == "deny") | .hookSpecificOutput.permissionDecisionReason' <<<"$out"
}
deny() {
  local got; got="$(run "$@")"
  case "$got" in *"run_in_background"*) ;; *) echo "  want deny for: $1"; fails=$((fails + 1)) ;; esac
}
allow() {
  local got; got="$(run "$@")"
  [ -z "$got" ] || { echo "  want allow for: $1"; fails=$((fails + 1)); }
}

# Background jobs.
deny "$CMD_SLEEP_BG"
deny 'nohup task check > log 2>&1 &'
deny 'task check >log 2>&1 &
echo started'
deny '( task check > log 2>&1; echo $? >> log ) &
echo started' true
deny "$CMD_DEV_SERVER"
deny "$CMD_CURL_AMP"
deny 'a & b & wait; c &'
deny 'srv & disown'
deny 'x=1; ( cmd & )'
deny "nohup bash -c 'long job' &"
deny "$CMD_QUOTED_SLEEP"

# Not background jobs.
allow 'make && make test'
allow 'cmd 2>&1 | tee log'
allow 'echo hi >&2'
allow 'cmd &> log'
allow 'cmd &>> log'
allow 'exec 3<&0'
allow 'cmd |& tee log'
allow "$CMD_CURL_SQ"
allow "$CMD_CURL_DQ"
allow "printf \$'a&b'"
allow 'echo a\&b'
allow 'cat <<EOF
a & b
EOF'
allow "cat <<'EOF'
a & b
EOF"
allow 'cat <<-EOF
	a & b
	EOF
echo done'
allow 'grep x <<< "a & b"'
allow '# start it & go
echo hi'
allow '# don'"'"'t
'"$CMD_CURL_DQ"
allow "$CMD_ARITH_AND"
allow '(( x & 1 )) && echo odd'
allow 'v=a; echo ${v//&/x}'
allow 'a & b & wait'
allow "$CMD_FOR_WAIT"
allow 'grep -rn nohup kit/'
allow 'man setsid'
allow "$CMD_SLEEP_BG" false Read
deny "$CMD_SLEEP_BG" false Bash

# Off switch, and a log line per deny.
AGENT_KIT_BG_JOB=off allow "$CMD_SLEEP_BG"
[ -s "$AGENT_KIT_BG_JOB_LOG" ] || { echo "  no deny log at $AGENT_KIT_BG_JOB_LOG"; fails=$((fails + 1)); }

# Bad input fails open.
out="$(printf 'not json' | bash "$here/run.sh")"; rc=$?
[ "$rc" = 0 ] && [ -z "$out" ] || { echo "  bad input: exit $rc, out '$out'"; fails=$((fails + 1)); }

[ "$fails" = 0 ] && echo "bg-job: all tests pass"
exit "$fails"
