#!/usr/bin/env bash
# Reads its commands with push-guard/shell-reader.pl, and runs under push-guard/guard.sh (both named here so bin/tests-affected
# runs this suite when they change).
# Tests for the kill-guard hook: a PreToolUse hook on Bash that denies killing by pattern (pkill, killall) and a kill
# whose targets come from a search, a command substitution or a pipe, and says nothing otherwise. Feeds it PreToolUse
# JSON and reads the decision. Nothing here runs a kill: the hook only reads the command text. Exit code = failures.
#
# Brief, as read here:
#  - Deny, in command position only: pkill, killall, kill (with or without a signal) whose targets come from pgrep,
#    pidof, ps | grep, lsof or any other command substitution or pipe (`kill $(pgrep node)`, `pgrep -f x | xargs kill`),
#    kill -1 and kill -9 -1 (every process), and kill 0.
#  - Silent: kill 12345, kill -TERM 12345 678, kill %1, kill "$pid" and kill $PID_VAR (a recorded PID in a variable),
#    kit-bin/stages/started stop, and text that only mentions these words: quoted strings, commit messages, grep pkill, echo,
#    heredoc bodies, man pkill, which killall.
#  - The deny reason says: find the PID you started (kit-bin/stages/started, or the PID you recorded) and stop that PID.
#  - AGENT_KIT_KILL_GUARD=off turns it off. Each deny is one JSON line in $AGENT_KIT_KILL_GUARD_LOG. Bad input, another
#    tool or a missing jq or perl: no output, exit 0. It never answers "allow".
#  - A cheap test in bash builtins goes first: every refused case here passes it too. A harmless command starts no
#    program. After it the check runs under a deadline: too slow or broken is a deny.
# shellcheck disable=SC2016
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd)"
hook="$here/run.sh"
guard_lib="$here/../push-guard/guard.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_KILL_GUARD_LOG="$tmp/state/kill-guard.jsonl"
unset AGENT_KIT_KILL_GUARD
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done   # else the fixture's `git init` writes into the repo of a hook that runs this
readonly EXIT_JQ_MISSING=127
readonly LOG_LINES_AFTER_TWO_DENIES=2
readonly NOT_A_STRING=7
readonly RAW_JSON_ARRAY='[1, 2]'
readonly RECORDED_PID=4321
readonly LONG_PAD_CHARS=20000
readonly KILL_WAIT=5s
fails=0
[ -f "$hook" ] || { echo "  the hook does not exist: $hook"; fails=$((fails + 1)); }

