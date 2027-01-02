# Shared set-up of the scaffold install suites: the stubs, the constants and the helpers. Sourced, not run.
# shellcheck shell=bash
# shellcheck disable=SC2034 # the suites read these
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly ARGS_SKIPPED=2
readonly OUT_SHOWN=300
readonly PREVIEW_PORT=4173
readonly DEV_URL="http://localhost:8080"
readonly PROD_URL="https://app.example.test"
readonly CHECK_LINE="scripts/pipeline.sh check"
readonly PNPM_CMD="pnpm install --frozen-lockfile"
readonly NPM_CMD="npm ci"
readonly GO_CMD="go mod download"
readonly WEB_PART="web"
readonly SERVER_PART="server"
readonly SITE_PART="site"
readonly SUB_DIR="frontend"
readonly GO_VERSION="1.22"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log" "$tmp/in" "$tmp/ws"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER CI
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"
FIX="$src/tests/fixtures/scaffold"
sk="$src/kit/skills/scaffold"
sc="$sk/scripts/scaffold.sh"
tpl="$src/kit/templates/project"
tpl_moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"
[ -f "$sc" ] || { echo "  scaffold.sh: $sc does not exist"; exit 1; }

stub="$tmp/stub"; mkdir -p "$stub"
for t in pnpm npm npx; do cp "$FIX/fake-pm.sh" "$stub/$t"; chmod +x "$stub/$t"; done
printf '#!/bin/sh\nexit 0\n' >"$stub/go"; chmod +x "$stub/go"
export PATH="$stub:$PATH"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
bad() { echo "  $1"; fails=$((fails+1)); }
before() {
  local a b
  a="$(grep -nF -- "$3" <<<"$2" | head -1 | cut -d: -f1)"; b="$(grep -nF -- "$4" <<<"$2" | head -1 | cut -d: -f1)"
  { [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; } || bad "$1: '$3' is not before '$4'"
}
sc() {
  local c="$1"; shift
  out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" FIXTURE_LOG="$tmp/log/$c.fix" PM_LOG="$tmp/log/$c.pm" bash "${SC:-$sc}" "$@" 2>&1)"; rc=$?
}
job() {
  case "$2" in
    github) awk '/^  check:/{f=1;next} f&&/^  [a-z0-9-]+:/{f=0} f' "$1" ;;
    gitlab) awk '/^check:/{f=1;next} f&&/^[a-z]/{f=0} f' "$1" ;;
  esac
}
pipefile() { case "$1" in github) echo ".github/workflows/pipeline.yml" ;; gitlab) echo ".gitlab-ci.yml" ;; esac; }
# root_lines TEXT NEEDLE: the number of lines of TEXT that hold NEEDLE and change no folder
root_lines() { { grep -F -- "$2" <<<"$1" || true; } | { grep -vc 'cd ' || true; }; }
