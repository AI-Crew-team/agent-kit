# shellcheck shell=bash
# Shared helpers of the distribution's suites. Source it, then call setup_home.
# It makes a throwaway HOME, a copy of this checkout (uncommitted work included) and stub tools.
set -uo pipefail   # no -e: the suites read exit codes
# A git hook sets GIT_DIR and friends; left in place every fixture git call would act on the real repo.
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done

src="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
# shellcheck source=tests/results/incomplete.sh
source "$src/tests/results/incomplete.sh"
readonly GIT_ID_NAME=tester GIT_ID_MAIL=tester@example.invalid COMMAND_SECONDS=240
fails=0

fail() { echo "  $1"; fails=$((fails + 1)); }
ok_exit() { [ "$2" = "$3" ] || fail "$1: expected exit $2, got $3"; }
contains() { case "$3" in *"$2"*) ;; *) fail "$1: output lacks '$2': $3" ;; esac; }
lacks() { case "$3" in *"$2"*) fail "$1: output has '$2'" ;; esac; }
# finish: `ok` is the last line only when every part ran and passed.
finish() {
  [ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }
  [ "$suite_is_incomplete" -eq 1 ] || echo "ok"
  end_suite "$fails"
}

# run_bounded CMD...: never hangs a suite on a question nobody answers.
run_bounded() { perl -e 'alarm shift; exec @ARGV or die' "$COMMAND_SECONDS" "$@"; }

gitc() { git -c user.name="$GIT_ID_NAME" -c user.email="$GIT_ID_MAIL" -c commit.gpgsign=false -c tag.gpgsign=false "$@"; }

# copy_checkout DEST: this checkout's files, tracked and new, as one commit on main.
copy_checkout() {
  mkdir -p "$1"
  (cd "$src" && git ls-files -co --exclude-standard -z | while IFS= read -r -d '' f; do
    [ ! -e "$f" ] && [ ! -L "$f" ] || printf '%s\0' "$f"
  done | tar --null -T - -cf -) | (cd "$1" && tar -xf -)
  git -C "$1" init -q
  git -C "$1" symbolic-ref HEAD refs/heads/main
  git -C "$1" add -A
  gitc -C "$1" commit -qm fixture
}

setup_home() {
  tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
  trap 'chmod -R u+w "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
  home="$tmp/home"; mkdir -p "$home" "$tmp/stubs" "$tmp/proj"
  stub_tool claude CLAUDE_CONFIG_DIR
  stub_tool codex CODEX_HOME
  export HOME="$home"
  # git may pack a fixture repository in the background while the kit clones it, and the clone then lacks objects.
  # Not --global: with XDG_CONFIG_HOME set, that can be the person's own file.
  export GIT_CONFIG_GLOBAL="$home/.gitconfig"
  git config --file "$GIT_CONFIG_GLOBAL" gc.auto 0; git config --file "$GIT_CONFIG_GLOBAL" maintenance.auto false
  # Nothing of the person's own session may reach the launcher or the installer.
  unset CLAUDE_CONFIG_DIR CODEX_HOME GROK_HOME CLAUDECODE CODEX_THREAD_ID AGENT_KIT_RELEASES AGENT_KIT_OS AGENT_KIT_FROM_BREW AGENT_KIT_FROM_PACKAGE AGENT_KIT_BUNDLE
  export GIT_AUTHOR_NAME="$GIT_ID_NAME" GIT_AUTHOR_EMAIL="$GIT_ID_MAIL" GIT_COMMITTER_NAME="$GIT_ID_NAME" GIT_COMMITTER_EMAIL="$GIT_ID_MAIL"
  export AGENT_KIT_MACHINE_HOOKS=off AGENT_KIT_TOOLS="claude codex"
  export PATH="$tmp/stubs:$PATH"
}

