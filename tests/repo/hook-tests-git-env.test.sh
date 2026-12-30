#!/usr/bin/env bash
# Every kit/hooks/*/test.sh, started under GIT_DIR, GIT_WORK_TREE and GIT_INDEX_FILE (as a git hook or a debugging
# agent may have them set), must clear them before it uses git: a fixture `git init` that obeys them rewrites that repo's
# config with core.worktree, and a linked worktree shares its config with the main repo, so the main repo breaks.
# The hook tests are not run whole. A stand-in `git` first on PATH records, at the first git call, which of the three are
# still set, and ends the hook test. The shell of the hook test reports them too, so an unset inside a subshell does not
# count. A hook test with no git call on PATH runs to its end and must exit 0. In every case a throwaway repo (and a
# linked worktree of it) stands in for the real one and must not change: that also covers a git called by another path.
# Never point GIT_DIR or GIT_WORK_TREE at the real checkout.
# shellcheck source=../lib/lib.sh
source "$(dirname "$0")/../lib/lib.sh"
readonly TAIL_LINES=5
readonly DIFF_LINES=6
readonly END_POLLS=100 END_POLL_SECONDS=0.1
readonly EXIT_SIGNALLED=1
# verdicts of a probe
readonly CLEARED=cleared NO_GIT=no-git LEAKED=leaked UNCHECKED=unchecked
# perl: a process group of its own for the hook test, whose PID the stand-in and the shell's report know; a job
# started with & ignores INT, so give that back
readonly OWN_GROUP_CODE='$SIG{INT} = "DEFAULT"; setpgrp(0, 0); $ENV{HOOK_PROBE_PID} = $$; exec @ARGV'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
suite_pid=""
trap 'rm -rf "$tmp"' EXIT
trap 'end_group; exit "$EXIT_SIGNALLED"' INT TERM HUP
export HOME="$tmp/home"; mkdir -p "$HOME"

main="$tmp/main"; git init -q -b main "$main"
git -C "$main" config user.email s@example.com; git -C "$main" config user.name sentinel
echo one >"$main/f"; git -C "$main" add f; git -C "$main" commit -q -m first
git -C "$main" worktree add -q "$tmp/wt" -b side
wtgit="$(git -C "$tmp/wt" rev-parse --absolute-git-dir)"
elsewhere="$tmp/elsewhere"; mkdir -p "$elsewhere"

stand_in="$tmp/stand-in"; mkdir -p "$stand_in"
# What is still set, as " GIT_DIR GIT_WORK_TREE ...", expanded by whoever reports.
readonly STILL_SET='${GIT_DIR+ GIT_DIR}${GIT_WORK_TREE+ GIT_WORK_TREE}${GIT_INDEX_FILE+ GIT_INDEX_FILE}'
# Only the first call is recorded. It runs no real git, and ends every process of the hook test but itself.
cat >"$stand_in/git" <<STUB
#!/bin/bash
mkdir "\$HOOK_PROBE_DIR/first" 2>/dev/null || exit 1
printf '%s' "$STILL_SET" >"\$HOOK_PROBE_DIR/git"
trap '' TERM
kill -TERM -- "-\$HOOK_PROBE_PID"
exit 1
STUB
chmod +x "$stand_in/git"
# Sourced by every bash of the hook test (BASH_ENV); only its own shell takes the trap.
cat >"$stand_in/shell-report.sh" <<REPORT
if [ "\$\$" = "\${HOOK_PROBE_PID:-}" ]; then
  trap 'printf %s "$STILL_SET" >"\$HOOK_PROBE_DIR/shell"; exit 1' TERM
fi
REPORT

# end_group: ends what is left of the hook test's own process group, which this suite started
end_group() {
  local i
  [ -n "$suite_pid" ] || return 0
  kill -TERM -- "-$suite_pid" 2>/dev/null || return 0
  for ((i = 0; i < END_POLLS; i++)); do
    kill -0 -- "-$suite_pid" 2>/dev/null || return 0
    sleep "$END_POLL_SECONDS"
  done
  kill -KILL -- "-$suite_pid" 2>/dev/null
}

