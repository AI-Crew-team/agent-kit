#!/usr/bin/env bash
# kit/bin/stages/thread-handoff: does the thread handoff apply here? Exit 0 = applies, 1 = does not, 2 = usage error. It applies when
# the machine settings file ($AGENT_KIT_SETTINGS, else ~/.config/agent-kit/settings.json) has "thread_handoff": true (JSON true),
# T3CODE_THREAD_ID is non-empty and AGENT_KIT_LOOP is not 1. It prints nothing on stdout. An undecided setting in a thread (no file, no
# key, a file that is no JSON object, any other value, the string "true" too) ends in exit 1 with one stderr line that starts
# `thread-handoff:`; false, a session outside T3 Code and the loop end in exit 1 with nothing on stderr. It works outside a git repo.
# `--set true|false` writes the key and keeps the rest of the file.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_APPLIES=0
readonly EXIT_NO=1
readonly EXIT_USAGE=2
readonly SHIFT_LABEL_AND_WANT=2
readonly THREAD_ID=t3-thread-1
readonly TOOL_NAME=thread-handoff
readonly NOT_SET="thread_handoff is not set"
readonly EXIT_NOT_WRITTEN=1
readonly PRIVATE_MODE=640
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset T3CODE_THREAD_ID AGENT_KIT_LOOP AGENT_KIT_SETTINGS
th="$src/kit/bin/stages/thread-handoff"

# Red until the tool exists: stop here rather than print a failure for every check below.
[ -x "$th" ] || { echo "  kit/bin/stages/thread-handoff is missing or not executable"; exit 1; }

plain="$tmp/plain"; mkdir -p "$plain"   # not a git repo
settings="$tmp/settings.json"

# run LABEL WANT-EXIT [ENV...] [$th ARG...]: runs the tool in $plain; $out is stdout, $err is stderr, $rc the exit code
run() {
  local l="$1" want="$2"; shift "$SHIFT_LABEL_AND_WANT"
  case " $* " in *" $th "*) ;; *) set -- "$@" "$th" ;; esac
  out="$(cd "$plain" && env "$@" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"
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
check "no variable and no file under HOME" "$EXIT_NO" "$rc"; contains "no file under HOME: names the setting" "$NOT_SET" "$(cat "$tmp/err")"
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

# --- never set: exit 1, and one stderr line that says so and how to set it ------------------------------------------------------------
undecided() {   # undecided LABEL: the line of a setting nobody decided, with both commands
  one_line "$1"; contains "$1: says it is not set" "$NOT_SET" "$err"
  contains "$1: the command that turns it on" "$th --set true" "$err"; contains "$1: the command that keeps it off" "--set false" "$err"
}
on '{"remove_finished_worktrees": "all"}'
run "no key" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; undecided "no key"
rm -f "$settings"
run "no file" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; undecided "no file"

# --- outside T3 Code and in a loop nothing is said, whatever the file holds -------------------------------------------------------------
for body in "" '{}' '{"thread_handoff": true}' '{"thread_handoff": false}' '{"thread_handoff": "on"}' 'not json'; do
  if [ -n "$body" ]; then on "$body"; else rm -f "$settings"; fi
  run "outside T3 Code [$body]" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings"; silent "outside T3 Code [$body]"
  run "in a loop [$body]" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" AGENT_KIT_LOOP=1; silent "in a loop [$body]"
done

# --- a setting that cannot be read, or has another value: exit 1 and one line on stderr ---------------------------------------------
for body in '"true"' '1' '0' 'null' '"on"' '"yes"' '[true]' '{}' '"false"'; do
  on "{\"thread_handoff\": $body}"
  run "value $body: one stderr line" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; one_line "value $body"
done
for body in 'not json' '[]' '"text"' 'true' 'false' 'null' '{"thread_handoff": true' '{} {}'; do
  on "$body"
  run "file [$body]" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; one_line "file [$body]"
done
: >"$settings"
run "an empty file" "$EXIT_NO" AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID"; one_line "an empty file"
rm -f "$settings"; mkdir "$tmp/settings-dir"
run "a folder in place of the file" "$EXIT_NO" AGENT_KIT_SETTINGS="$tmp/settings-dir" T3CODE_THREAD_ID="$THREAD_ID"; one_line "a folder in place of the file"

