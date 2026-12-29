# shellcheck shell=bash
# Shared helpers of the distribution's suites. Source it, then call setup_home.
# It makes a throwaway HOME, a copy of this checkout (uncommitted work included) and stub tools.
set -uo pipefail   # no -e: the suites read exit codes
# A git hook sets GIT_DIR and friends; left in place every fixture git call would act on the real repo.
for v in $(env | sed -n 's/=.*//;/^GIT_/p'); do unset "$v"; done

src="$(cd "$(dirname "${BASH_SOURCE[0]}")/../.." && pwd)"
readonly GIT_ID_NAME=tester GIT_ID_MAIL=tester@example.invalid COMMAND_SECONDS=240
fails=0

fail() { echo "  $1"; fails=$((fails + 1)); }
ok_exit() { [ "$2" = "$3" ] || fail "$1: expected exit $2, got $3"; }
contains() { case "$3" in *"$2"*) ;; *) fail "$1: output lacks '$2': $3" ;; esac; }
lacks() { case "$3" in *"$2"*) fail "$1: output has '$2'" ;; esac; }
finish() { [ "$fails" -eq 0 ] || { echo "$fails failed"; exit 1; }; echo "ok"; }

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
  # Nothing of the person's own session may reach the launcher or the installer.
  unset CLAUDE_CONFIG_DIR CODEX_HOME GROK_HOME CLAUDECODE CODEX_THREAD_ID AGENT_KIT_RELEASES AGENT_KIT_OS AGENT_KIT_FROM_BREW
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
