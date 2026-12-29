#!/usr/bin/env bash
# kit/bin/lib.sh: project_config and project_key, the one lookup of the project's agent-kit.json adapter.
# Order: $AGENT_KIT_PROJECT, then <git toplevel>/agent-kit.json, then <main worktree>/private/agent-kit.json.
# Fixture repos hold made-up adapters only.
source "$(dirname "$0")/../lib/lib.sh"
# shellcheck source=../kit/bin/lib.sh
source "$src/kit/bin/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
mkdir -p "$repo/sub/deeper"
echo x >"$repo/file"; git -C "$repo" add file; git -C "$repo" commit -q -m first
git -C "$repo" worktree add -q -b feature "$tmp/wt" 2>/dev/null
wt="$tmp/wt"
mkdir -p "$tmp/plain"   # not a repo

# A missing function must read as a failure, not as "prints nothing": the helpers print a marker then.
cfg() { ( cd "$1" && { declare -F project_config >/dev/null || { echo "NO project_config"; exit 0; }; project_config; } ); }   # cfg DIR
key() { ( cd "$1" && { declare -F project_key >/dev/null || { echo "NO project_key"; exit 0; }; project_key "$2"; } ); }       # key DIR KEY
is() {   # is LABEL EXPECTED ACTUAL
  [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }
}
adapter() { mkdir -p "$(dirname "$1")"; printf '%s\n' "$2" >"$1"; }   # adapter FILE JSON

# --- nothing anywhere ------------------------------------------------------------
is "no adapter: project_config prints nothing" "" "$(cfg "$repo")"
is "no adapter: project_key prints nothing" "" "$(key "$repo" .base)"
is "outside a repo: nothing" "" "$(cfg "$tmp/plain")"
is "outside a repo: key nothing" "" "$(key "$tmp/plain" .base)"

# --- main worktree: private/agent-kit.json ---------------------------------------------
adapter "$repo/private/agent-kit.json" '{"base": "origin/private", "check": "echo private"}'
is "private adapter found" "$repo/private/agent-kit.json" "$(cfg "$repo")"
is "private adapter found from a subfolder" "$repo/private/agent-kit.json" "$(cfg "$repo/sub/deeper")"
is "private adapter key" "origin/private" "$(key "$repo" .base)"

# --- linked worktree finds the main worktree's private adapter -----------------------------
is "linked worktree finds main's private adapter" "$repo/private/agent-kit.json" "$(cfg "$wt")"
is "linked worktree key" "origin/private" "$(key "$wt" .base)"
# main's own top-level file is not on the linked worktree's list (only main/private/ is)
adapter "$repo/agent-kit.json" '{"base": "origin/main-root"}'
is "main toplevel adapter is not read from a linked worktree" "$repo/private/agent-kit.json" "$(cfg "$wt")"

# --- toplevel beats private/ -----------------------------------------------------------
is "toplevel adapter beats private" "$repo/agent-kit.json" "$(cfg "$repo")"
is "toplevel adapter from a subfolder" "$repo/agent-kit.json" "$(cfg "$repo/sub")"
is "toplevel key wins" "origin/main-root" "$(key "$repo" .base)"
adapter "$wt/agent-kit.json" '{"base": "origin/linked"}'
is "linked worktree's own toplevel adapter beats main's private" "$wt/agent-kit.json" "$(cfg "$wt")"
is "linked worktree's own key" "origin/linked" "$(key "$wt" .base)"

# --- $AGENT_KIT_PROJECT beats both ----------------------------------------------------------
adapter "$tmp/elsewhere/mine.json" '{"base": "origin/env", "coverage": {"command": "run it \"now\" $HOME", "lcov": "cov/lcov.info"}}'
is "env path wins in a repo" "$tmp/elsewhere/mine.json" "$(AGENT_KIT_PROJECT="$tmp/elsewhere/mine.json" cfg "$repo")"
is "env path wins in a linked worktree" "$tmp/elsewhere/mine.json" "$(AGENT_KIT_PROJECT="$tmp/elsewhere/mine.json" cfg "$wt")"
is "env path works outside a repo" "$tmp/elsewhere/mine.json" "$(AGENT_KIT_PROJECT="$tmp/elsewhere/mine.json" cfg "$tmp/plain")"
is "project_key reads the env adapter" "origin/env" "$(AGENT_KIT_PROJECT="$tmp/elsewhere/mine.json" key "$repo" .base)"

# --- project_key ------------------------------------------------------------------------------
export AGENT_KIT_PROJECT="$tmp/elsewhere/mine.json"
is "nested key" "cov/lcov.info" "$(key "$repo" .coverage.lcov)"
is "value kept as written (quotes, spaces, dollar)" 'run it "now" $HOME' "$(key "$repo" .coverage.command)"
is "missing key prints nothing" "" "$(key "$repo" .raise_pattern)"
is "missing nested key prints nothing" "" "$(key "$repo" .coverage.strip)"
is "missing parent prints nothing" "" "$(key "$repo" .nope.deeper)"
unset AGENT_KIT_PROJECT

exit "$fails"
