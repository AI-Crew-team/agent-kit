#!/usr/bin/env bash
# session-sweep: at session start, remove finished worktrees and merged branches in the background, so no session hands the owner a removal.
# Registered on SessionStart. Does nothing unless the machine settings ($AGENT_KIT_SETTINGS, else
# ~/.config/agent-kit/settings.json) leave `remove_finished_worktrees` or `remove_merged_branches` on, as sweep reads them
# (bin/landing/removal-setting.sh, which sweep sources too: no file, no key or "all"; "none", a file it cannot read or
# another value is off), and the session's folder is in a git repository with a main
# work tree. Then it starts `kit-bin/landing/sweep --landed` from the main folder, detached so that it outlives
# the session, with its output in ~/.local/state/agent-kit/session-sweep.log (one run's output, overwritten), and after it
# `kit-bin/stages/held purge` when that script exists. At most once an hour for each repository: the stamp is a file in
# <git common dir>/agent-kit/, taken before the start so that two sessions starting together run one sweep. A claim a killed run left
# behind (older than a minute) is taken over, so it never stops later sweeps. A stamp or claim from the future (the clock was set
# back) counts as old for the same reason.
# On Windows it does nothing: whether a process uses a worktree cannot be established, so none is removed.
# Prints nothing and returns at once; fails open (any error means exit 0). Off: AGENT_KIT_SESSION_SWEEP=off.
# The kit's scripts are found by the path of this file ($here/../../bin), as in the other hooks. Works with bash 3.2.

readonly SWITCH_OFF=off
readonly EXTRA_PATH=/opt/homebrew/bin:/usr/local/bin
readonly LOG_REL=.local/state/agent-kit/session-sweep.log
readonly STAMP_DIR=agent-kit
readonly STAMP_FILE=session-sweep.stamp
readonly CLAIM_DIR=session-sweep.claim
readonly MIN_INTERVAL_S=3600
readonly CLAIM_STALE_S=60
readonly MTIME_FIELD=9
readonly LIB_REL=bin/lib.sh
readonly SETTING_REL=bin/landing/removal-setting.sh
readonly HOOK_NAME=session-sweep
readonly SWEEP_REL=bin/landing/sweep
readonly HELD_REL=bin/stages/held
readonly SWEEP_ARG=--landed
readonly HELD_ARG=purge
readonly WORKTREE_PREFIX="worktree "
readonly BARE_MARK=bare
# The detached job: cd to the main folder, sweep, then purge the held folder when its script is there.
readonly JOB='cd "$1" || exit 0; "$2" "$3"; if [ -x "$4" ]; then "$4" "$5"; fi; exit 0'

# main_folder DIR: the main work tree of the repository DIR is in; fails for a bare repository or a plain folder.
main_folder() {
  local list first
  list="$(git -C "$1" worktree list --porcelain 2>/dev/null)" || return 1
  first="$(sed -n '1,/^$/p' <<<"$list")"
  grep -qx "$BARE_MARK" <<<"$first" && return 1
  sed -n "s/^$WORKTREE_PREFIX//p" <<<"$first" | head -n 1
}

# claim_taken CLAIM NOW: makes the claim folder; one that a killed run left, older than CLAIM_STALE_S, is replaced.
claim_taken() {
  local made
  mkdir "$1" 2>/dev/null && return 0
  made="$(perl -e '($p, $f) = @ARGV; print((stat $p)[$f] // "")' "$1" "$MTIME_FIELD" 2>/dev/null)"
  case "$made" in ''|*[!0-9]*) return 1 ;; esac
  [ $(($2 - made)) -gt "$CLAIM_STALE_S" ] || [ $((made - $2)) -gt "$CLAIM_STALE_S" ] || return 1
  rmdir "$1" 2>/dev/null && mkdir "$1" 2>/dev/null
}

# take_stamp DIR: succeeds once for each hour; DIR is the common git folder. The claim folder makes the check and the write one step.
take_stamp() {
  local dir="$1/$STAMP_DIR" now last
  mkdir -p "$dir" || return 1
  now="$(date +%s)"
  claim_taken "$dir/$CLAIM_DIR" "$now" || return 1
  last="$(cat "$dir/$STAMP_FILE" 2>/dev/null)"
  case "$last" in ''|*[!0-9]*) last=0 ;; esac
  if [ $((now - last)) -ge "$MIN_INTERVAL_S" ] || [ $((last - now)) -ge "$CLAIM_STALE_S" ]; then echo "$now" >"$dir/$STAMP_FILE" || { rmdir "$dir/$CLAIM_DIR"; return 1; }
  else rmdir "$dir/$CLAIM_DIR"; return 1; fi
  rmdir "$dir/$CLAIM_DIR"
}

main() {
  local input cwd
  input="$(cat)"   # before any return, so the writer never meets a closed pipe
  [ "${AGENT_KIT_SESSION_SWEEP:-}" = "$SWITCH_OFF" ] && return 0
  export PATH="$PATH:$EXTRA_PATH"
  command -v jq >/dev/null 2>&1 && command -v perl >/dev/null 2>&1 && command -v git >/dev/null 2>&1 || return 0
  cwd="$(jq -r '.cwd // ""' <<<"$input" 2>/dev/null)" || return 0
  [ -n "$cwd" ] || cwd="$(pwd)"

  local here sweep held main common
  here="$(cd "$(dirname "$0")" 2>/dev/null && pwd)" || return 0
  # shellcheck source=../../bin/lib.sh
  if [ -f "$here/../../$LIB_REL" ] && source "$here/../../$LIB_REL" && is_windows; then return 0; fi
  sweep="$here/../../$SWEEP_REL"; held="$here/../../$HELD_REL"
  [ -x "$sweep" ] && [ -f "$here/../../$SETTING_REL" ] || return 0
  # shellcheck source=../../bin/landing/removal-setting.sh
  source "$here/../../$SETTING_REL" || return 0
  # Either setting leaves sweep something to do.
  wt_removal_allowed "$HOOK_NAME" || machine_setting_allows "$BRANCH_SETTING_KEY" "$HOOK_NAME" "merged branches stay" || return 0
  main="$(main_folder "$cwd")" && [ -n "$main" ] || return 0
  common="$(git -C "$cwd" rev-parse --path-format=absolute --git-common-dir 2>/dev/null)" || return 0
  take_stamp "$common" || return 0

  local log="$HOME/$LOG_REL"
  mkdir -p "$(dirname "$log")" || return 0
  perl -MPOSIX -e '
    my ($log, @cmd) = @ARGV;
    exit 0 if fork;
    POSIX::setsid();
    open(STDIN, "<", "/dev/null"); open(STDOUT, ">", $log); open(STDERR, ">&", \*STDOUT);
    exec @cmd or exit 0;' "$log" bash -c "$JOB" bash "$main" "$sweep" "$SWEEP_ARG" "$held" "$HELD_ARG" 2>/dev/null
}

main 2>/dev/null || true
exit 0
