#!/usr/bin/env bash
# What the kit cannot prove on Windows it does not do: no worktree is removed (sweep, session-sweep, retire-worktree), the
# timer, with-secret and clip say they do not work there, and a landing without proof of the owner stays refused.
# shellcheck disable=SC2016
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/lib/windows-stubs.sh"
readonly EXIT_REFUSED=2
readonly EXIT_KEPT=1
readonly POLL_TRIES=50 POLL_PAUSE_S=0.1 SETTLE_S=2
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
windows_stubs "$tmp/stubs"
fail() { echo "  $*"; fails=$((fails + 1)); }
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null; mkdir -p "$HOME"
unset AGENT_KIT_SETTINGS AGENT_KIT_SESSION_SWEEP AGENT_KIT_OS
kit="$src/kit"

mkrepo() {   # mkrepo DIR: main, with a merged worktree at .worktrees/done
  git init -q -b main "$1"
  git -C "$1" config user.email t@example.com; git -C "$1" config user.name t
  git -C "$1" commit -q --allow-empty -m one
  git -C "$1" worktree add -q -b feat/7-done "$1/.worktrees/done"
  git -C "$1/.worktrees/done" commit -q --allow-empty -m work
  git -C "$1" merge -q --no-ff -m "merge feat/7-done" -m "Refs: 7" feat/7-done
}
says_windows() {   # says_windows LABEL TEXT
  grep -qi 'windows' <<<"$2" || fail "$1: no line says it does not work on Windows: $2"
}

# sweep, every mode.
for mode in "--landed" "" "--merged-into main"; do
  repo="$tmp/sweep${mode// /}"; mkrepo "$repo"
  # shellcheck disable=SC2086  # the mode is separate words
  out="$(cd "$repo" && AGENT_KIT_OS=windows bash "$kit/bin/landing/sweep" $mode 2>&1)"; rc=$?
  [ "$rc" = 0 ] || fail "sweep $mode on Windows: exit $rc: $out"
  [ -d "$repo/.worktrees/done" ] || fail "sweep $mode on Windows removed a worktree"
  says_windows "sweep $mode" "$out"
  [ "$(grep -ci windows <<<"$out")" = 1 ] || fail "sweep $mode: wanted one line: $out"
done
# The fixture is one sweep does remove elsewhere.
repo="$tmp/sweep-unix"; mkrepo "$repo"
out="$(cd "$repo" && AGENT_KIT_OS=linux bash "$kit/bin/landing/sweep" --landed 2>&1)"
[ ! -d "$repo/.worktrees/done" ] || fail "fixture: sweep on unix did not remove the worktree: $out"

# retire-worktree.
repo="$tmp/retire"; mkrepo "$repo"
for flag in "" --unused; do
  # shellcheck disable=SC2086
  out="$(AGENT_KIT_OS=windows bash "$kit/bin/landing/retire-worktree" $flag "$repo/.worktrees/done" 2>&1)"; rc=$?
  check "retire-worktree $flag keeps on Windows" "$EXIT_KEPT" "$rc"
  [ -d "$repo/.worktrees/done" ] || fail "retire-worktree $flag removed a worktree on Windows"
  says_windows "retire-worktree $flag" "$out"
  [ "$(grep -c . <<<"$out")" = 1 ] || fail "retire-worktree $flag: wanted one line: $out"
done

# session-sweep: quiet, exit 0, starts nothing.
log="$HOME/.local/state/agent-kit/session-sweep.log"
repo="$tmp/session"; mkrepo "$repo"
out="$(jq -nc --arg d "$repo" '{cwd: $d}' | AGENT_KIT_OS=windows bash "$kit/hooks/session-sweep/run.sh" 2>&1)"; check "session-sweep on Windows" 0 $?
[ -z "$out" ] || fail "session-sweep on Windows is not quiet: $out"
sleep "$SETTLE_S"
[ -d "$repo/.worktrees/done" ] || fail "session-sweep removed a worktree on Windows"
[ ! -e "$log" ] || fail "session-sweep started a sweep on Windows: $(cat "$log")"
jq -nc --arg d "$repo" '{cwd: $d}' | AGENT_KIT_OS=linux bash "$kit/hooks/session-sweep/run.sh" >/dev/null 2>&1
for ((i = 0; i < POLL_TRIES; i++)); do [ -d "$repo/.worktrees/done" ] || break; sleep "$POLL_PAUSE_S"; done
[ ! -d "$repo/.worktrees/done" ] || fail "fixture: session-sweep on unix did not sweep"

