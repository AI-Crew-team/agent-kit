#!/usr/bin/env bash
# agy-guard holds the matcher command-guard reads the deny list with (denied.pl). Its rules are tested through command-guard;
# here is only that the matcher loads and answers with the entry that applies. Nothing is run.
set -uo pipefail
here="$(cd "$(dirname "$0")" && pwd -P)"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp"
fails=0
readonly RULES=$'Bash(rm -r*)\nRead(.env)'

is() {   # is LABEL WANT COMMAND PATHS
  local got
  got="$(AG_RULES="$RULES" AG_CMD="$3" AG_PATHS="$4" AG_CWD="$tmp" perl "$here/denied.pl" 2>&1)" || got="exit $?: $got"
  [ "$got" = "$2" ] || { echo "  $1: wanted '$2', got '$got'"; fails=$((fails+1)); }
}

is "a listed command" 'Bash(rm -r*)' 'rm -rf build' ''
is "a listed path" 'Read(.env)' '' "$tmp/.env"
is "a command that reads a listed path" 'Read(.env)' 'cat .env' ''
is "an ordinary command" '' 'ls -la' ''
is "prose that names the file" '' 'git commit -m "docs: explain apps/web/.env"' ''
exit "$((fails > 0))"
