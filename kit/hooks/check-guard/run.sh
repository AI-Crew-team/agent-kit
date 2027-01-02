#!/usr/bin/env bash
# check-guard: where the pipeline is the project's check (`check_pipeline`, kit/docs/check-pipeline.md), deny a command that
# starts the full check on this computer; say nothing otherwise. Registered on PreToolUse for Bash, in every project. The
# pipeline runs the same check on another machine for the same commit, so a run here is the same work twice.
#
# Denied, in command position only: the adapter's `check`, a part's `check` and each command under `check_pipeline.local`, read
# the way bash would (../../bin/checks/full-check.pl): behind env, nice, timeout and other prefixes, in bash -c, eval, a
# subshell, after `cd` and however a package script is written (`pnpm check`, `npm run check`, `pnpm -C web check`).
# Silent: everything in a project without the setting; a command that names an existing test file or a test filter after the
# check's words (`pnpm test src/a.spec.ts`, not for make, task or a script file); text that only mentions the check; the kit's own tools, which answer for
# themselves. A script file that runs the check inside is not read: name its command under `check_pipeline.local`.
# It has no switch. The setting is read from the development branch on origin as last fetched, so neither an edit here nor a
# branch turns the refusal off: the project's owner does, by merging a change of agent-kit.json.
# Each deny is appended to $AGENT_KIT_CHECK_GUARD_LOG (default ~/.local/state/agent-kit/check-guard.jsonl).
# The check runs under a deadline (../push-guard/guard.sh). When it does
# not finish or a program in it fails, a project whose own agent-kit.json has the setting gets a deny that says to run the
# command again; any other project gets silence, since it has nothing to guard. No jq, perl or git: no output, exit 0.
# Works with bash 3.2.

HERE="${BASH_SOURCE[0]%/*}"
[ "$HERE" != "${BASH_SOURCE[0]}" ] || HERE=.
case "$HERE" in /*) ;; *) HERE="$PWD/$HERE" ;; esac
readonly HERE
# First, so that the deadline counts from the start.
# shellcheck source=../push-guard/guard.sh
source "$HERE/../push-guard/guard.sh" || exit 0

readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly CHECKS="$HERE/../../bin/checks"
readonly READER="$CHECKS/full-check.pl"
readonly PIPELINE="$CHECKS/check-pipeline"
readonly ADAPTER=agent-kit.json SETTING='"check_pipeline"'
readonly LOG_DEFAULT_REL=.local/state/agent-kit/check-guard.jsonl
readonly LOG_UMASK=077
readonly LOG_COMMAND_CHARS=200
readonly UNIT_SEP=$'\x1f'
# shellcheck disable=SC2016  # jq variables
readonly PAYLOAD_JQ='fromjson? | objects | select(.tool_name == "Bash") | . as $p | ($p.tool_input | objects | .command | strings) as $cmd
  | [(($p.cwd | strings) // ""), $cmd] | join("\u001f")'

# The full check of a command: prints the deny, or nothing. It ends with status 0 only with a verdict (guard.sh).
check() {
  local fields cmd="" cwd="" dirs dir top tops=$'\n' full hit=""
  guard_rest || exit 1
  fields="$(jq -Rsr "$PAYLOAD_JQ" <<<"$GUARD_PAYLOAD")" || exit 1
  IFS="$UNIT_SEP" read -r -d '' cwd cmd <<<"$fields"
  [ -n "$cmd" ] || return 0
  [ -d "$cwd" ] || cwd="$PWD"
  dirs="$(FC_CMD="$cmd" FC_DIR="$cwd" perl "$READER" dirs)" || exit 1
  while IFS= read -r dir; do
    [ -n "$dir" ] && [ -d "$dir" ] && cd "$dir" || continue
    top="$(git rev-parse --show-toplevel)" || continue
    [[ "$tops" != *$'\n'"$top"$'\n'* ]] || continue   # each repository once: its check may run in several folders
    tops+="$top"$'\n'
    full="$(bash "$PIPELINE" refused)" || continue
    hit="$(FC_CMD="$cmd" FC_DIR="$cwd" FC_ROOT="$top" FC_FULL="$full" perl "$READER" match)" || exit 1
    [ -z "$hit" ] || break
  done <<<"$dirs"
  [ -n "$hit" ] || return 0
  hit="${hit:0:LOG_COMMAND_CHARS}"

  local reason="check-guard: this runs the project's full check ($hit), and its pipeline runs that on another machine, so it does not start here. While you work, test what you changed: kit-bin/checks/check-changed HEAD --base <the branch you started from>, or one test file by its path. For the result of the whole check, push the branch, open its request and wait for the pipeline (kit-bin/host/cr-watch); kit-bin/checks/check-commit <commit> reads it."
  local log="${AGENT_KIT_CHECK_GUARD_LOG:-$HOME/$LOG_DEFAULT_REL}"
  if mkdir -p "$(dirname "$log")"; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$cwd" --arg c "${cmd:0:LOG_COMMAND_CHARS}" --arg r "$hit" \
      '{ts: $ts, cwd: $cwd, command: $c, check: $r}' >>"$log") || true
  fi
  jq -nc --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

# own_setting: the agent-kit.json of the folder the hook runs in, or one above it, has the setting. Builtins only.
own_setting() {
  local dir="$PWD" text
  while [ -n "$dir" ]; do
    if [ -f "$dir/$ADAPTER" ]; then text="$(<"$dir/$ADAPTER")"; [[ "$text" == *"$SETTING"* ]]; return; fi
    dir="${dir%/*}"
  done
  return 1
}

main() {
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 && command -v git >/dev/null 2>&1 || return 0
  guard_read
  [ -n "$GUARD_PAYLOAD" ] || return 0
  guard_command
  [ "$?" -ne "$GUARD_RC_NONE" ] || return 0
  guard_run check || { own_setting && guard_deny "check-guard: $GUARD_FAILED"; }
}

main 2>/dev/null || true
exit 0
