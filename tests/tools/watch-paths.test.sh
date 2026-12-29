#!/usr/bin/env bash
# The watch hook reads $AGENT_KIT_WATCH_PATHS, else $BRAIN_DIR/hooks/watch-paths.txt, and nothing else: a folder named by
# BRAIN_PRIVATE_DIR (the retired private layer) is never read. Runs kit/hooks/watch/run.sh the way kit/hooks/watch/test.sh
# does; never touches the real log.
# shellcheck disable=SC2088  # a literal ~ in the list files is the point
source "$(dirname "$0")/../lib/lib.sh"
hook="$src/kit/hooks/watch/run.sh"
tmp="$(mktemp -d)"; trap 'rm -rf "${tmp:?}"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_WATCH_LOG="$tmp/state/watch.jsonl"
unset AGENT_KIT_WATCH_PATHS
b="$tmp/brain"; v="$tmp/other"; mkdir -p "$b/hooks" "$v/hooks"

# hit LABEL WANT(yes|no) FILE: one Read of FILE through the hook with the current environment.
hit() {
  local label="$1" want="$2" file="$3" before=0 after=0 got=no
  [ -f "$AGENT_KIT_WATCH_LOG" ] && before="$(wc -l <"$AGENT_KIT_WATCH_LOG" | tr -d ' ')"
  jq -nc --arg f "$file" '{session_id: "s1", cwd: "/w", hook_event_name: "PreToolUse", tool_use_id: "t", tool_name: "Read", tool_input: {file_path: $f}}' | bash "$hook" >/dev/null 2>&1
  [ -f "$AGENT_KIT_WATCH_LOG" ] && after="$(wc -l <"$AGENT_KIT_WATCH_LOG" | tr -d ' ')"
  if [ "$after" -gt "$before" ] && tail -1 "$AGENT_KIT_WATCH_LOG" | jq -e '.rules | index("secret-path")' >/dev/null; then got=yes; fi
  [ "$got" = "$want" ] || { echo "  $label: want $want, got $got"; fails=$((fails+1)); }
}

printf '# brain\n~/.brainapp/*\n' >"$b/hooks/watch-paths.txt"
printf '# other folder\n~/.otherapp/*\n' >"$v/hooks/watch-paths.txt"
export BRAIN_DIR="$b"
hit "brain line" yes "$HOME/.brainapp/x"
hit "unlisted path" no "$HOME/.unlisted/x"

# BRAIN_PRIVATE_DIR is ignored: its list does not count, whether or not a brain is set.
export BRAIN_PRIVATE_DIR="$v"
hit "brain line, variable set" yes "$HOME/.brainapp/x"
hit "list of BRAIN_PRIVATE_DIR ignored" no "$HOME/.otherapp/x"
export BRAIN_DIR=""
hit "no brain, list of BRAIN_PRIVATE_DIR ignored" no "$HOME/.otherapp/x"
unset BRAIN_PRIVATE_DIR
export BRAIN_DIR="$b"

# An exclusion in the ignored list does not apply to the brain's include.
printf '~/.myapp/*\n' >"$b/hooks/watch-paths.txt"
printf '!~/.myapp/checks/*\n' >"$v/hooks/watch-paths.txt"
export BRAIN_PRIVATE_DIR="$v"
hit "exclusion in the ignored list does not apply" yes "$HOME/.myapp/checks/x"
unset BRAIN_PRIVATE_DIR

# AGENT_KIT_WATCH_PATHS still replaces the brain's list.
printf '~/.override/*\n' >"$tmp/override.txt"
printf '~/.brainapp/*\n' >"$b/hooks/watch-paths.txt"
export AGENT_KIT_WATCH_PATHS="$tmp/override.txt"
hit "override list" yes "$HOME/.override/x"
hit "override hides the brain list" no "$HOME/.brainapp/x"
unset AGENT_KIT_WATCH_PATHS

# The hook's own source no longer names the variable.
! grep -q 'BRAIN_PRIVATE_DIR' "$hook" || { echo "  kit/hooks/watch/run.sh still names BRAIN_PRIVATE_DIR"; fails=$((fails+1)); }

exit "$fails"
