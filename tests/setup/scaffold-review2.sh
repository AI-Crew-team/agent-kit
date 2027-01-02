# Shared set-up of the scaffold review2 suites: the stubs, the constants and the helpers. Sourced, not run.
# shellcheck shell=bash
# shellcheck disable=SC2034 # the suites read these
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lib.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
readonly EXIT_USAGE=2
readonly EXIT_FOUND=1
readonly PREVIEW_BYTES=300
readonly PREVIEW_PORT=4173
readonly DEV_URL="http://localhost:8080"
readonly PROD_URL="https://app.example.test"
readonly SKILL_MAX_LINES=100
readonly GO_VERSION="1.22"
readonly SHORT_SHA_MIN=7
readonly RELEASE_STEP_NO=8
readonly OWN_DEV_BRANCH="dev"
readonly ORIGIN_NAME="origin"
readonly FEATURES="replay flags surveys experiments"
readonly OPT_REPLAY="disable_session_recording"
readonly OPT_SURVEYS="disable_surveys"
readonly OPT_FLAGS="advanced_disable_feature_flags"
readonly OPT_EXCEPTIONS_ON="capture_exceptions: true"
readonly WAITING_HEADING="## Waiting"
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
matches() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/ in: $(head -c "$PREVIEW_BYTES" <<<"$3")"; fails=$((fails+1)); }; }
yes_() { local l="$1"; shift; "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
no_() { local l="$1"; shift; ! "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
bad() { echo "  $1"; fails=$((fails+1)); }
# before LABEL FILE_TEXT FIRST SECOND: the line of FIRST comes before the line of SECOND (both must exist)
before() {
  local a b
  a="$(grep -nF -- "$3" <<<"$2" | head -1 | cut -d: -f1)"; b="$(grep -nF -- "$4" <<<"$2" | head -1 | cut -d: -f1)"
  { [ -n "$a" ] && [ -n "$b" ] && [ "$a" -lt "$b" ]; } || bad "$1: '$3' is not before '$4'"
}

# sc CASE ARGS...: the script run from a neutral folder; sets out (stdout and stderr) and rc
sc() {
  local c="$1"; shift
  out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" FIXTURE_LOG="$tmp/log/$c.fix" PM_LOG="$tmp/log/$c.pm" bash "${SC:-$sc}" "$@" 2>&1)"; rc=$?
}
# mk CASE [JQ_FILTER]: a web answers file on the fixture stack (file tracker, code host git, no hosting answer)
mk() {
  mkdir -p "$tmp/ws/$1"
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --arg port "$PREVIEW_PORT" --argjson m "$tpl_moments" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "none", generator: ("sh " + $f + "/gen.sh"), needs: ["sh"],
    check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"], test_file: "test/app.test.sh",
    runtime_paths: ["src/**", "package.json"], preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "", mutation: "off", lookups: []
  }' | jq --arg fix "$FIX" "${2:-.}" >"$tmp/in/$1.json"
  A="$tmp/in/$1.json"; P="$tmp/ws/$1/demo-app"
}
# go CASE: the two calls of a new project; sets r1 r2 o2
go() {
  sc "$1" --answers "$A" --yes --stage generate; r1=$rc
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' "$P/private/scaffold-state.json" >"$tmp/in/$1.files.json" 2>/dev/null || echo '{}' >"$tmp/in/$1.files.json"
  sc "$1" --answers "$A" --generator-files "$tmp/in/$1.files.json" --yes; r2=$rc
}
k() { jq -r "$1" "$P/agent-kit.json" 2>&1; }
OWN='.hosting = "own-machine" | .dev_address = "'"$DEV_URL"'" | .prod_address = "'"$PROD_URL"'" | .tag_format = "semver"'
# job FILE KIND: the check job of a pipeline file (github: two-space key under jobs; gitlab: top-level key)
job() {
  case "$2" in
    github) awk '/^  check:/{f=1;next} f&&/^  [a-z0-9-]+:/{f=0} f' "$1" ;;
    gitlab) awk '/^check:/{f=1;next} f&&/^[a-z]/{f=0} f' "$1" ;;
  esac
}

# a Go project: no package.json beside go.mod, so the answers' profile is the only one
printf '#!/bin/sh\nsh %s/gen.sh\nrm -f package.json\nprintf "module demo-app\\n\\ngo %s\\n" >go.mod\n' "$FIX" "$GO_VERSION" >"$tmp/gogen.sh"