# stub_tool NAME VARIABLE: a tool that says which settings folder it was given.
stub_tool() {
  printf '#!/bin/sh\necho "STUB %s %s=${%s-unset} args=$*"\n' "$1" "$2" "$2" >"$tmp/stubs/$1"
  chmod +x "$tmp/stubs/$1"
}

# Every file, link and folder under a path, with contents, to prove that nothing changed.
snapshot() {
  (cd "$1" && find . -print | LC_ALL=C sort && find . -type f -exec cksum {} + | LC_ALL=C sort -k3 &&
    find . -type l -exec sh -c 'for l; do echo "$l -> $(readlink "$l")"; done' sh {} + | LC_ALL=C sort)
}

# --- a terminal for the list picker -----------------------------------------------------------------------------------
readonly PICK_WAIT_TENTHS=300 TENTH=0.1 KEY_PAUSE=0.5 PICK_ENDED=PICK-EXIT=
PICK_END_TENTHS=$PICK_WAIT_TENTHS   # a suite raises it when the command has a lot to do after its last key

# script(1) gives the command a terminal. The two flavours take different arguments.
pty() {   # pty SCRIPT-FILE
  if script --version 2>/dev/null | grep -q util-linux; then script -qec "bash '$1'" /dev/null
  else script -q /dev/null bash "$1"; fi
}
has_pty() {
  command -v script >/dev/null 2>&1 || return 1
  printf 'if { : </dev/tty; } 2>/dev/null; then echo PTY-OK; fi\n' >"$tmp/probe.sh"
  pty "$tmp/probe.sh" </dev/null 2>/dev/null | grep -q PTY-OK
}
# pick_open COMMAND...: starts it on a terminal, in $tmp/proj. Then pick_wait, pick_keys and pick_close.
pick_open() {
  { printf 'cd %q\n' "$tmp/proj"; printf '%q ' "$@"; printf '\necho %s$?\n' "$PICK_ENDED"; } >"$tmp/pick.sh"
  rm -f "$tmp/keys"; mkfifo "$tmp/keys"; : >"$tmp/pick.out"
  # script(1) of macOS refuses a named pipe as its input.
  # shellcheck disable=SC2002
  cat "$tmp/keys" | pty "$tmp/pick.sh" >"$tmp/pick.out" 2>&1 &
  pick_pid=$!
  exec 3>"$tmp/keys"
}
# pick_wait TEXT: until TEXT shows, or the command has ended.
pick_wait() {
  local i
  for ((i = 0; i < PICK_WAIT_TENTHS; i++)); do
    ! grep -q -e "$1" -e "$PICK_ENDED" "$tmp/pick.out" || break
    sleep "$TENTH"
  done
  sleep "$KEY_PAUSE"   # the list is drawn before the terminal is in key mode on a slow machine
}
# Nothing is sent to a command that has ended: the closed pipe would kill the suite.
pick_keys() { grep -q "$PICK_ENDED" "$tmp/pick.out" || printf '%b' "$1" >&3 2>/dev/null; }
# Sets picked to everything the terminal showed.
pick_close() {
  local i
  for ((i = 0; i < PICK_END_TENTHS; i++)); do
    ! grep -q "$PICK_ENDED" "$tmp/pick.out" || break
    sleep "$TENTH"
  done
  grep -q "$PICK_ENDED" "$tmp/pick.out" || { fail "the command on the terminal did not end"; kill "$pick_pid" 2>/dev/null; }
  exec 3>&-
  wait "$pick_pid" 2>/dev/null
  # shellcheck disable=SC2034  # the suites read it
  picked="$(tr -d '\r' <"$tmp/pick.out")"
}
# pick_with WAIT-TEXT KEYS ARGS...: starts agent-kit from $source_dir, sends KEYS once WAIT-TEXT shows. Sets picked.
pick_with() {
  local wait_for="$1" keys="$2"; shift; shift
  pick_open bash "${source_dir:?}/agent-kit" "$@"
  pick_wait "$wait_for"
  pick_keys "$keys"
  pick_close
}
