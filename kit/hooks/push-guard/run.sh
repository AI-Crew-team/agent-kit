#!/usr/bin/env bash
# push-guard: deny a `git push` whose target is a long-lived branch; say nothing otherwise.
# Registered on PreToolUse for Bash, in every project, with or without agent-kit.json. On short-lived branches
# agents commit on their own, and push and open pull requests when the user or the user's rules say so; the one thing they never
# do is push straight to a long-lived branch. It never answers "allow": auto mode's own review still sees every push.
#
# Long-lived: main, master, develop, dev, release, release/*, production, prod, staging, every
# environments.<env>.branch and the `base` of the project adapter, and the remote's default branch when
# refs/remotes/<remote>/HEAD names it. pushes.pl, next to this file, reads the command the way bash would and works out
# each push's real targets (refspecs, the current branch with its upstream and push.default, remote.<name>.push,
# --delete, --all, --mirror, git -C, cd, bash -c and the rest). A push whose target it cannot work out is denied with a
# reason that asks for an explicit `git push <remote> <branch>`.
# One exception: a non-forced push of the adapter's environments.dev.branch, while the owner's latest message approves
# it with "merge" or an explicit delivery (owner_said_merge in kit/bin/lib.sh, the merge-word hook's reading: no question,
# negation, quotation or earlier consent). /playtest step 8 lands on that word and
# then pushes the dev branch. No adapter or no environments.dev.branch: no exception.
# A message that names an item ("merge #5") opens that push for that item only: of the commits the push adds to
# the remote's dev branch, at least one has a `Refs:` trailer, and each that has one lists a named item. Commits the hook
# cannot work out (no tracking ref) are a deny, and so is a line that holds anything but literal `cd`s and that one push
# (alone.pl says why). A bare "merge" opens the push whatever it holds.
# A push that creates a tag on the remote waits for the owner's word, on the tip of the production branch and holding the
# reviewed dev commit (tags.sh, which merge-word asks too). A bare "release" opens one version
# tag and nothing else. --tags, --follow-tags with an annotated tag to take along,
# a wildcard that can reach a tag, a moved or deleted tag, a tag made in the same line and a line that holds more than the
# push are refused. `tags/v1` and `heads/main` are read as git reads them: refs/tags/v1 and refs/heads/main.
# The owner can open the guard for a repository: push_guard_off_in in the machine settings file ($AGENT_KIT_SETTINGS,
# else ~/.config/agent-kit/settings.json), a list of top folders of git working trees (absolute or ~/...), each standing
# for that whole repository. A line passes with no output and no log line, whatever it pushes and wherever to, when it
# holds nothing but literal `cd`s and `git [-C <literal folder>] push ...`, and every push runs in a listed repository and
# takes no submodules along. Every other line is judged as without the key. A settings file inside the pushed repository
# or the session's opens nothing. kit/bin/open-repos.pl reads the list.
# The session's folder is the payload's cwd. A wrapper whose call names its own folder (command-guard) puts
# that one in cwd and the session's in session_cwd. Without a readable session folder (no existing absolute one, in a plain
# payload too) nothing opens.
# The key works wherever this hook runs: here, and through command-guard, which calls it.
# AGENT_KIT_PUSH_GUARD=off turns it off. Each deny is appended to $AGENT_KIT_PUSH_GUARD_LOG (default
# ~/.local/state/agent-kit/push-guard.jsonl). No jq, perl or git installed, or bad JSON, means no output and exit 0.
#
# A command without the word "push" in it ends in bash builtins (guard.sh, next to this file): no program is started. Else
# the check runs under a deadline counted from the hook's start: when it does not finish, or a program in it cannot start
# or fails, the hook answers with a deny that says to run the command again by itself. That deny is made with builtins and
# is not logged. AGENT_KIT_GUARD_DEADLINE: see guard.sh.