# run COMMAND [TOOL]: prints the permissionDecision, "" for none.
run() {
  local input out rc
  input="$(jq -nc --arg c "$tmp" --arg cmd "$1" --arg t "${2:-Bash}" '{hook_event_name: "PreToolUse", tool_name: $t, cwd: $c, tool_input: {command: $cmd, description: "d"}}')"
  out="$(printf '%s' "$input" | bash "$hook")"; rc=$?
  [ "$rc" = 0 ] || { echo "  exit $rc for: $1"; fails=$((fails + 1)); }
  [ -z "$out" ] || jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
}
reason() { jq -nc --arg c "$tmp" --arg cmd "$1" '{tool_name: "Bash", cwd: $c, tool_input: {command: $cmd}}' | bash "$hook" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""'; }
# could COMMAND: the cheap test alone says the command could be refused, for every case the hook refuses.
could() {
  [ -f "$guard_lib" ] || { echo "  no cheap test ($guard_lib) for: $1"; fails=$((fails + 1)); return 0; }
  # shellcheck source=/dev/null
  # shellcheck disable=SC2034  # the sourced functions read GUARD_PAYLOAD
  ( source "$guard_lib" && GUARD_PAYLOAD="$(jq -nc --arg cmd "$1" '{tool_name: "Bash", cwd: "/", tool_input: {command: $cmd}}')" && guard_says kill ) ||
    { echo "  the cheap test says no to a refused command: $1"; fails=$((fails + 1)); }
}
denies() { local got; got="$(run "$1")"; [ "$got" = deny ] || { echo "  want deny for: $1 (got '$got')"; fails=$((fails + 1)); }; could "$1"; }
silent() { local got; got="$(run "$1")"; [ -z "$got" ] || { echo "  want silence for: $1 (got '$got')"; fails=$((fails + 1)); }; }
raw() { local out rc; out="$(printf '%s' "$1" | bash "$hook" 2>/dev/null)"; rc=$?; echo "$rc|$out"; }

# --- Kill by pattern: denied in command position, through every prefix. ---
while IFS= read -r c; do denies "$c"; done <<'LIST'
pkill node
pkill -f "vite dev"
pkill -9 -f node
killall node
killall -9 Safari
sudo pkill node
env FOO=1 killall node
time pkill node
nohup pkill x
timeout 5 pkill x
/usr/bin/pkill node
cd /x && pkill node
echo hi; pkill node
true || killall node
if pgrep x; then pkill x; fi
FOO=1 pkill node
pgrep x | xargs pkill
(pkill node)
{ pkill node; }
bash -c "pkill node"
sh -c 'killall node'
eval "pkill node"
echo $(pkill node)
echo `killall node`
pkill node &
pkill -P 1234
LIST
denies $'echo a\npkill node'
denies $'bash <<EOF\npkill node\nEOF'

# --- A kill whose targets come from a search, a substitution or a pipe: denied. ---
while IFS= read -r c; do denies "$c"; done <<'LIST'
kill $(pgrep node)
kill -9 $(pgrep -f vite)
kill "$(pgrep node)"
kill `pgrep node`
kill -TERM $(pidof node)
kill $(lsof -ti :3000)
kill -9 $(lsof -t -i:8080)
kill $(ps aux | grep node | awk '{print $2}')
pid=$(pgrep -f vite); kill $pid
pid=$(pgrep -f vite); kill "$pid"
pid=`pgrep -f vite`; kill ${pid}
pid=$(pidof node) && kill -9 $pid
pid=$(lsof -ti :3000); kill $pid
pid=$(ps aux | grep node | awk '{print $2}'); kill $pid
for p in $(pgrep node); do kill $p; done
for p in `pgrep node`; do kill "$p"; done
for p in $(lsof -t -i:8080); do kill -9 $p; done
pgrep node | while read p; do kill $p; done
pgrep -f vite | while read -r p; do kill "$p"; done
ps aux | grep node | awk '{print $2}' | while read p; do kill -9 $p; done
lsof -ti :3000 | while read pid; do kill $pid; done
kill $(cat pids.txt | grep node)
kill $(echo 123)
kill -s KILL $(pgrep x)
pgrep -f x | xargs kill
pgrep -f x | xargs kill -9
pidof node | xargs kill
lsof -ti :3000 | xargs kill -9
ps aux | grep node | awk '{print $2}' | xargs kill
echo 123 | xargs kill
sudo kill $(pgrep x)
cd /x && kill $(pgrep node)
echo a | xargs -n1 kill
pgrep x |& xargs kill
LIST

# --- Every process, and the process group: denied. ---
while IFS= read -r c; do denies "$c"; done <<'LIST'
kill -1
kill -9 -1
kill -TERM -1
kill -- -1
kill -s KILL -1
kill 0
kill -9 0
kill -TERM 0
kill -KILL 0 1234
LIST

# --- A recorded PID, a job, a signal check, text that only mentions the words: silence. ---
while IFS= read -r c; do silent "$c"; done <<'LIST'
kill 12345
kill -TERM 12345 678
kill -9 12345
kill -s TERM 12345
kill %1
kill -9 %2
kill "$pid"
kill $PID_VAR
kill -9 "$SERVER_PID"
kill ${pid}
kill -TERM "${PIDS[@]}"
kill -0 12345
kill -1 12345
kill -l
kill -L
kill -- -12345
kill $((pid + 1))
kill "$pid" 2>/dev/null
kill $pid && wait $pid
kill $pid; echo $(date)
VAR=$(date) kill 5
kit-bin/stages/started stop --item 3
/opt/kit-bin/stages/started stop --item 3 --grace 5
kit-bin/stages/started add --item 3 --label dev 4242
xargs kill < pids.txt
kill 12345 | cat
kill $(cat .dev.pid)
kill "$(cat /tmp/x/server.pid)"
kill -9 $(cat /tmp/x/server.pid)
kill $(<server.pid)
kill "$(<"/tmp/x/server.pid")"
kill `cat server.pid`
npm run dev & pid=$!; kill $pid
pid=$(cat .dev.pid); kill $pid
pid=$(pgrep -f vite); pid=$!; kill $pid
for p in 1 2; do kill $p; done
for p in $(cat pids.txt); do kill $p; done
cat pids.txt | while read p; do kill $p; done
pgrep node | wc -l
pgrep node | while read p; do echo $p; done
p=$(pgrep node); echo $p; kill "$other"
pgrep node
pgrep -f vite | head
ps aux | grep node
lsof -ti :3000
pidof node
echo pkill
echo "pkill node"
echo 'killall node'
echo kill $(pgrep node)
printf "%s\n" killall
grep pkill notes.md
grep -rn "kill \$(pgrep" docs
man pkill
man killall
which killall
which pkill
type pkill
command -v killall
git commit -m "stop using pkill"
git commit -m "fix: kill \$(pgrep x) in the script"
gh pr create --body "never run killall"
echo "kill $(pgrep node)"
echo 'kill -9 -1'
ls skillall
cat skills/pkill.md
sed -n 1p killall.txt
pkillx node
mykillall node
killall5-notes
# pkill node
ls # killall node
echo ok # kill $(pgrep x)
cat <<< "pkill node"
FOO="pkill node" make
make pkill
npm run kill
docker kill web
git kill
tmux kill-session -t x
ls
echo hello
LIST
silent $'cat <<\'EOF\'\npkill node\nkill $(pgrep node)\nEOF'
silent $'cat > notes.md <<EOF\nuse pkill -f here\nEOF'
silent ''

# --- Other tools, other events and bad input: silence, exit 0. ---
got="$(run 'pkill node' Edit)"; [ -z "$got" ] || { echo "  a non-Bash tool was judged: $got"; fails=$((fails + 1)); }
for in in '' 'not json' "$RAW_JSON_ARRAY" '{"tool_name": "Bash"}' '{"tool_name": "Bash", "tool_input": {}}'; do
  got="$(raw "$in")"; [ "$got" = "0|" ] || { echo "  want exit 0 and no output for input '$in', got '$got'"; fails=$((fails + 1)); }
done
got="$(raw "{\"tool_name\": \"Bash\", \"tool_input\": {\"command\": $NOT_A_STRING}}")"; [ "$got" = "0|" ] || { echo "  a non-string command gave '$got'"; fails=$((fails + 1)); }

# --- Never "allow", and the deny JSON; the reason sends the agent to the PID it started. ---
out="$(jq -nc --arg c "$tmp" --arg cmd "kill $RECORDED_PID" '{tool_name: "Bash", cwd: $c, tool_input: {command: $cmd}}' | bash "$hook")"
[ -z "$out" ] || { echo "  a recorded-PID kill gave output (it must stay silent, never allow): $out"; fails=$((fails + 1)); }
out="$(jq -nc --arg c "$tmp" '{tool_name: "Bash", cwd: $c, tool_input: {command: "pkill node"}}' | bash "$hook")"
[ "$(jq -r '.hookSpecificOutput.hookEventName' <<<"$out")" = PreToolUse ] || { echo "  hookEventName wrong: $out"; fails=$((fails + 1)); }
[ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$out")" = deny ] || { echo "  permissionDecision is not deny: $out"; fails=$((fails + 1)); }
for c in 'pkill node' 'kill $(pgrep node)' 'kill -TERM -1'; do
  r="$(reason "$c")"
  for t in 'kit-bin/stages/started' 'PID' 'kill-guard'; do case "$r" in *"$t"*) ;; *) echo "  reason for '$c' lacks '$t': $r"; fails=$((fails + 1)) ;; esac; done