# auto-land's timer. Fake timer tools record any call.
mkdir -p "$tmp/tools"
for t in launchctl systemctl crontab security pbcopy xclip wl-copy xsel; do
  printf '#!/bin/sh\necho "%s $*" >>"%s/calls"\ncat >/dev/null 2>&1 </dev/null\necho secret-value\n' "$t" "$tmp" >"$tmp/tools/$t"; chmod +x "$tmp/tools/$t"
done
: >"$tmp/calls"
mkdir -p "$tmp/profile"; ln -s "$kit/bin" "$tmp/profile/kit-bin"
out="$(AGENT_KIT_OS=windows PATH="$tmp/tools:$PATH" bash "$tmp/profile/kit-bin/landing/auto-land" --install-job 2>&1)"; check "auto-land --install-job" "$EXIT_REFUSED" $?
says_windows "auto-land --install-job" "$out"
[ ! -s "$tmp/calls" ] || fail "auto-land --install-job touched a timer: $(cat "$tmp/calls")"

# with-secret: nothing is read and the command does not run.
printf 'item\n' >"$tmp/secrets"; : >"$tmp/calls"
out="$(AGENT_KIT_OS=windows AGENT_KIT_SECRETS="$tmp/secrets" PATH="$tmp/tools:$PATH" bash "$kit/bin/with-secret" V=item -- touch "$tmp/ran" 2>&1)"; check "with-secret" "$EXIT_REFUSED" $?
says_windows "with-secret" "$out"
[ ! -e "$tmp/ran" ] && [ ! -s "$tmp/calls" ] || fail "with-secret ran the command or read a store: $(cat "$tmp/calls")"

# clip: nothing copied.
: >"$tmp/calls"
out="$(printf 'hello\n' | AGENT_KIT_OS=windows DISPLAY=:0 PATH="$tmp/tools:$PATH" "$kit/bin/clip" 2>&1)"; check "clip" "$EXIT_REFUSED" $?
says_windows "clip" "$out"
[ ! -s "$tmp/calls" ] || fail "clip copied on Windows: $(cat "$tmp/calls")"

# The owner's word: no proof of who typed means refusal. Git for Windows' ps has no -axo, so the processes cannot be read.
printf '#!/bin/sh\ncase "$*" in *-axo*) echo "ps: unknown option -- a" >&2; exit 1 ;; esac\nexec /bin/ps "$@"\n' >"$tmp/tools/ps"; chmod +x "$tmp/tools/ps"
repo="$tmp/owner"; mkrepo "$repo"
word() { (cd "$repo" && env "$@" bash "$kit/bin/landing/owner-word" kit-bin/landing/catch-up main 2>&1); }
out="$(word AGENT_KIT_OS=windows PATH="$tmp/tools:$PATH")"; check "owner word: ps cannot be read" 1 $?
contains "owner word says why" "the owner must land" "$out"
out="$(word AGENT_KIT_OS=windows CODEX_THREAD_ID=01a2b43a-70d5-7442-af77-fa0eaa556379)"; check "owner word: a codex session with no record" 1 $?
out="$(word AGENT_KIT_OS=windows GROK_AGENT=1)"; check "owner word: a grok session with no record" 1 $?
out="$(word AGENT_KIT_OS=windows AGENT_KIT_LOOP=1)"; check "owner word: the loop" 1 $?
exit "$((fails > 0))"
