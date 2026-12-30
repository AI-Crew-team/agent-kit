# shellcheck shell=bash
# Shared helpers of the suites that hold what /scaffold leaves a project to check itself with: the folder structure check,
# the code checks and the structure profile. Projects are made in a mktemp folder by stub generators; the linter and the
# Vue compiler are fakes (tests/fixtures/scaffold/lint-tools.sh). Nothing is downloaded.
# the constants are read by the suites that source this file
# shellcheck disable=SC2034

# shellcheck source=../../lib/lib.sh
source "$(dirname "${BASH_SOURCE[0]}")/../../lib/lib.sh"
# shellcheck source=../../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
# as on a person's machine: the checks treat a missing history as an error in CI
unset CI AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER

readonly EXIT_DONE=0 EXIT_REFUSED=2
readonly SHOWN_BYTES=800 PILE=13 MAGIC=4242
readonly STRUCTURE_BASELINE=structure-baseline.json LITERALS_BASELINE=literals-baseline.json VUE_BASELINE=vue-template-baseline.json
readonly STRUCTURE_CALL='bash scripts/structure/check-structure.sh'
# in the private layout the calls find private/ from any linked worktree, so only the paths below it are fixed
readonly PRIVATE_STRUCTURE=private/scripts/structure/check-structure.sh
readonly LITERALS_CALL='node scripts/lint/code-checks\.mjs literals( \.)?([ &);]|$)'
readonly VUE_CALL='node scripts/lint/code-checks\.mjs vue-template( \.)?([ &);]|$)'
readonly PRIVATE_LITERALS_CALL='private/scripts/lint/code-checks\.mjs"? literals([ &);]|$)'
readonly TPL="$src/kit/templates/project"
readonly SCAFFOLD="$src/kit/skills/scaffold/scripts/scaffold.sh"
readonly RUNNER="$src/kit/bin/checks/project-checks"

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "${tmp:?}"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/in" "$tmp/ws" "$tmp/gen"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
moments="$(jq -c '.tracker.moments' "$TPL/agent-kit.json")"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
fail() { echo "  $1"; fails=$((fails+1)); }
yes_() { local label="$1"; shift; "$@" >/dev/null 2>&1 || fail "$label"; }
no_() { local label="$1"; shift; ! "$@" >/dev/null 2>&1 || fail "$label"; }
matches() { grep -qE -- "$2" <<<"$3" || fail "$1: nothing matches '$2' in: $(head -c "$SHOWN_BYTES" <<<"$3")"; }
shown() { head -c "$SHOWN_BYTES" <<<"$out"; }
exits() { [ "$rc" = "$2" ] || fail "$1: expected exit $2, got $rc; output: $(shown)"; }

# generator NAME: a generator script from stdin, at $tmp/gen/NAME.sh; prints the command that runs it
generator() { cat >"$tmp/gen/$1.sh"; printf 'sh %s' "$tmp/gen/$1.sh"; }
# answers CASE GENERATOR_COMMAND [JQ_FILTER]: a flat new project; sets A (answers) and P (project folder)
answers() {
  mkdir -p "$tmp/ws/$1"
  A="$tmp/in/$1.json" P="$tmp/ws/$1/demo-app"
  jq -n --arg t "$P" --arg g "$2" --argjson m "$moments" '{
    name: "demo-app", target: $t, goal: "A small app for the check wiring tests.", platform: "web", package_manager: "none",
    generator: $g, needs: ["sh"], check: "true", test_file: "test/app.test.sh", test_paths: ["test/**"],
    runtime_paths: ["src/**"], preview: "echo started", preview_stop: "echo stopped", tracker: "file", writes: "auto",
    moments: $m, code_host: "git", account: "me", visibility: "private", design: "no", tag_format: "default",
    tag_format_text: "", mutation: "off", lookups: [] }' | jq "${3:-.}" >"$A"
}
# sc ARGS...: the scaffold script from a neutral folder; sets out (stdout and stderr) and rc
sc() { out="$(cd "$tmp/cwd" && env AGENT_KIT_CHECK_LOG="$tmp/checks.jsonl" bash "${SC:-$SCAFFOLD}" "$@" 2>&1)"; rc=$?; }
# scaffold: both calls of a new project for the answers in A; sets first_rc, out and rc (of the second call)
scaffold() {
  local files="$A.files"
  sc --answers "$A" --yes --stage generate; first_rc=$rc
  jq '[.generator_paths[] | {key: ., value: "A generated path"}] | from_entries' "$P/private/scaffold-state.json" >"$files" 2>/dev/null ||
    echo '{}' >"$files"
  sc --answers "$A" --generator-files "$files" --yes
}
# built LABEL: both calls succeed
built() {
  scaffold
  is "$1: the generator stage" "$EXIT_DONE" "$first_rc"
  exits "$1: the second call" "$EXIT_DONE"
}
# key FILTER [FILE]: a value of the project's adapter
key() { jq -r "$1" "${2:-$P/agent-kit.json}" 2>&1; }
# check_line [FILE]: the adapter's check command on one line
check_line() { key .check "${1:-$P/agent-kit.json}" | tr '\n' ' '; }
# starts LABEL TEXT PREFIX
starts() { [[ "$2" == "$3"* ]] || fail "$1: '$2' does not start with '$3'"; }
# ordered LABEL TEXT FIRST SECOND: both are there, FIRST before SECOND
ordered() {
  local head="${2%%"$4"*}"
  [[ "$2" == *"$3"* && "$2" == *"$4"* && "$head" == *"$3"* ]] || fail "$1: '$3' is not before '$4' in: $2"
}
# times TEXT PART: how often PART is in TEXT
times() { grep -oF -- "$2" <<<"$1" | grep -c .; }
# run_check [ADAPTER]: the adapter's check command in the project; sets out and rc
run_check() { out="$(cd "$P" && bash -c "$(key .check "${1:-$P/agent-kit.json}")" 2>&1)"; rc=$?; }
check_passes() { run_check "${2:-}"; exits "$1: the check command passes" "$EXIT_DONE"; }
# same_folder LABEL TEMPLATE_NAME COPY: the whole template folder was copied, byte for byte
same_folder() { diff -r "$TPL/$2" "$3" >/dev/null 2>&1 || fail "$1: $3 is not a copy of templates/project/$2"; }
# all_checks_pass LABEL DIR: every kit project check passes or does not apply, and the structure one passes
all_checks_pass() {
  out="$("$RUNNER" "$2" 2>&1)"; rc=$?
  exits "$1: every kit project check passes" "$EXIT_DONE"
  out="$("$RUNNER" "$2" --only folder-structure --all 2>&1)"; rc=$?
  matches "$1: folder-structure applies and passes" '^ok +folder-structure$' "$out"
}
# in_head DIR PATH: PATH is in the checked out commit
in_head() { git -C "$1" cat-file -e "HEAD:$2" 2>/dev/null; }
# cases FILE: "rule path count" of each case of a structure baseline
cases() { jq -r '.violations[] | "\(.rule) \(.path) \(.count)"' "$1" 2>&1; }
