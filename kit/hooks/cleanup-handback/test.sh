#!/usr/bin/env bash
# Tests for the cleanup-handback hook: a Stop hook that blocks once when the last message hands the owner a `!` command that
# removes temp folders or a worktree, so the agent cleans up itself. Feed it Stop JSON, read the block.
# Run directly or through kit/bin/doctor. Exit code = number of failures.
#
# The contract:
#  - Blocks ({"decision":"block","reason":...}) when a line of last_assistant_message starts with `!` (after spaces, a list mark or
#    backticks) and holds, in command position, an `rm` aimed under /tmp, /private/tmp, /var/folders, /private/var/folders or in a
#    `scratchpad` folder (also after `cd` to one), or a `git ... worktree remove`.
#  - The reason names kit-bin/stages/scratch-clean and kit-bin/landing/sweep --landed, tells the agent to clean it itself and send the
#    reply again without the command and without a word about leftovers, and to send it unchanged when the owner asked for that command.
#  - Silent when stop_hook_active is true, on bad JSON, with AGENT_KIT_CLEANUP_HANDBACK=off, and for a kill, a docker command, a git
#    push, an rm elsewhere, or prose that only mentions such a command.
#  - Each block is one line in ~/.local/state/agent-kit/cleanup-handback.jsonl, without the reply's text.
# The commands are literal text: $PWD and ~ stay unexpanded on purpose.
# shellcheck disable=SC2016,SC2088
set -uo pipefail
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done
here="$(cd "$(dirname "$0")" && pwd)"
hook="$here/run.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset AGENT_KIT_CLEANUP_HANDBACK
readonly LOG_REL=.local/state/agent-kit/cleanup-handback.jsonl
readonly JSON_ARRAY="[]" JSON_NUMBER_MESSAGE='{"last_assistant_message": []}'
readonly SECRET_WORD=zebra-unique-marker
readonly WANT_LOG_LINES=1 ARGS_WITH_RAW=3 PID_ONE=26044 PID_TWO=48213
log="$HOME/$LOG_REL"
fails=0
[ -f "$hook" ] || { echo "  the hook does not exist: $hook"; fails=$((fails + 1)); }

# run MESSAGE [ACTIVE] [RAW]: prints the hook's stdout; checks exit 0. RAW replaces the whole input.
run() {
  local input out rc
  if [ $# -ge $ARGS_WITH_RAW ]; then input="$3"
  else input="$(jq -nc --arg m "$1" --argjson a "${2:-false}" '{hook_event_name: "Stop", stop_hook_active: $a, last_assistant_message: $m}')"; fi
  out="$(bash "$hook" 2>/dev/null < <(printf '%s' "$input"))"; rc=$?   # no pipe: the hook may end without reading
  [ "$rc" = 0 ] || { echo "  exit $rc for: $1"; fails=$((fails + 1)); }
  printf '%s' "$out"
}
reply() { printf 'Done, the change is in.\n\n%s\n\nAnything else?' "$1"; }   # reply COMMAND-LINE: a message around one line
blocks() {   # blocks LABEL LINE: the hook blocks a reply holding LINE
  local out; out="$(run "$(reply "$2")")"
  [ "$(jq -r '.decision // ""' <<<"$out" 2>/dev/null)" = block ] || { echo "  $1: want a block, got '${out:-nothing}'"; fails=$((fails + 1)); }
}
passes() {   # passes LABEL LINE: no output
  local out; out="$(run "$(reply "$2")")"
  [ -z "$out" ] || { echo "  $1: want no output, got $out"; fails=$((fails + 1)); }
}

# The harness's real cases: all block.
blocks "rm -rf in the scratchpad" '! rm -rf /private/tmp/claude-501/x/scratchpad/copy'
blocks "the same inside backticks" '`! rm -rf /private/tmp/claude-501/x/scratchpad/copy`'
blocks "rm -r in /tmp, no space after the bang" '!rm -r /tmp/probe'
blocks "cd to a scratchpad, then rm" '! cd /private/tmp/claude-501/x/scratchpad && rm -rf h-old h-new'
blocks "kill, then cd and rm under var/folders" "! kill $PID_ONE; cd /private/var/folders/2/T && rm -rf tmp.a"
blocks "/bin/rm with a brace list" '! /bin/rm /tmp/claude-501/{a.swift,b.png}'
blocks "git -C worktree remove" '! git -C /p worktree remove --force /p/.worktrees/x'
blocks "a loop of worktree remove" '! cd /p/.worktrees && for w in a b; do git worktree remove "$PWD/$w"; done'

# More shapes of the same rule.
blocks "a list mark before the bang" '- ! rm -rf /tmp/probe'
blocks "an asterisk list mark" '* ! rm -rf /tmp/probe'
blocks "indented" '    ! rm -rf /tmp/probe'
blocks "a numbered list" '1. `! rm -rf /tmp/probe`'
blocks "/private/tmp" '! rm -rf /private/tmp/probe'
blocks "/var/folders" '! rm -rf /var/folders/zz/T/probe'
blocks "a scratchpad folder anywhere" '! rm -rf /work/app/scratchpad/old'
blocks "a relative path after cd into /tmp" '! cd /tmp && rm -rf probe'
blocks "worktree remove with no -C" '! git worktree remove /p/.worktrees/x'
blocks "rm after another command with &&" '! pkill -f x && rm -rf /tmp/probe'
blocks "the message holds two lines, the second one is the command" "$(printf 'First the plan:\n! rm -rf /tmp/probe')"

# The block names the two scripts, says to clean up itself and to resend without the command.
out="$(run "$(reply '! rm -rf /tmp/probe')")"
reason="$(jq -r '.reason // ""' <<<"$out" 2>/dev/null)"
for want in 'kit-bin/stages/scratch-clean' 'kit-bin/landing/sweep --landed'; do
  case "$reason" in *"$want"*) ;; *) echo "  reason lacks '$want': $reason"; fails=$((fails + 1)) ;; esac
