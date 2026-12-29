#!/usr/bin/env bash
# kit/bin/stages/project-config: prints the path of the project's agent-kit.json, by the lookup order of docs/project-adapter.md
# ($AGENT_KIT_PROJECT, <git toplevel>/agent-kit.json, <main worktree>/private/agent-kit.json). Exit 0 with the path; exit 1
# when there is none, naming the places it looked; exit 2 outside a git worktree or on a usage error.
# Also pins that the stage skills send the agent to this command, not to a bare `agent-kit.json` at the root: a session
# read only the root, said the project had no adapter, and the file was in private/.
# Fixture repo and adapters are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_NONE=1
readonly EXIT_USAGE=2
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
pc="$src/kit/bin/stages/project-config"

[ -x "$pc" ] || { echo "  kit/bin/stages/project-config is missing or not executable"; exit 1; }

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first

run() { out="$( cd "${DIR:-$repo}" && "$pc" "$@" 2>&1 )"; rc=$?; }
same() { [ "$out" = "$2" ] || { echo "  $1: printed '$out', want '$2'"; fails=$((fails+1)); }; }

# --- nothing there -----------------------------------------------------------------------------------------------------------
run; check "no adapter" "$EXIT_NONE" "$rc"
contains "no adapter names the root place" "agent-kit.json" "$out"
contains "no adapter names the private place" "private/agent-kit.json" "$out"
contains "no adapter names the variable" "AGENT_KIT_PROJECT" "$out"

# --- private/ only: the case that was missed ---------------------------------------------------------------------------------
mkdir -p "$repo/private"; echo '{}' >"$repo/private/agent-kit.json"
run; check "private only" 0 "$rc"; same "private only" "$repo/private/agent-kit.json"
DIR="$repo/private" run; check "private only, from a subfolder" 0 "$rc"; same "private only, from a subfolder" "$repo/private/agent-kit.json"

# --- a linked worktree finds the main folder's private file ------------------------------------------------------------------
git -C "$repo" worktree add -q "$tmp/wt" -b side
DIR="$tmp/wt" run; check "linked worktree" 0 "$rc"; same "linked worktree" "$repo/private/agent-kit.json"

# --- the root file wins over private/ ----------------------------------------------------------------------------------------
echo '{}' >"$repo/agent-kit.json"
run; check "root and private" 0 "$rc"; same "root wins" "$repo/agent-kit.json"

# --- $AGENT_KIT_PROJECT wins when it names a file, and is ignored when it does not -------------------------------------------
echo '{}' >"$tmp/elsewhere.json"
AGENT_KIT_PROJECT="$tmp/elsewhere.json" run; check "variable" 0 "$rc"; same "variable wins" "$tmp/elsewhere.json"
AGENT_KIT_PROJECT="$tmp/nope.json" run; check "variable naming no file" 0 "$rc"; same "variable naming no file" "$repo/agent-kit.json"

# --- usage ---------------------------------------------------------------------------------------------------------------------
run extra; check "an argument" "$EXIT_USAGE" "$rc"
run --help; check "help" 0 "$rc"; contains "help" "private/agent-kit.json" "$out"
mkdir -p "$tmp/plain"; DIR="$tmp/plain" run; check "outside git" "$EXIT_USAGE" "$rc"

# --- the stage skills point at the command -------------------------------------------------------------------------------------
for s in build planning playtest release idea; do
  f="$src/kit/skills/$s/SKILL.md"
  grep -qF 'kit-bin/stages/project-config' "$f" || { echo "  skills/$s/SKILL.md does not name kit-bin/stages/project-config"; fails=$((fails+1)); }
done

[ "$fails" = 0 ] && echo "project-config: all tests pass"
exit "$fails"
