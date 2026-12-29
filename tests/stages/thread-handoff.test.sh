#!/usr/bin/env bash
# kit/bin/stages/thread-handoff: does the thread handoff apply here? Exit 0 = applies, 1 = does not, 2 = usage error. It applies when
# the machine settings file ($AGENT_KIT_SETTINGS, else ~/.config/agent-kit/settings.json) has "thread_handoff": true (JSON true),
# T3CODE_THREAD_ID is non-empty and AGENT_KIT_LOOP is not 1. It prints nothing on stdout. No file, no key and false end in exit 1 with
# nothing on stderr; a file that is no JSON object, or any other value (the string "true" too), ends in exit 1 with one stderr line
# that starts `thread-handoff:`. It works outside a git repo.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_APPLIES=0
readonly EXIT_NO=1
readonly EXIT_USAGE=2
readonly SHIFT_LABEL_AND_WANT=2
readonly THREAD_ID=t3-thread-1
readonly TOOL_NAME=thread-handoff
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset T3CODE_THREAD_ID AGENT_KIT_LOOP AGENT_KIT_SETTINGS
th="$src/kit/bin/stages/thread-handoff"

# Red until the tool exists: stop here rather than print a failure for every check below.
[ -x "$th" ] || { echo "  kit/bin/stages/thread-handoff is missing or not executable"; exit 1; }

plain="$tmp/plain"; mkdir -p "$plain"   # not a git repo
settings="$tmp/settings.json"

# run LABEL WANT-EXIT [ENV...]: runs the tool in $plain; $out is stdout, $err is stderr, $rc the exit code
run() {
  local l="$1" want="$2"; shift "$SHIFT_LABEL_AND_WANT"
  out="$(cd "$plain" && env "$@" "$th" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"
  check "$l" "$want" "$rc"
  [ -z "$out" ] || { echo "  $l: stdout must stay empty, got '$out'"; fails=$((fails+1)); }
}
silent() { [ -z "$err" ] || { echo "  $1: stderr must stay empty, got '$err'"; fails=$((fails+1)); }; }
one_line() {   # one_line LABEL: exactly one stderr line, starting `thread-handoff:`
  case "$err" in "$TOOL_NAME:"*) ;; *) echo "  $1: stderr must start with '$TOOL_NAME:', got '$err'"; fails=$((fails+1)) ;; esac
  [ "$(printf '%s\n' "$err" | wc -l | tr -d ' ')" = 1 ] || { echo "  $1: stderr must be one line, got '$err'"; fails=$((fails+1)); }
}
on() { printf '%s\n' "$1" >"$settings"; }   # on JSON: the settings file

# --- applies --------------------------------------------------------------------------------------------------------------------
on '{"thread_handoff": true}'
run "true, in a thread" "$EXIT_APPLIES" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; silent "true, in a thread"
on '{"remove_finished_worktrees": "all", "thread_handoff": true}'
run "true beside other keys" "$EXIT_APPLIES" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; silent "true beside other keys"
on '{"thread_handoff": true}'
run "AGENT_KIT_LOOP=0 is not the loop" "$EXIT_APPLIES" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" AGENT_KIT_LOOP=0
run "an empty AGENT_KIT_LOOP is not the loop" "$EXIT_APPLIES" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" AGENT_KIT_LOOP=
# the default file under HOME, with no AGENT_KIT_SETTINGS at all
mkdir -p "$HOME/.config/agent-kit"; printf '{"thread_handoff": true}\n' >"$HOME/.config/agent-kit/settings.json"
out="$(cd "$plain" && env -u AGENT_KIT_SETTINGS T3CODE_THREAD_ID="$THREAD_ID" "$th" 2>"$tmp/err")"; rc=$?
check "the default settings file under HOME" "$EXIT_APPLIES" "$rc"
rm -f "$HOME/.config/agent-kit/settings.json"
out="$(cd "$plain" && env -u AGENT_KIT_SETTINGS T3CODE_THREAD_ID="$THREAD_ID" "$th" 2>"$tmp/err")"; rc=$?
check "no variable and no file under HOME" "$EXIT_NO" "$rc"; [ -z "$out" ] && [ ! -s "$tmp/err" ] || { echo "  no file under HOME: want silence"; fails=$((fails+1)); }
# inside a git repo, as the stages run it
git init -q -b main "$tmp/repo"; on '{"thread_handoff": true}'
out="$(cd "$tmp/repo" && env AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" "$th" 2>&1)"; rc=$?
check "inside a git repo" "$EXIT_APPLIES" "$rc"; [ -z "$out" ] || { echo "  inside a git repo: want no output, got '$out'"; fails=$((fails+1)); }

# --- does not apply, silently ---------------------------------------------------------------------------------------------------
on '{"thread_handoff": true}'
run "no T3CODE_THREAD_ID" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings"
run "an empty T3CODE_THREAD_ID" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID=
run "AGENT_KIT_LOOP=1" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" AGENT_KIT_LOOP=1
on '{"thread_handoff": false}'
run "false" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; silent "false"
on '{"remove_finished_worktrees": "all"}'
run "no key" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; silent "no key"
rm -f "$settings"
run "no file" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; silent "no file"
run "no file, no thread" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings"; silent "no file, no thread"

# --- a setting that cannot be read, or has another value: exit 1 and one line on stderr ---------------------------------------------
for body in '"true"' '1' '0' 'null' '"on"' '"yes"' '[true]' '{}' '"false"'; do
  on "{\"thread_handoff\": $body}"
  run "value $body: one stderr line" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; one_line "value $body"
done
for body in 'not json' '[]' '"text"' 'true' 'false' 'null' '{"thread_handoff": true'; do
  on "$body"
  run "file [$body]" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; one_line "file [$body]"
done
: >"$settings"
run "an empty file" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; one_line "an empty file"
rm -f "$settings"; mkdir "$tmp/settings-dir"
run "a folder in place of the file" "$EXIT_NO" AGENT_KIT_SETTINGS="$tmp/settings-dir" T3CODE_THREAD_ID="$THREAD_ID"; one_line "a folder in place of the file"
# a broken file, but not in a thread: nothing to say that matters here, only the exit code is fixed
on 'not json'
run "a broken file, loop session" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" AGENT_KIT_LOOP=1

# --- usage ----------------------------------------------------------------------------------------------------------------------------
on '{"thread_handoff": true}'
out="$(cd "$plain" && env AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" "$th" extra 2>"$tmp/err")"; rc=$?
check "an argument is a usage error" "$EXIT_USAGE" "$rc"
case "$(cat "$tmp/err")" in "$TOOL_NAME:"*) ;; *) echo "  an argument: stderr must start with '$TOOL_NAME:', got '$(cat "$tmp/err")'"; fails=$((fails+1)) ;; esac
out="$(cd "$plain" && env AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" "$th" -h 2>"$tmp/err")"; rc=$?
check "-h" 0 "$rc"; contains "-h prints the header" "$TOOL_NAME" "$out"
out="$(cd "$plain" && env AGENT_KIT_SETTINGS="$settings" "$th" --help 2>"$tmp/err")"; rc=$?
check "--help, no thread" 0 "$rc"; contains "--help prints the header" "$TOOL_NAME" "$out"

[ "$fails" = 0 ] && echo "thread-handoff: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