done
grep -Eiq 'unchanged|as it is|as is' <<<"$reason" || { echo "  reason does not say to send the reply unchanged when the owner asked for the command: $reason"; fails=$((fails + 1)); }
grep -Eiq 'without the command' <<<"$reason" || { echo "  reason does not say to send the reply again without the command: $reason"; fails=$((fails + 1)); }
grep -Eiq 'leftover' <<<"$reason" || { echo "  reason does not mention leftovers: $reason"; fails=$((fails + 1)); }
grep -Eiq 'yourself|clean' <<<"$reason" || { echo "  reason does not tell the agent to clean up itself: $reason"; fails=$((fails + 1)); }
[ "$(printf '%s' "$out" | wc -l | tr -d ' ')" = 0 ] || { echo "  the block is more than one line of JSON"; fails=$((fails + 1)); }

# Passes.
passes "git push" '! git push origin main'
passes "kill by PID" "! kill $PID_TWO"
passes "docker rm" '! docker rm -f abc'
passes "rm in Downloads" '! rm ~/Downloads/a.zip'
passes "rm in the project" '! rm -rf /work/app/dist'
passes "rm of a relative path" '! rm -rf build'
passes "worktree list" '! git worktree list'
passes "ls of a temp folder" '! ls /tmp/claude-501'
passes "cd to a scratchpad and no rm" '! cd /private/tmp/claude-501/x/scratchpad && ls'
passes "echo of an rm" '! echo rm -rf /tmp/probe'
passes "a temp folder named in an argument of another command" '! git commit -m "rm -rf /tmp/probe"'
passes "prose naming the command" 'I ran rm -rf /tmp/x myself and it is gone.'
passes "prose with a backtick span" 'The old copy at `rm -rf /tmp/x` was removed by the script.'
passes "a command without the bang" 'rm -rf /tmp/x'
passes "a code line with the dollar prompt" '$ rm -rf /tmp/x'
passes "a bang inside prose" 'Run it again, it works! rm is not needed.'
passes "git worktree add" '! git worktree add /p/.worktrees/y'
out="$(run '')"; [ -z "$out" ] || { echo "  empty message: want nothing, got $out"; fails=$((fails + 1)); }

# stop_hook_active: the second try says nothing, so it never loops.
out="$(run "$(reply '! rm -rf /tmp/probe')" true)"
[ -z "$out" ] || { echo "  stop_hook_active: want no output, got $out"; fails=$((fails + 1)); }

# Bad input fails open: no output, exit 0.
for bad in 'not json' "$JSON_ARRAY" "$JSON_NUMBER_MESSAGE" ''; do
  out="$(run bad false "$bad")"; [ -z "$out" ] || { echo "  input '$bad': want no output, got $out"; fails=$((fails + 1)); }
done

# The off switch.
out="$(AGENT_KIT_CLEANUP_HANDBACK=off run "$(reply '! rm -rf /tmp/probe')")"
[ -z "$out" ] || { echo "  off: want no output, got $out"; fails=$((fails + 1)); }

# The log: one line per block, no reply text, nothing for a pass.
rm -rf "$HOME/.local"
run "$(reply '! rm -rf /tmp/probe')" >/dev/null
run "$(reply "! kill $PID_TWO")" >/dev/null
run "$(reply '! rm -rf /tmp/probe')" true >/dev/null
AGENT_KIT_CLEANUP_HANDBACK=off run "$(reply '! rm -rf /tmp/probe')" >/dev/null
if [ -f "$log" ]; then
  [ "$(wc -l <"$log" | tr -d ' ')" = "$WANT_LOG_LINES" ] || { echo "  log: want $WANT_LOG_LINES line after one block, got $(wc -l <"$log" | tr -d ' ')"; fails=$((fails + 1)); }
  jq -e . "$log" >/dev/null 2>&1 || { echo "  log: a line is not JSON"; fails=$((fails + 1)); }
else echo "  log: $log does not exist after a block"; fails=$((fails + 1)); fi
rm -rf "$HOME/.local"
run "$(printf 'Note %s.\n! rm -rf /tmp/probe' "$SECRET_WORD")" >/dev/null
if [ -f "$log" ]; then
  ! grep -q "$SECRET_WORD" "$log" || { echo "  log: holds the reply's text"; fails=$((fails + 1)); }
  ! grep -q 'rm -rf' "$log" || { echo "  log: holds the reply's command"; fails=$((fails + 1)); }
else echo "  log: $log does not exist after a block"; fails=$((fails + 1)); fi

[ "$fails" = 0 ] && echo "cleanup-handback: all tests pass"
exit "$fails"