# --- --set: writes the key, keeps the rest --------------------------------------------------------------------------------------------
set_to() { run "$1" "$2" AGENT_KIT_SETTINGS="$3" "$th" --set "$4"; }   # set_to LABEL WANT-EXIT FILE VALUE
new="$tmp/new/folder/settings.json"
set_to "set, no file and no folder" 0 "$new" true; check "set, no file: the content" '{"thread_handoff":true}' "$(jq -c . "$new")"
run "a machine that was set applies" "$EXIT_APPLIES" AGENT_KIT_SETTINGS="$new" T3CODE_THREAD_ID="$THREAD_ID"
set_to "set again to false" 0 "$new" false; check "set again: the content" '{"thread_handoff":false}' "$(jq -c . "$new")"
run "a machine set to false is quiet" "$EXIT_NO" AGENT_KIT_SETTINGS="$new" T3CODE_THREAD_ID="$THREAD_ID"; silent "a machine set to false"
on '{"push_guard_off_in": ["~/notes"], "thread_handoff": "on", "own": {"a": [1, null]}}'; chmod "$PRIVATE_MODE" "$settings"
set_to "set beside other keys" 0 "$settings" true
check "set beside other keys: the rest stays" '{"push_guard_off_in":["~/notes"],"thread_handoff":true,"own":{"a":[1,null]}}' "$(jq -c . "$settings")"
[ -n "$(find "$settings" -perm "$PRIVATE_MODE")" ] || { echo "  set: the file's mode changed"; fails=$((fails+1)); }
mkdir "$tmp/dotfiles"; printf '{"own": 1}\n' >"$tmp/dotfiles/machine.json"; ln -s dotfiles/machine.json "$tmp/link.json"
set_to "set through a symlink" 0 "$tmp/link.json" true
[ -L "$tmp/link.json" ] || { echo "  set through a symlink: the link is gone"; fails=$((fails+1)); }
check "set through a symlink: the target" '{"own":1,"thread_handoff":true}' "$(jq -c . "$tmp/dotfiles/machine.json")"
check "set leaves no other file" "machine.json" "$(cd "$tmp/dotfiles" && printf '%s\n' * .[!.]* | grep -v '[*]')"
# a file it cannot take over stays as it is
for body in 'not json' '[]' 'true' '{"thread_handoff": true' '{} {}' ''; do
  on "$body"; cp "$settings" "$tmp/before"
  set_to "set, file [$body]" "$EXIT_NOT_WRITTEN" "$settings" true; one_line "set, file [$body]"
  cmp -s "$settings" "$tmp/before" || { echo "  set, file [$body]: the file changed"; fails=$((fails+1)); }
done
ln -s nowhere.json "$tmp/dangling.json"
set_to "set, a link to nothing" "$EXIT_NOT_WRITTEN" "$tmp/dangling.json" true; one_line "set, a link to nothing"
set_to "set, a folder" "$EXIT_NOT_WRITTEN" "$tmp/settings-dir" true; one_line "set, a folder"
set_to "set, a folder that cannot be made" "$EXIT_NOT_WRITTEN" "$settings/below/settings.json" true; one_line "set, a folder that cannot be made"

# --- usage ----------------------------------------------------------------------------------------------------------------------------
on '{"thread_handoff": true}'
out="$(cd "$plain" && env AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" "$th" extra 2>"$tmp/err")"; rc=$?
check "an argument is a usage error" "$EXIT_USAGE" "$rc"
case "$(cat "$tmp/err")" in "$TOOL_NAME:"*) ;; *) echo "  an argument: stderr must start with '$TOOL_NAME:', got '$(cat "$tmp/err")'"; fails=$((fails+1)) ;; esac
cp "$settings" "$tmp/before"
for value in yes "" 1; do set_to "set to [$value] is a usage error" "$EXIT_USAGE" "$settings" "$value"; one_line "set to [$value]"; done
run "set without a value is a usage error" "$EXIT_USAGE" AGENT_KIT_SETTINGS="$settings" "$th" --set; one_line "set without a value"
cmp -s "$settings" "$tmp/before" || { echo "  a usage error changed the file"; fails=$((fails+1)); }
out="$(cd "$plain" && env AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" "$th" -h 2>"$tmp/err")"; rc=$?
check "-h" 0 "$rc"; contains "-h prints the header" "$TOOL_NAME" "$out"
out="$(cd "$plain" && env AGENT_KIT_SETTINGS="$settings" "$th" --help 2>"$tmp/err")"; rc=$?
check "--help, no thread" 0 "$rc"; contains "--help prints the header" "$TOOL_NAME" "$out"

# --- a marked branch (stages/loop-branch) is the loop: exit 1 and silent, decided or not ----------------------------------------
lb="$src/kit/bin/stages/loop-branch"
if [ -x "$lb" ]; then
  marked="$tmp/marked"; git init -q -b main "$marked"
  git -C "$marked" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m one
  git -C "$marked" switch -q -c loop-work
  (cd "$marked" && "$lb" add loop-work >/dev/null 2>&1) || { echo "  loop-branch add failed"; fails=$((fails+1)); }
  for body in '{"thread_handoff": true}' '{}' ""; do
    if [ -n "$body" ]; then on "$body"; else rm -f "$settings"; fi
    out="$(cd "$marked" && env AGENT_KIT_SETTINGS="$settings" T3CODE_THREAD_ID="$THREAD_ID" "$th" 2>"$tmp/err")"; rc=$?; err="$(cat "$tmp/err")"
    check "marked branch [$body]" "$EXIT_NO" "$rc"; silent "marked branch [$body]"
  done
else
  echo "  marked branch: kit/bin/stages/loop-branch is missing"; fails=$((fails+1))
fi

[ "$fails" = 0 ] && echo "thread-handoff: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