done

# --- The log: one JSON line per deny, nothing for silence. ---
rm -rf "$tmp/state"
silent "kill $RECORDED_PID"
[ ! -e "$AGENT_KIT_KILL_GUARD_LOG" ] || { echo "  silence wrote the log"; fails=$((fails + 1)); }
denies 'pkill node'
[ "$(wc -l <"$AGENT_KIT_KILL_GUARD_LOG" 2>/dev/null | tr -d ' ')" = 1 ] || { echo "  want one log line after one deny"; fails=$((fails + 1)); }
tail -1 "$AGENT_KIT_KILL_GUARD_LOG" | jq -e --arg c "$tmp" '.cwd == $c and .command == "pkill node" and (.rule | length) > 0 and (.ts | length) > 0' >/dev/null 2>&1 ||
  { echo "  log line wrong: $(tail -1 "$AGENT_KIT_KILL_GUARD_LOG" 2>/dev/null)"; fails=$((fails + 1)); }
denies 'kill $(pgrep node)'
[ "$(wc -l <"$AGENT_KIT_KILL_GUARD_LOG" | tr -d ' ')" = "$LOG_LINES_AFTER_TWO_DENIES" ] || { echo "  want two log lines after two denies"; fails=$((fails + 1)); }
jq -nc --arg c "$tmp" '{tool_name: "Bash", cwd: $c, tool_input: {command: "pkill node"}}' | env -u AGENT_KIT_KILL_GUARD_LOG bash "$hook" >/dev/null
[ -s "$HOME/.local/state/agent-kit/kill-guard.jsonl" ] || { echo "  no default log at ~/.local/state/agent-kit/kill-guard.jsonl"; fails=$((fails + 1)); }
: >"$tmp/notadir"
got="$(jq -nc --arg c "$tmp" '{tool_name: "Bash", cwd: $c, tool_input: {command: "pkill node"}}' | AGENT_KIT_KILL_GUARD_LOG="$tmp/notadir/x/log.jsonl" bash "$hook" 2>/dev/null)"
[ "$(jq -r '.hookSpecificOutput.permissionDecision' <<<"$got" 2>/dev/null)" = deny ] || { echo "  an unwritable log lost the deny: '$got'"; fails=$((fails + 1)); }