HERE="${BASH_SOURCE[0]%/*}"
[ "$HERE" != "${BASH_SOURCE[0]}" ] || HERE=.
case "$HERE" in /*) ;; *) HERE="$PWD/$HERE" ;; esac
readonly HERE
# First, so that the deadline counts from the start.
# shellcheck source=guard.sh
source "$HERE/guard.sh" || exit 0

readonly SWITCH_OFF=off
readonly SWITCH_ON=on
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly KIT_BIN_REL=../../bin
readonly SETTINGS_REL=landing/removal-setting.sh
readonly READER=pushes.pl
readonly OWNER_READER_REL=landing/owner-record.sh
readonly LOG_DEFAULT_REL=.local/state/agent-kit/push-guard.jsonl
readonly LOG_UMASK=077
readonly LOG_COMMAND_CHARS=200
readonly VERDICT_DENY=deny
readonly VERDICT_DEV=dev
readonly VERDICT_TAG=tag
readonly TAGS_LIB=tags.sh
readonly REQUEST_LIB=../merge-word/request.sh
readonly PRE_FILTER_WORD=push
readonly UNIT_SEP=$'\x1f'
# shellcheck disable=SC2016  # jq variables
readonly PAYLOAD_JQ='fromjson? | objects | select(.tool_name == "Bash") | . as $p | ($p.tool_input | objects | .command | strings) as $cmd
  | [(if $p | has("session_cwd") then "1" else "" end), (($p.session_cwd | strings) // ""),
     (($p.cwd | strings) // ""), (($p.transcript_path | strings) // ""), $cmd] | join("\u001f")'

# Exit 0 when another agent opened this Claude Code session in a terminal, so nothing typed in it is the owner's word.
from_agent() {
  # shellcheck source=../../bin/landing/owner-record.sh
  [ -f "$HERE/$KIT_BIN_REL/$OWNER_READER_REL" ] && source "$HERE/$KIT_BIN_REL/$OWNER_READER_REL" && claude_agent_above "$1"
}

# Prints why the first tag of RESULTS may not be published, nothing when every one may; exit 1 when it cannot be checked.
tag_verdict() {   # tag_verdict RESULTS TRANSCRIPT LIB
  local rows tag sha dir remote transcript="$2" why alone=""
  rows="$(jq -r --arg t "$VERDICT_TAG" 'select(.verdict == $t) | [.tag, .sha, .dir, .remote] | join("\u001f")' <<<"$1")" || return 1
  [ -n "$rows" ] || return 0
  # shellcheck source=../../bin/lib.sh
  source "$3" || return 1
  # shellcheck source=../merge-word/request.sh
  source "$HERE/$REQUEST_LIB" || return 1
  # shellcheck source=tags.sh
  source "$HERE/$TAGS_LIB" || return 1
  ! from_agent "$transcript" || transcript=""
  [[ "$rows" == *$'\n'* ]] || alone="$TAG_ALONE"
  while IFS="$UNIT_SEP" read -r tag sha dir remote; do
    why="$(tag_refusal "$dir" "$tag" "$sha" "$transcript" "$remote" "$alone")" || return 1
    [ -z "$why" ] || { printf 'push-guard: %s.' "$why"; return 0; }
  done <<<"$rows"
}

# The full check of a command the cheap test could not clear: prints the deny, or nothing. It ends with status 0 only with
# a verdict (guard.sh): a program that cannot run or fails ends it with another one.
check() {
  local fields cmd="" cwd="" transcript="" wrapped="" session_cwd=""
  guard_rest || exit 1
  fields="$(jq -Rsr "$PAYLOAD_JQ" <<<"$GUARD_PAYLOAD")" || exit 1
  IFS="$UNIT_SEP" read -r -d '' wrapped session_cwd cwd transcript cmd <<<"$fields"
  while [[ "$cmd" == *$'\n' ]]; do cmd="${cmd%$'\n'}"; done
  [ -n "$cmd" ] || return 0
  # A folder that is gone, or none: the check runs from / with the folder unknown, so a push of a named branch still shows.
  [ -d "$cwd" ] || { cwd=""; cd / || exit 1; }
  # pushes.pl reads a git that fails as "no repository".
  git --version >/dev/null 2>&1 || exit 1

  local lib="$HERE/$KIT_BIN_REL/lib.sh" results settings=""
  # No settings file named is no opened repository: the push is judged as without one.
  # shellcheck source=../../bin/landing/removal-setting.sh
  if [ -f "$HERE/$KIT_BIN_REL/$SETTINGS_REL" ] && source "$HERE/$KIT_BIN_REL/$SETTINGS_REL"; then settings="$(wt_settings_file)"; fi
  # Set only for a wrapper's payload: pushes.pl tells an empty session folder from none given.
  unset PG_SESSION_CWD
  [ -z "$wrapped" ] || export PG_SESSION_CWD="$session_cwd"
  results="$(PG_CMD="$cmd" PG_CWD="$cwd" PG_LIB="$lib" PG_SETTINGS="$settings" perl "$HERE/$READER")" || exit 1
  [ -n "$results" ] || return 0

  local hit item_reason="" tag_reason=""
  hit="$(jq -sc --arg d "$VERDICT_DENY" 'map(select(.verdict == $d)) | first // empty' <<<"$results")" || exit 1
  if [ -z "$hit" ]; then
    tag_reason="$(tag_verdict "$results" "$transcript" "$lib")" || exit 1
    [ -z "$tag_reason" ] || hit="$(jq -nc --arg r "$tag_reason" --argjson all "$(jq -sc . <<<"$results")" '{reason: $r, branch: "", hint: ($all | map(.hint // "") | first)}')"
  fi
  if [ -z "$hit" ]; then
    hit="$(jq -sc --arg d "$VERDICT_DEV" 'map(select(.verdict == $d)) | first // empty' <<<"$results")" || exit 1
    [ -n "$hit" ] || return 0
    local names; names="$(jq -r '.names // ""' <<<"$hit")" || names=""
    # shellcheck disable=SC2086  # the branch names are separate arguments
    # shellcheck source=../../bin/lib.sh
    local named
    # shellcheck disable=SC2086
    # shellcheck source=../../bin/lib.sh
    if [ -f "$lib" ] && source "$lib" && ! from_agent "$transcript" && named="$(owner_merge_items "$transcript" $names)"; then
      [ -n "$named" ] || return 0
      # The push stands alone, and at least one commit it adds has a Refs id, each such commit listing a named one.
      jq -se --arg d "$VERDICT_DEV" --arg named "$named" '($named | ascii_upcase | split("\n")) as $n
        | map(select(.verdict == $d)) | all(.alone and .commits != null and ([.commits[] | select(length > 0)]
          | length > 0 and all(any(.[]; ascii_upcase as $i | $n | index([$i]) != null))))' <<<"$results" >/dev/null 2>&1 && return 0
      local pushed; pushed="$(jq -sr '[.[].commits[]?[]] | unique | join(" ")' <<<"$results" 2>/dev/null)"
      item_reason="push-guard: the owner's latest message names item $(paste -sd ' ' - <<<"$named"), and this push of $(jq -r '.branch' <<<"$hit") ${pushed:+carries commits of item $pushed}"
      [ -n "$pushed" ] || item_reason="${item_reason}carries no commit whose Refs trailer the hook can read for it (none has one, the remote branch is not tracked, or the same command changes commits first)"
      item_reason="$item_reason. A push that holds only the named item passes, run as its own command. Otherwise tell the owner what it holds and wait for a bare \"merge\"."
      if [ "$(jq -r '.alone' <<<"$hit")" != true ]; then
        item_reason="push-guard: the owner's latest message names item $(paste -sd ' ' - <<<"$named"), and then the hook allows only the push on its own, with at most a \`cd <absolute or ./ path> &&\` before it: this command line holds more, so it cannot tell what would be pushed. Run \`git push <remote> $(jq -r '.branch' <<<"$hit")\` as a separate call, and anything else before it in its own call."
      fi
    fi
  fi

  local reason branch hint
  reason="$(jq -r '.reason' <<<"$hit")" || exit 1
  [ -z "$item_reason" ] || reason="$item_reason"
  # The form that passes, for a push that involves a repository the owner opened; else empty.
  hint="$(jq -r '.hint // ""' <<<"$hit")" || exit 1
  reason="$reason$hint"
  branch="$(jq -r '.branch' <<<"$hit")" || exit 1
  local log="${AGENT_KIT_PUSH_GUARD_LOG:-$HOME/$LOG_DEFAULT_REL}"
  if mkdir -p "$(dirname "$log")" 2>/dev/null; then
    (umask "$LOG_UMASK"; jq -nc --arg ts "$(date -u +%Y-%m-%dT%H:%M:%SZ)" --arg cwd "$cwd" --arg c "${cmd:0:LOG_COMMAND_CHARS}" --arg b "$branch" \
      '{ts: $ts, cwd: $cwd, command: $c, branch: $b}' >>"$log") 2>/dev/null || true
  fi
  jq -nc --arg r "$reason" '{hookSpecificOutput: {hookEventName: "PreToolUse", permissionDecision: "deny", permissionDecisionReason: $r}}'
}

main() {
  [ "${AGENT_KIT_PUSH_GUARD:-$SWITCH_ON}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 && command -v git >/dev/null 2>&1 || return 0
  guard_read
  [ -n "$GUARD_PAYLOAD" ] || return 0
  guard_says "$PRE_FILTER_WORD" || return 0
  guard_run check || guard_deny "push-guard: $GUARD_FAILED"
}

main 2>/dev/null || true
exit 0
