#!/usr/bin/env bash
# deploy.sh ENV: deploy the project with Docker Compose. ENV is dev or prod. Set `environments.<env>.deploy` in agent-kit.json
# to `bash scripts/deploy.sh dev` or `bash scripts/deploy.sh prod`. Copy it into your project as scripts/deploy.sh.
#
# What it does, from the project's root:
#   1. Needs compose.yaml there; without it, it exits 1 and calls nothing.
#   2. prod only: runs environments.prod.dump (a command, for a database dump); a failure stops the deploy.
#   3. Runs `migrate` (a top-level command in agent-kit.json) when set; a failure stops the deploy, so migrations run before the
#      new version starts.
#   4. docker compose --project-name <name>-<env> -f compose.yaml up -d --build
# <name> is `name` in agent-kit.json, else the project folder's name. Needs jq. The adapter is $AGENT_KIT_PROJECT when it names
# a file, else agent-kit.json at the git toplevel.
set -uo pipefail

readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly ADAPTER=agent-kit.json
readonly COMPOSE_FILE=compose.yaml

die() { echo "deploy.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }
command -v jq >/dev/null 2>&1 || die "jq is not on PATH"
env="${1:-}"
case "$env" in dev|prod) ;; *) die "usage: deploy.sh dev|prod" ;; esac
top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"
cfg="${AGENT_KIT_PROJECT:-}"
[ -n "$cfg" ] && [ -f "$cfg" ] || cfg="$top/$ADAPTER"
[ -f "$cfg" ] || die "no $ADAPTER in $top"
cd "$top" || exit "$EXIT_USAGE"
[ -f "$COMPOSE_FILE" ] || die "no $COMPOSE_FILE in $top" "$EXIT_FAILED"
name="$(jq -r '.name // empty' "$cfg")"
[ -n "$name" ] || name="$(basename "$top")"

# step NAME JQ_PATH: run the command at JQ_PATH when it is set; stop the deploy when it fails
step() {
  local cmd
  cmd="$(jq -r "$2 // empty" "$cfg")"
  [ -n "$cmd" ] || return 0
  sh -c "$cmd" || die "$1 failed: the deploy stops" "$EXIT_FAILED"
}
if [ "$env" = prod ]; then step dump .environments.prod.dump; fi
step migrate .migrate
docker compose --project-name "$name-$env" -f "$COMPOSE_FILE" up -d --build