# --- The off switch, and a missing tool. ---
got="$(AGENT_KIT_KILL_GUARD=off run 'pkill node')"; [ -z "$got" ] || { echo "  AGENT_KIT_KILL_GUARD=off did not silence it: $got"; fails=$((fails + 1)); }
got="$(AGENT_KIT_KILL_GUARD=on run 'pkill node')"; [ "$got" = deny ] || { echo "  AGENT_KIT_KILL_GUARD=on did not deny: '$got'"; fails=$((fails + 1)); }

# --- The cheap test reads words the way the shell does. ---
denies "p''kill node"
denies 'p\kill node'
denies $'pki\\\nll node'
denies '"kil"lall node'

# --- Review findings: wrappers. ---
for c in 'mise exec -- pkill node' 'mise x node@lts -- pkill -f x' 'with-secret A=b -- killall node' '/k/bin/with-secret A=b -- pkill x' \
  'op run -- pkill x' 'npx -y pkill x' 'pnpm exec pkill x' 'uv run pkill x' 'direnv exec . pkill x' 'xcrun pkill x' "timeout $KILL_WAIT mise x -- pkill node" \
  'mise x -c "pkill node"' 'watch "pkill node"' 'mise exec -- kill $(pgrep node)'; do
  denies "$c"
done
for c in "echo 'mise exec -- pkill node'" 'mise exec -- grep pkill x' "mise exec -- kill $RECORDED_PID" 'git commit -m "op run -- pkill x"' 'command -v mise pkill'; do
  silent "$c"