# probe GIT_DIR GIT_WORK_TREE HOOKTEST: sets verdict and detail; the hook test's output is in $probe_dir/out
probes=0
probe() {
  local gd="$1" gw="$2" t="$3" rc in_git in_shell
  probes=$((probes + 1)); probe_dir="$tmp/probe$probes"; mkdir -p "$probe_dir/tmp"
  ( cd "$(dirname "$t")" && GIT_DIR="$gd" GIT_WORK_TREE="$gw" GIT_INDEX_FILE="$gd/index" HOOK_PROBE_DIR="$probe_dir" \
    TMPDIR="$probe_dir/tmp" BASH_ENV="$stand_in/shell-report.sh" PATH="$stand_in:$PATH" \
    exec perl -e "$OWN_GROUP_CODE" bash "$(basename "$t")" ) >"$probe_dir/out" 2>&1 &
  suite_pid=$!
  wait "$suite_pid"; rc=$?
  end_group; suite_pid=""
  detail=""
  if [ ! -f "$probe_dir/git" ]; then
    if [ "$rc" = 0 ]; then verdict="$NO_GIT"; else verdict="$UNCHECKED"; detail="no git call and exit $rc"; fi
    return
  fi
  in_git="$(cat "$probe_dir/git")"
  if [ -n "$in_git" ]; then verdict="$LEAKED"; detail="the first git call had$in_git set"; return; fi
  if [ ! -f "$probe_dir/shell" ]; then verdict="$UNCHECKED"; detail="its shell did not report at the first git call"; return; fi
  in_shell="$(cat "$probe_dir/shell")"
  if [ -n "$in_shell" ]; then verdict="$LEAKED"; detail="its own shell still had$in_shell set"; return; fi
  verdict="$CLEARED"
}

# The sentinel: config (both), refs, HEADs and indexes of the repo and its linked worktree
state() {
  cat "$main/.git/config" "$wtgit/config.worktree" 2>/dev/null
  git -C "$main" for-each-ref
  for d in "$main" "$tmp/wt"; do git -C "$d" symbolic-ref HEAD; git -C "$d" rev-parse HEAD; git -C "$d" ls-files -s; done 2>&1
}
# core.worktree values in the main config (shared by the linked worktree) and in the worktree's own config
worktree_keys() { { git config --file "$main/.git/config" --get-all core.worktree; git config --file "$wtgit/config.worktree" --get-all core.worktree 2>/dev/null; } || true; }

run_hook() {   # run_hook LABEL GIT_DIR GIT_WORK_TREE HOOKTEST
  local label="$1" gd="$2" gw="$3" t="$4" name before after
  name="$(basename "$(dirname "$t")")"
  before="$(state)"
  probe "$gd" "$gw" "$t"
  after="$(state)"
  case "$verdict" in
    "$CLEARED"|"$NO_GIT") ;;
    *) echo "  $label: hook $name is $verdict: $detail"; sed 's/^/    /' "$probe_dir/out" | tail -n "$TAIL_LINES"; fails=$((fails+1)) ;;
  esac
  [ -z "$(worktree_keys)" ] || { echo "  $label: hook $name wrote core.worktree: $(worktree_keys)"; fails=$((fails+1)); }
  [ "$before" = "$after" ] || { echo "  $label: hook $name changed the sentinel repo:"; diff <(echo "$before") <(echo "$after") | head -n "$DIFF_LINES"; fails=$((fails+1)); }
  # put the sentinel back so one failure does not hide the next
  git config --file "$main/.git/config" --unset-all core.worktree 2>/dev/null || true
  git config --file "$wtgit/config.worktree" --unset-all core.worktree 2>/dev/null || true
}

# --- the stand-in itself: made-up hook tests it must tell apart -------------------------------------------------------
readonly UNSET_LINE='unset GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE'
self() {   # self WANT LABEL BODY
  local dir="$tmp/self/$2"
  mkdir -p "$dir"; printf '%s\n' "$3" >"$dir/test.sh"
  probe "$main/.git" "$main" "$dir/test.sh"
  [ "$verdict" = "$1" ] || { echo "  self-check, $2: expected $1, got $verdict ($detail)"; fails=$((fails+1)); }
}
self "$CLEARED" "unset-first" "$UNSET_LINE; git status; exit 1"
self "$LEAKED" "no-unset" "git status; exit 0"
self "$LEAKED" "unset-in-a-subshell-only" "( $UNSET_LINE; git status ); exit 0"
self "$LEAKED" "background-call" "git status & wait; exit 0"
self "$NO_GIT" "no-git-call" "exit 0"
self "$UNCHECKED" "stops-before-git" "false"

# --- the kit's hook tests: a new one takes part by itself -------------------------------------------------------------
hooks=("$src"/kit/hooks/*/test.sh)
[ -f "${hooks[0]}" ] || { echo "  no kit/hooks/*/test.sh found"; fails=$((fails+1)); }
for t in "${hooks[@]}"; do
  [ -f "$t" ] || continue
  # a linked worktree's git dir with a work tree somewhere else: the case that broke the main repo
  run_hook "linked worktree gitdir, other work tree" "$wtgit" "$elsewhere" "$t"
  # a plain repo: its own .git and its own work tree
  run_hook "plain repo" "$main/.git" "$main" "$t"
done
exit "$((fails > 0))"
