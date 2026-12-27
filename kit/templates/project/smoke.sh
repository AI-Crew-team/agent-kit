#!/usr/bin/env bash
# smoke.sh ENV: a read-only smoke check. ENV is dev or prod. It asks `<address>/health` for a good answer; the address is
# `environments.<env>.address` in agent-kit.json. A failed request, or no address, exits non-zero. Point `smoke` and
# `smoke_prod` in agent-kit.json at `bash scripts/smoke.sh dev` and `bash scripts/smoke.sh prod`, or write a fuller check.
# With EXPECTED_VERSION set, the health response must be a JSON object reporting that exact version in .version.
# Copy it into your project as scripts/smoke.sh. Needs jq and curl.
set -uo pipefail

readonly EXIT_FAILED=1
readonly EXIT_USAGE=2
readonly ADAPTER=agent-kit.json
readonly HEALTH_PATH=/health
readonly TIMEOUT_SECONDS=30

die() { echo "smoke.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }
command -v jq >/dev/null 2>&1 || die "jq is not on PATH"
env="${1:-}"
case "$env" in dev|prod) ;; *) die "usage: smoke.sh dev|prod" ;; esac
top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"
cfg="${AGENT_KIT_PROJECT:-}"
[ -n "$cfg" ] && [ -f "$cfg" ] || cfg="$top/$ADAPTER"
[ -f "$cfg" ] || die "no $ADAPTER in $top"
address="$(jq -r --arg e "$env" '.environments[$e].address // empty' "$cfg")"
[ -n "$address" ] || die "environments.$env.address is not set in $ADAPTER" "$EXIT_FAILED"
if [ -z "${EXPECTED_VERSION:-}" ]; then
  curl -fsS --max-time "$TIMEOUT_SECONDS" "${address%/}$HEALTH_PATH" >/dev/null
else
  health="$(curl -fsS --max-time "$TIMEOUT_SECONDS" "${address%/}$HEALTH_PATH")" || exit "$EXIT_FAILED"
  jq -es --arg version "$EXPECTED_VERSION" 'length == 1 and .[0].version == $version' <<<"$health" >/dev/null ||
    die "health response does not report version $EXPECTED_VERSION" "$EXIT_FAILED"
fi