done
# --- Second review: what `read` takes from a search is a searched PID. ---
for c in 'read -r pid < <(pgrep -n node); kill "$pid"' 'read pid <<< "$(pgrep -n node)"; kill $pid' 'P=$(pgrep node); read -r pid <<<"$P"; kill $pid' \
  'while read -r p; do kill $p; done < <(pgrep node)' '{ read -r p; kill $p; } < <(pgrep node)' 'read -ra pids < <(pgrep node); kill "${pids[@]}"' \
  'mapfile -t pids < <(pgrep node); kill ${pids[@]}' 'read -r pid < <(lsof -ti :http) && kill $pid' $'read pid <<EOF\n$(pgrep node)\nEOF\nkill $pid' \
  'while read -r p; do kill -KILL $p; done <<< "$(ps aux | grep node)"'; do
  denies "$c"
done
for c in 'read -r pid < <(cat server.pid); kill "$pid"' 'read -r pid < server.pid; kill $pid' "read -r pid <<< $RECORDED_PID; kill \$pid" \
  'while read -r p; do kill $p; done < <(cat pids.txt)' 'read -r n < <(pgrep -c node); echo "$n"' 'while read -r p; do echo $p; done < <(pgrep node); kill $other' \
  "P=$RECORDED_PID; read -r pid <<<\"\$P\"; kill \$pid"; do
  silent "$c"
done
# A long payload is read by the full check.
pad=x; while [ "${#pad}" -lt "$LONG_PAD_CHARS" ]; do pad="$pad$pad"; done
denies "echo $pad; pkill node"
silent "echo $pad kill $RECORDED_PID"

# --- A harmless command starts no program: in a kit project, outside one, and in a linked worktree. ---
readonly STARTED_LOG="$tmp/started.log"
watch="$tmp/watch"; mkdir -p "$watch"
for p in jq git perl cat dirname basename sed awk grep tr cut head date mktemp sleep ps mkdir; do
  printf '#!/bin/sh\necho "%s" >>"%s"\nexit 0\n' "$p" "$STARTED_LOG" >"$watch/$p"; chmod +x "$watch/$p"
done
kitp="$tmp/kitp"; git init -q -b main "$kitp"; git -C "$kitp" -c user.name=t -c user.email=t@example.invalid commit -q --allow-empty -m init
echo '{"land": "just ship --to dev"}' >"$kitp/agent-kit.json"
git -C "$kitp" worktree add -q -b feat/8-w "$tmp/kitlw"; mkdir -p "$tmp/plaindir"
payload() { jq -nc --arg c "$1" --arg cmd "$2" '{tool_name: "Bash", cwd: $c, tool_input: {command: $cmd, description: "kill nothing"}}'; }
for d in "$kitp" "$tmp/plaindir" "$tmp/kitlw"; do
  for c in 'git status --short' 'ls -la' 'npm test' 'git commit -m "fix: the typo"' "cd $kitp && git log --oneline" 'git push origin main' './land.sh'; do
    in="$(payload "$d" "$c")"
    : >"$STARTED_LOG"
    out="$(PATH="$watch:$PATH" bash "$hook" <<<"$in" 2>&1)"; rc=$?
    { [ "$rc" = 0 ] && [ -z "$out" ] && [ ! -s "$STARTED_LOG" ]; } || { echo "  harmless '$c' in $d: rc=$rc out='$out' started: $(tr '\n' ' ' <"$STARTED_LOG")"; fails=$((fails + 1)); }
  done
done

# --- A check that is too slow or breaks off is a deny, made without the programs that failed; nothing is left running. ---
readonly STUB_SLEEP_S=40 SHORT_DEADLINE_S=8 GONE_TRIES=20 GONE_PAUSE_S=0.1
# Values that are no shorter deadline: none of them may turn the deny into silence.
readonly -a ODD_DEADLINES=(0 -5 abc 999999999999999999999 '' 1)
readonly EXIT_STUB_ERROR=1
pids="$tmp/stub.pids"
slow_stub() {   # slow_stub DIR PROGRAM
  mkdir -p "$1"; printf '#!/bin/sh\necho $$ >>"%s"\nexec sleep %s\n' "$pids" "$STUB_SLEEP_S" >"$1/$2"; chmod +x "$1/$2"
}
gone() {   # every stand-in that started has ended
  local pid i
  while IFS= read -r pid; do
    for ((i = 0; i < GONE_TRIES; i++)); do kill -0 "$pid" 2>/dev/null || break; sleep "$GONE_PAUSE_S"; done
    ! kill -0 "$pid" 2>/dev/null || { echo "  process $pid of the check is still running"; fails=$((fails + 1)); kill "$pid"; }
  done <"$pids"
}
verdict() { jq -r '.hookSpecificOutput.permissionDecision' <<<"$1" 2>/dev/null; }
why() { jq -r '.hookSpecificOutput.permissionDecisionReason' <<<"$1" 2>/dev/null; }
in="$(payload "$kitp" 'pkill node')"
for p in jq perl; do
  : >"$pids"; slow_stub "$tmp/slow-$p" "$p"
  out="$(PATH="$tmp/slow-$p:$PATH" AGENT_KIT_GUARD_DEADLINE="$SHORT_DEADLINE_S" bash "$hook" <<<"$in" 2>/dev/null)"; rc=$?
  { [ "$rc" = 0 ] && [ "$(verdict "$out")" = deny ]; } || { echo "  slow $p: want a deny with exit 0, got $rc '$out'"; fails=$((fails + 1)); }
  case "$(why "$out")" in *"too slow"*"by itself"*) ;; *) echo "  slow $p: the reason does not say the machine was too slow and to run it by itself: $out"; fails=$((fails + 1)) ;; esac
  [ -s "$pids" ] || { echo "  slow $p: the stand-in never started"; fails=$((fails + 1)); }
  gone
  for code in "$EXIT_STUB_ERROR" "$EXIT_JQ_MISSING"; do
    mkdir -p "$tmp/broke-$p-$code"; printf '#!/bin/sh\nexit %s\n' "$code" >"$tmp/broke-$p-$code/$p"; chmod +x "$tmp/broke-$p-$code/$p"
    out="$(PATH="$tmp/broke-$p-$code:$PATH" bash "$hook" <<<"$in" 2>/dev/null)"; rc=$?
    { [ "$rc" = 0 ] && [ "$(verdict "$out")" = deny ]; } || { echo "  broken $p (exit $code): want a deny with exit 0, got $rc '$out'"; fails=$((fails + 1)); }
    case "$(why "$out")" in *"broke off"*"by itself"*) ;; *) echo "  broken $p (exit $code): the reason does not say the check broke off: $out"; fails=$((fails + 1)) ;; esac
    out="$(PATH="$tmp/broke-$p-$code:$PATH" bash "$hook" <<<"$(payload "$kitp" 'git status')" 2>&1)"
    [ -z "$out" ] || { echo "  broken $p, a harmless command: want silence, got '$out'"; fails=$((fails + 1)); }
  done
done
for v in "${ODD_DEADLINES[@]}"; do
  out="$(AGENT_KIT_GUARD_DEADLINE="$v" bash "$hook" <<<"$in" 2>/dev/null)"
  [ "$(verdict "$out")" = deny ] || { echo "  AGENT_KIT_GUARD_DEADLINE='$v' lost the deny: '$out'"; fails=$((fails + 1)); }
done

# --- a word written with $'...' or $"..." is judged as the text bash makes of it. ---
for c in "\$'pkill' node" "\$'p\\x6bill' node" "\$'\\160kill' node" "\$\"pkill\" node" "\$'kill\\x61ll' node" "echo hi; \$'pkill' node"; do
  denies "$c"
done
for c in "printf \$'a\\nb'" "echo \$'pkill node\\n'" "git commit -m \$'fix\\n\\nnever pkill'"; do
  silent "$c"
done

if [ "$fails" = 0 ]; then echo "kill-guard: all tests pass"; else echo "kill-guard: $fails failed"; fi
exit "$fails"
