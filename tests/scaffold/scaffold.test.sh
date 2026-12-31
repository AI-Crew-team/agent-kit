#!/usr/bin/env bash
# kit/skills/scaffold/scripts/scaffold.sh: creates a new project from an answers file. Every project here is made
# in a mktemp folder from a fixture generator (tests/fixtures/scaffold/). The package managers and `gh` are fakes first on PATH
# (nothing is downloaded, no account is touched); each case has its own check log, fixture log, package-manager log and fake gh state.
#
# Interface these tests fix (the builder implements exactly this):
#   bash scaffold.sh --answers FILE [--generator-files FILE] [--stage generate] [--yes] [--create-remote] [--tracker-setup]
#   bash scaffold.sh --help      exit 0; lists the flags, the step names and every answers field.
#   No action flag: print the plan, change nothing (no folder, no state file), exit 0. The plan names every kit path, the line
#     "whatever the generator writes", and each outward action by its flag (--create-remote, --tracker-setup).
#   --yes --stage generate: steps `target`, `generator`, `answers`; then store `generator_paths` (the top-level paths the
#     generator wrote, never `.git`) in the state file, print each on a line of its own, and stop with exit 0.
#   --yes --generator-files FILE: the steps `kit-files`, `install` (web app with a package manager only), `stack-check`, `commit`,
#     `dev-branch`, `check-commit`. FILE is a JSON map from a generator path to one plain line; a path on the stored list with no
#     line (or no FILE) is exit 2 naming the path, before anything is written to the project.
#   --create-remote / --tracker-setup: work without --yes; need `target` to `check-commit` finished, else exit 2 naming the first
#     missing step. --create-remote runs `scripts/code-host.sh create NAME ACCOUNT VISIBILITY`, records `remote-created`, pushes
#     `main` and `develop`, records `pushed`. --tracker-setup runs `scripts/tracker.sh setup-labels`, records `tracker-setup`.
#   A finished step is never repeated on a rerun (the generator step is exempt). SCAFFOLD_FAIL_AFTER=STEP stops the script, with a
#     non-zero exit, after STEP is recorded. Exit 0 done, 1 a failed generator or check or outward command, 2 a refusal.
#   State: JSON {"steps": [finished step names, in order], "generator_paths": [...], "failure": "..." (set when check-commit fails)}.
#     It starts at <parent>/.scaffold-state-<name>.json and moves to <target>/private/scaffold-state.json at step `answers`.
#   Answers file (flat JSON, written by the tests with jq): name, target (the project folder, absolute), goal, platform
#     (web|desktop|mobile|other), package_manager (pnpm|npm|none), generator, needs (array), check, test_paths (array), test_file,
#     runtime_paths (array), preview, preview_stop, tracker (file|github|agent:NAME), code_host (git|github), account, visibility
#     (private|public), design (yes|no), tag_format
#     (default|semver|own), tag_format_text, lookups (array of strings kept only in private/scaffold-answers.json).
#   mutation (on|ready|off), required. For on and ready also mutation_tool, mutation_reader (stryker|gremlins|mutmut|
#     cargo-mutants), mutation_test, mutation_install (all non-empty) and mutation_install_ok = "yes"; off ignores them. A
#     refusal is exit 2 naming the field. Step `mutation-tool`, right after `install`, runs mutation_install in the project
#     folder; a failure there is exit 1.
#   `writes` (auto|ask|never) and `moments` (an object with the eight moment keys, each a command, an `agent:` or
#     `owner:` line, or null) are required in both modes and written through unchanged to tracker.writes and tracker.moments.
#     `mode` is optional (new|adapt, default new). An agent:NAME tracker gets show, size, create_slice, new and file_bug as
#     agent: lines, plus writes and moments from the answers; never set_status or release_items. Adapt mode is tested in
#     tests/scaffold/adapt.test.sh.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/cases.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
# project_checks_pass LABEL DIR: every kit project check passes or does not apply
project_checks_pass() {
  local report
  report="$("$src/kit/bin/checks/project-checks" "$2" 2>&1)" || { echo "  $1: $report"; fails=$((fails+1)); }
}
readonly EXIT_REFUSED=2
readonly STRUCTURE_CALL='bash scripts/structure/check-structure.sh'
readonly UTC_TIME_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$'
readonly PREVIEW_PORT=4173
readonly UNIT_SEPARATOR='\037'
readonly LEFT_OVER_LINES=3
readonly GIT_EXEC_MODE=100755
readonly WIDTH_FIRST=1280
readonly WANT_STACK_CHECK_RUNS=2
readonly WANT_INSTALL_RUNS=2
readonly WANT_LABELS=16
readonly MOMENT_NUMBER=3
readonly WANT_DISTINCT_INSTRUCTIONS=5
readonly WANT_MOMENT_KEYS=10
readonly NOTE_TOUCH_STAMP=202001010000
readonly SIBLING_TOUCH_STAMP=202001020000
readonly OPEN_DIR_MODE=755
readonly FAILED_CASE_TAIL_LINES=5
readonly COPY_NOTE_LINE=5
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log" "$tmp/in" "$tmp/res"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$tmp/gitconfig"
{ cat "$tmp/gitconfig"; printf '[core]\n\thooksPath = %s/reject-hooks\n' "$tmp"; } >"$tmp/gitconfig-reject"
mkdir -p "$tmp/reject-hooks"
printf '#!/bin/sh\necho "remote: push rejected by the test" >&2\nexit 1\n' >"$tmp/reject-hooks/pre-receive"; chmod +x "$tmp/reject-hooks/pre-receive"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"

FIX="$src/tests/fixtures/scaffold"
sc="$src/kit/skills/scaffold/scripts/scaffold.sh"
tpl="$src/kit/templates/project"
budget="$(jq -r '.project_agents_bytes' "$src/kit/budgets.json")"
tpl_preview="$(jq -r '.preview' "$tpl/agent-kit.json")"
tpl_pstop="$(jq -r '.preview_stop' "$tpl/agent-kit.json")"
tpl_moments="$(jq -c '.tracker.moments' "$tpl/agent-kit.json")"

# Red until the script exists: stop here rather than print a failure for every check below.
[ -f "$sc" ] || { echo "  scaffold.sh: $sc does not exist"; exit 1; }

# The fakes: pnpm, npm and npx record their arguments; gh is the shared fake from lib.sh.
stub="$tmp/stub"; mkdir -p "$stub"
for t in pnpm npm npx; do cp "$FIX/fake-pm.sh" "$stub/$t"; chmod +x "$stub/$t"; done
install_fake_gh "$stub"
export PATH="$stub:$PATH"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }   # is LABEL EXPECTED ACTUAL
isnt() { [ "$2" != "$3" ] || { echo "  $1: unexpectedly '$3'"; fails=$((fails+1)); }; }
yes_() { local l="$1"; shift; "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }   # yes_ LABEL CMD...: CMD must succeed
no_() { local l="$1"; shift; ! "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }  # no_ LABEL CMD...: CMD must fail
cnt() { [ -f "$1" ] || { echo 0; return 0; }; grep -cF -- "$2" "$1" || true; }              # cnt FILE TEXT: lines holding TEXT
section() { awk -v h="## $2" '$0 == h {f=1; next} /^## / {f=0} f' "$1"; }                  # section FILE HEADING: lines under "## HEADING"

RICH='.package_manager = "pnpm" | .tracker = "github" | .code_host = "github" | .design = "yes"
  | .commit_style = "own" | .commit_style_text = "Start with a verb in the past tense, then a blank line, then why."
  | .tag_format = "own" | .tag_format_text = "ship-N, where N counts up from 1"'

XE=()   # extra environment for one sc call: NAME=VALUE words
FAIL=""; GEN_FAIL=""
# sc CASE ARGS...: run the script from a neutral folder with the case's own logs; sets out (stdout and stderr) and rc.
sc() {
  local c="$1"; shift
  local e=(AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks" FIXTURE_LOG="$tmp/log/$c.fix" PM_LOG="$tmp/log/$c.pm" FAKE_GH_DIR="$tmp/gh/$c")
  [ -z "$FAIL" ] || e+=(SCAFFOLD_FAIL_AFTER="$FAIL")
  [ -z "$GEN_FAIL" ] || e+=(GEN_FAIL="$GEN_FAIL")
  out="$(cd "$tmp/cwd" && env "${e[@]}" ${XE[@]+"${XE[@]}"} bash "${SC:-$sc}" "$@" 2>&1)"; rc=$?
}

# The default answers: a web app on the fixture stack, file tracker, plain git, no design, the kit's own commit and tag styles.
ans() {
  jq -n --arg t "$tmp/ws/$1/demo-app" --arg f "$FIX" --arg port "$PREVIEW_PORT" --argjson m "$tpl_moments" '{
    name: "demo-app", target: $t, goal: "A small app that says hello to the people at the front desk.",
    platform: "web", package_manager: "none",
    generator: ("sh " + $f + "/gen.sh"), needs: ["sh"],
    check: ("sh " + $f + "/check.sh"), test_paths: ["test/**"], test_file: "test/app.test.sh",
    runtime_paths: ["src/**", "package.json"],
    preview: ("echo http://localhost:" + $port), preview_stop: "echo stopped",
    tracker: "file", writes: "auto", moments: $m, code_host: "git", account: "me", visibility: "private",
    design: "no", tag_format: "default", tag_format_text: "",
    mutation: "off", lookups: []
  }'
}
# mk CASE [JQ_FILTER]: the case's folders and its answers file, with FILTER applied ($fix, $pv, $ps are set for it).
mk() {
  local c="$1"
  mkdir -p "$tmp/ws/$c" "$tmp/gh/$c"
  ans "$c" | jq --arg fix "$FIX" --arg pv "$tpl_preview" --arg ps "$tpl_pstop" --arg tmp "$tmp" "${2:-.}" >"$tmp/in/$c.json"
}
# use CASE: the globals for a case.
use() { A="$tmp/in/$1.json"; P="$tmp/ws/$1/demo-app"; G="$tmp/in/$1.files.json"; }
# st CASE: the state file now (the project's, once the answers step is done; else the parent's).
st() {
  if [ -f "$tmp/ws/$1/demo-app/private/scaffold-state.json" ]; then echo "$tmp/ws/$1/demo-app/private/scaffold-state.json"
  else echo "$tmp/ws/$1/.scaffold-state-demo-app.json"; fi
}
has_step() { jq -e --arg s "$2" '(.steps // []) | index($s) != null' "$(st "$1")" >/dev/null 2>&1; }
# mkfiles: the generator-files map for the case in use: one plain line for each path the first call stored.
mkfiles() {
  jq '[.generator_paths | . as $a | range(0; length) | {key: $a[.], value: "Generated line \(. + 1)"}] | from_entries' \
    "$P/private/scaffold-state.json" >"$G" 2>/dev/null || echo '{}' >"$G"
}
# go CASE: call 1, the generator-files map, call two. Sets r1 o1 r2 o2.
go() {
  use "$1"
  sc "$1" --answers "$A" --yes --stage generate; r1=$rc; o1=$out
  mkfiles
  sc "$1" --answers "$A" --generator-files "$G" --yes; r2=$rc; o2=$out
}
pmlog() { tr "$UNIT_SEPARATOR" ' ' <"$tmp/log/$1.pm" 2>/dev/null; }          # the package manager's calls, one per line
ghlog() { tr "$UNIT_SEPARATOR" ' ' <"$tmp/gh/$1/calls" 2>/dev/null; }          # the fake gh's calls, one per line
nlines() { local n; n="$(grep -c -- "$2" <<<"$1" || true)"; echo "$n"; }
parent_listing() { ls -A "$tmp/ws/$1" 2>&1; }

# inv LABEL: the project in use is finished: on the dev branch, one commit on main with develop at it, nothing uncommitted.
inv() {
  local l="$1" m d
  is "$l: on develop" develop "$(git -C "$P" symbolic-ref --short -q HEAD 2>&1)"
  m="$(git -C "$P" rev-parse -q --verify refs/heads/main 2>&1)"; d="$(git -C "$P" rev-parse -q --verify refs/heads/develop 2>&1)"
  [ -n "$m" ] && [ "$m" = "$d" ] || { echo "  $l: main ($m) and develop ($d) are not one commit"; fails=$((fails+1)); }
  is "$l: one commit on main" 1 "$(git -C "$P" rev-list --count main 2>&1)"
  is "$l: clean tree" "" "$(git -C "$P" status --porcelain 2>&1)"
}

# readme_check LABEL: README.md has a line for every name in `git ls-tree --name-only HEAD` plus private/ (the name in backticks,
# with or without a trailing slash), inside the section "What is in this folder".
readme_check() {
  local l="$1" sec n esc
  sec="$(section "$P/README.md" 'What is in this folder')"
  [ -n "$sec" ] || { echo "  $l: README.md has no section '## What is in this folder'"; fails=$((fails+1)); return 0; }
  for n in $(git -C "$P" ls-tree --name-only HEAD 2>/dev/null) private; do
    esc="${n//./\\.}"
    grep -qE "\`$esc(/[^\`]*)?\`" <<<"$sec" || { echo "  $l: README.md has no line for \`$n\`"; fails=$((fails+1)); }
  done
}

# agents_check LABEL: AGENTS.md has no placeholder left, no line 5 and no daily limit, and fits the budget.
agents_check() {
  local l="$1" f="$P/AGENTS.md" left bytes
  [ -f "$f" ] || { echo "  $l: AGENTS.md is missing"; fails=$((fails+1)); return 0; }
  left="$(sed -E 's/<(N|slug|branch|dev branch|type|id)>//g' "$f" | grep -nE '<[A-Za-z0-9][^>]*>' | head -n "$LEFT_OVER_LINES" || true)"
  is "$l: AGENTS.md angle-bracket placeholders" "" "$left"
  ! grep -qF 'Copy the sections below' "$f" || { echo "  $l: AGENTS.md keeps the template's line 5 ('Copy the sections below')"; fails=$((fails+1)); }
  ! grep -qiF 'daily limit' "$f" || { echo "  $l: AGENTS.md keeps the daily-limit sentence"; fails=$((fails+1)); }
  bytes="$(wc -c <"$f" | tr -d ' ')"
  [ "$bytes" -lt "$budget" ] || { echo "  $l: AGENTS.md is $bytes bytes, the budget is $budget"; fails=$((fails+1)); }
  grep -qE 'Stage: test.*Refs:|Refs:.*Stage: test' "$f" || { echo "  $l: AGENTS.md has no line naming both the Stage: test and the Refs: trailers"; fails=$((fails+1)); }
  grep -qE "dev branch \(\`?develop\`?\)" "$f" || { echo "  $l: AGENTS.md does not name develop as the dev branch"; fails=$((fails+1)); }
}

# mutation_want ANSWERS: the value agent-kit.json holds under "mutation" for those answers.
mutation_want() {
  jq -S -c 'if .mutation == "off" then false
    else {tool: .mutation_tool, reader: .mutation_reader, test: .mutation_test} + (if .mutation == "ready" then {enabled: false} else {} end) end' "$1"
}

# local_checks LABEL: what every finished local run holds, whatever the answers: D4, D8, D16 and the files the kit adds.
local_checks() {
  local l="$1" k key f
  inv "$l"
  k="$P/agent-kit.json"
  yes_ "$l: agent-kit.json is valid JSON" jq -e . "$k"
  for key in check test_paths environments preview preview_stop land smoke smoke_prod e2e runtime_paths tracker code_host; do
    is "$l: agent-kit.json has $key" true "$(jq --arg k "$key" 'has($k)' "$k" 2>&1)"
  done
  # Every tracker block, an agent: one too, is writes, show, new, create_slice, file_bug and the eight moments;
  # no set_status, no release_items. writes and moments are the answers', written through unchanged.
  for key in writes show new create_slice file_bug moments; do
    [ -n "$(jq -r --arg k "$key" '.tracker[$k] // empty' "$k" 2>/dev/null)" ] || { echo "  $l: agent-kit.json lacks tracker.$key"; fails=$((fails+1)); }
  done
  # The eight moments of the answers plus the two autoloop moments, which are null unless the answers set them
  is "$l: tracker.moments has the eight moment keys and the two autoloop keys" \
    '["autoloop-resumed","autoloop-stopped","build-finished","build-started","landed","planning-started","release-checked","released","sent-back","spec-approved"]' \
    "$(jq -c '.tracker.moments | keys' "$k" 2>&1)"
  is "$l: tracker.writes is the answer" "$(jq -r .writes "$A")" "$(jq -r .tracker.writes "$k" 2>&1)"
  is "$l: tracker.moments is the answers' moments, unchanged, plus null for an autoloop moment they do not set" \
    "$(jq -S -c '{"autoloop-stopped": null, "autoloop-resumed": null} + .moments' "$A")" "$(jq -S -c .tracker.moments "$k" 2>&1)"
  is "$l: agent-kit.json has no autoloop key (off when missing)" false "$(jq 'has("autoloop")' "$k" 2>&1)"
  # The name in agent-kit.json matches the tracker answer, in the words the AGENTS.md "Task tracking" section uses for it.
  case "$(jq -r .tracker "$A")" in
    github) is "$l: tracker.name" "GitHub issues" "$(jq -r .tracker.name "$k" 2>&1)" ;;
    file)   is "$l: tracker.name" "the file tracker" "$(jq -r .tracker.name "$k" 2>&1)" ;;
    agent:*) is "$l: tracker.name" "$(jq -r .tracker "$A" | sed 's/^agent://')" "$(jq -r .tracker.name "$k" 2>&1)" ;;
  esac
  for key in set_status release_items; do is "$l: agent-kit.json has no tracker.$key" false "$(jq --arg k "$key" '.tracker | has($k)' "$k" 2>&1)"; done
  project_checks_pass "$l: every kit project check passes (tracker-moments among them)" "$P"
  for key in open_item open merge revert; do
    [ -n "$(jq -r --arg k "$key" '.code_host[$k] // empty' "$k" 2>/dev/null)" ] || { echo "  $l: agent-kit.json lacks code_host.$key"; fails=$((fails+1)); }
  done
  is "$l: agent-kit.json has the mutation key" true "$(jq 'has("mutation")' "$k" 2>&1)"
  is "$l: mutation" "$(mutation_want "$A")" "$(jq -S -c .mutation "$k" 2>&1)"
  yes_ "$l: the mutation-configured project check passes" bash "$src/kit/project-checks/mutation-configured.sh" "$P"
  for key in kind release; do is "$l: agent-kit.json has no $key" false "$(jq --arg k "$key" 'has($k)' "$k" 2>&1)"; done
  # the new checks come first (tests/scaffold-checks/ holds which), then the check as it was
  want_check="( $(jq -r .check "$A") ) && scripts/check-tests.sh"; want_check="${want_check//$'\n'/ }"
  got_check="$(jq -r .check "$k" 2>&1 | tr '\n' ' ')"; got_check="${got_check% }"
  [[ "$got_check" == "$STRUCTURE_CALL"*"$want_check" ]] ||
    { echo "  $l: check is not the structure check, then '$want_check': $got_check"; fails=$((fails+1)); }
  is "$l: test_paths" "$(jq -c .test_paths "$A")" "$(jq -c .test_paths "$k" 2>&1)"
  is "$l: runtime_paths" "$(jq -c .runtime_paths "$A")" "$(jq -c .runtime_paths "$k" 2>&1)"
  is "$l: preview" "$(jq -r .preview "$A")" "$(jq -r .preview "$k" 2>&1)"
  is "$l: preview_stop" "$(jq -r .preview_stop "$A")" "$(jq -r .preview_stop "$k" 2>&1)"
  is "$l: risk_paths" '[]' "$(jq -c .risk_paths "$k" 2>&1)"
  is "$l: dev branch" develop "$(jq -r .environments.dev.branch "$k" 2>&1)"
  is "$l: prod branch" main "$(jq -r .environments.prod.branch "$k" 2>&1)"
  is "$l: dev address stays the template's" "$(jq -r .environments.dev.address "$tpl/agent-kit.json")" "$(jq -r .environments.dev.address "$k" 2>&1)"
  for key in .environments.dev.deploy .environments.prod.deploy .smoke .smoke_prod .e2e .land .code_host; do
    is "$l: $key equals the template's" "$(jq -c "$key" "$tpl/agent-kit.json")" "$(jq -c "$key" "$k" 2>&1)"
  done
  # the copied scripts: the adapters the answers chose, executable, in the index as executable too
  for f in code-host.sh land.sh check-tests.sh; do yes_ "$l: scripts/$f is executable" test -x "$P/scripts/$f"; done
  yes_ "$l: scripts/land.sh is the template's" cmp -s "$P/scripts/land.sh" "$tpl/land.sh"
  yes_ "$l: scripts/check-tests.sh is the template's" cmp -s "$P/scripts/check-tests.sh" "$tpl/check-tests.sh"
  # what a shell runs by its name is executable; the modules, settings and docs of the copied folders need not be
  local mode f
  while read -r mode _ _ f; do
    [[ "$f" == *.sh || "$(git -C "$P" show ":$f" | head -n 1)" == '#!'* ]] || continue
    is "$l: $f mode in git" "$GIT_EXEC_MODE" "$mode"
  done < <(git -C "$P" ls-files -s -- scripts)
  # CLAUDE.md, .gitignore, nothing of private/ in the commit
  is "$l: CLAUDE.md" "@AGENTS.md" "$(cat "$P/CLAUDE.md" 2>&1)"
  for f in 'private/' '.worktrees/'; do
    is "$l: .gitignore has $f once" 1 "$(grep -cxF -- "$f" "$P/.gitignore" 2>/dev/null || true)"
  done
  is "$l: private/ is not committed" "" "$(git -C "$P" ls-files -- private)"
  yes_ "$l: private/scaffold-state.json is written" test -f "$P/private/scaffold-state.json"
  # D16: the stored answers equal the answers passed
  is "$l: private/scaffold-answers.json equals the answers" "$(jq -S . "$A")" "$(jq -S . "$P/private/scaffold-answers.json" 2>&1)"
  readme_check "$l"
  agents_check "$l"
  # the first commit is the whole project: the state is complete
  is "$l: steps recorded, in order" '["target","generator","answers","kit-files","stack-check","commit","dev-branch","check-commit"]' \
    "$(jq -c '(.steps // []) - ["install", "mutation-tool"]' "$P/private/scaffold-state.json" 2>&1)"
}

# =============================================================================================================================
# --help
# =============================================================================================================================
t_help() {
sc help --help
check "--help exits 0" 0 "$rc"
for w in --answers --stage generate --generator-files --yes --create-remote --tracker-setup \
  target generator answers kit-files install stack-check commit dev-branch check-commit remote-created pushed tracker-setup SCAFFOLD_FAIL_AFTER \
  name goal platform package_manager needs check test_paths test_file runtime_paths preview preview_stop tracker code_host account visibility \
  design commit_style commit_style_text tag_format tag_format_text lookups; do
  contains "--help lists $w" "$w" "$out"
done
# The answers fields of both modes, and what adapt mode is called
for w in mode adapt layout committed private writes moments sizes dev_branch prod_branch dev_deploy prod_deploy smoke smoke_prod e2e \
  migrate_old_keys kit-setup; do
  contains "--help lists $w" "$w" "$out"
done
lacks "--help names no baseline step (the baseline offer is a question in the skill)" baseline "$out"
for w in mutation-tool mutation_tool mutation_reader mutation_test mutation_install mutation_install_ok; do
  contains "--help lists $w" "$w" "$out"
done
grep -qE '^[[:space:]]+mutation[[:space:]]' <<<"$out" || { echo "  --help has no answers-field line for mutation"; fails=$((fails+1)); }
# the new step stands between install and stack-check in the list of steps
li="$(grep -nE '^[[:space:]]+install[[:space:]]' <<<"$out" | head -1 | cut -d: -f1)"
lm="$(grep -nE '^[[:space:]]+mutation-tool[[:space:]]' <<<"$out" | head -1 | cut -d: -f1)"
ls_="$(grep -nE '^[[:space:]]+stack-check[[:space:]]' <<<"$out" | head -1 | cut -d: -f1)"
{ [ -n "$li" ] && [ -n "$lm" ] && [ -n "$ls_" ] && [ "$li" -lt "$lm" ] && [ "$lm" -lt "$ls_" ]; } ||
  { echo "  --help does not list the step mutation-tool between install and stack-check"; fails=$((fails+1)); }

# =============================================================================================================================
# The usual refusals (exit 2): nothing is created
# =============================================================================================================================
}
t_bad() {
mk bad; use bad
sc bad; check "no arguments" "$EXIT_REFUSED" "$rc"
sc bad --answers "$A" --bogus; check "an unknown flag" "$EXIT_REFUSED" "$rc"
sc bad --answers "$tmp/in/missing.json"; check "an answers file that does not exist" "$EXIT_REFUSED" "$rc"
echo '{"name": ' >"$tmp/in/broken.json"
sc bad --answers "$tmp/in/broken.json" --yes; check "an answers file that is not JSON" "$EXIT_REFUSED" "$rc"
jq 'del(.generator)' "$A" >"$tmp/in/nogen.json"
sc bad --answers "$tmp/in/nogen.json" --yes; check "an answers file without generator" "$EXIT_REFUSED" "$rc"; contains "the missing field is named" generator "$out"
jq '.name = "../evil"' "$A" >"$tmp/in/evil.json"
sc bad --answers "$tmp/in/evil.json" --yes; check "a name with a slash" "$EXIT_REFUSED" "$rc"
is "bad answers created nothing" "" "$(parent_listing bad)"

# =============================================================================================================================
# D2: no flag, no change
# =============================================================================================================================
}
t_plan() {
mk plan "$(printf '%s' '.platform="web" | .package_manager="pnpm" | .tracker="github" | .code_host="github" | .design="yes"')"; use plan
before="$(parent_listing plan)"
sc plan --answers "$A"
check "the plan: exit 0" 0 "$rc"
is "the plan changes nothing in the parent folder" "$before" "$(parent_listing plan)"
[ ! -e "$P" ] || { echo "  the plan created the project folder"; fails=$((fails+1)); }
for w in scripts/tracker.sh scripts/code-host.sh scripts/land.sh scripts/check-tests.sh agent-kit.json AGENTS.md CLAUDE.md README.md .gitignore \
  .mcp.json docs/design private/ 'whatever the generator writes' --create-remote --tracker-setup; do
  contains "the plan names $w" "$w" "$out"
done
[ ! -s "$tmp/gh/plan/calls" ] || { echo "  the plan called gh"; fails=$((fails+1)); }
[ ! -s "$tmp/log/plan.pm" ] || { echo "  the plan called a package manager"; fails=$((fails+1)); }
[ ! -s "$tmp/log/plan.fix" ] || { echo "  the plan ran the generator"; fails=$((fails+1)); }

# =============================================================================================================================
# The base project: file tracker, plain git, a web app with no package manager (D1, D4, D8, D16, D18's order, D19 in iso below)
# =============================================================================================================================
}
t_base() {
mk base; go base
check "base: call 1" 0 "$r1"; check "base: call two" 0 "$r2"
contains "call 1 says what the generator wrote: src" src "$o1"
for p in src test package.json; do
  grep -qE "^[[:space:]-]*$p\$" <<<"$o1" || { echo "  base: call 1 does not print the path $p on a line of its own"; fails=$((fails+1)); }
done
is "base: the stored list" '["package.json","src","test"]' "$(jq -c '.generator_paths | sort' "$P/private/scaffold-state.json" 2>&1)"
is "base: the parent keeps only the project (state moved, nothing else)" demo-app "$(parent_listing base)"
local_checks base
# the kit's adapters for file and git
yes_ "base: scripts/tracker.sh is executable" test -x "$P/scripts/tracker.sh"
yes_ "base: scripts/tracker.sh is the file adapter" cmp -s "$P/scripts/tracker.sh" "$tpl/trackers/file.sh"
yes_ "base: scripts/code-host.sh is the git adapter" cmp -s "$P/scripts/code-host.sh" "$tpl/code-hosts/git.sh"
is "base: tracker keys are the template's (compared with sorted keys: the two autoloop moments are added, and where the script puts them is no contract)" "$(jq -S -c .tracker "$tpl/agent-kit.json")" "$(jq -S -c .tracker "$P/agent-kit.json" 2>&1)"
# a web app with package_manager none: no install, no browser entry
[ ! -s "$tmp/log/base.pm" ] || { echo "  base: a package manager was called with package_manager none"; fails=$((fails+1)); }
[ ! -e "$P/.mcp.json" ] || { echo "  base: .mcp.json exists with package_manager none"; fails=$((fails+1)); }
[ ! -e "$P/docs/design" ] || { echo "  base: docs/design exists with design no"; fails=$((fails+1)); }
! grep -qxF 'node_modules/' "$P/.gitignore" || { echo "  base: .gitignore has node_modules/ with package_manager none"; fails=$((fails+1)); }
# the README: the goal, the generator's lines next to their paths
contains "base: README.md has the goal" "$(jq -r .goal "$A")" "$(cat "$P/README.md" 2>&1)"
for p in src test package.json; do
  line="$(grep -F "Generated line" "$P/README.md" | grep -F "\`$p" || true)"
  [ -n "$line" ] || { echo "  base: README.md has no generator line next to \`$p\`"; fails=$((fails+1)); }
done
# AGENTS.md: the answers' slots and the defaults
ag="$P/AGENTS.md"
grep -qE 'Theme first: .?light' "$ag" || { echo "  base: AGENTS.md theme is not light"; fails=$((fails+1)); }
grep -qE "Width first: .?$WIDTH_FIRST" "$ag" || { echo "  base: AGENTS.md width is not $WIDTH_FIRST"; fails=$((fails+1)); }
grep -qE 'Sign-in on a preview: .?none' "$ag" || { echo "  base: AGENTS.md sign-in is not none"; fails=$((fails+1)); }
contains "base: AGENTS.md never-touch default" "production config and real user data" "$(cat "$ag")"
contains "base: AGENTS.md specs default" 'docs/specs/<N>-<slug>.md' "$(cat "$ag")"
contains "base: AGENTS.md glossary default" GLOSSARY.md "$(cat "$ag")"
contains "base: AGENTS.md decisions default" docs/adr/ "$(cat "$ag")"
grep -qE 'Full E2E suite: .?none yet' "$ag" || { echo "  base: AGENTS.md full E2E suite is not 'none yet'"; fails=$((fails+1)); }
grep -qE 'Per-release review: .?none' "$ag" || { echo "  base: AGENTS.md per-release review is not none"; fails=$((fails+1)); }
contains "base: AGENTS.md risk areas say none yet" "none yet" "$(section "$ag" 'Risk areas')"
grep -qE 'Design boards for a changed screen: .?none' "$ag" || { echo "  base: AGENTS.md design boards are not none"; fails=$((fails+1)); }
! grep -qF 'docs/design' "$ag" || { echo "  base: AGENTS.md names docs/design with design no"; fails=$((fails+1)); }
contains "base: AGENTS.md start-the-app is the preview command" "$(jq -r .preview "$A")" "$(cat "$ag")"
contains "base: AGENTS.md check command" "$(jq -r .check "$A")" "$(cat "$ag")"
contains "base: AGENTS.md commit rule" "Conventional Commits 1.0.0" "$(section "$ag" 'Branches and worktrees')"
contains "base: AGENTS.md tag format (kit default)" "release-YYYY-MM-DD.N" "$(section "$ag" 'Merging and releasing')"
contains "base: AGENTS.md says how items are filed (file tracker)" "tracker.sh new" "$(cat "$ag")"   # a test author's guess: the brief says only "how items are filed"
# D1: the flow's first steps work on the new project
id="$(cd "$P" && printf 'First item\nWhat it needs.\n' | bash scripts/tracker.sh new XS 2>&1 | tail -1)"
isnt "D1: new prints an id" "" "$id"
( cd "$P" && scripts/tracker.sh show "$id" >/dev/null 2>&1 ); check "D1: tracker show" 0 $?
is "D1: tracker size" XS "$(cd "$P" && scripts/tracker.sh size "$id" 2>&1)"
is "D1: clean tree after filing an item" "" "$(git -C "$P" status --porcelain 2>&1)"
head="$(git -C "$P" rev-parse HEAD)"
( cd "$P" && AGENT_KIT_CHECK_LOG="$tmp/log/base.checks" "$src/kit/bin/checks/check-commit" "$head" >/dev/null 2>&1 ); check "D1: check-commit HEAD" 0 $?
is "D1: check-commit recorded a pass for HEAD" 1 "$(jq -s --arg s "$head" '[.[] | select(.sha == $s and .result == "pass")] | length' "$tmp/log/base.checks" 2>&1)"
is "base: the stack check ran for stack-check and check-commit only" "$WANT_STACK_CHECK_RUNS" "$(cnt "$tmp/log/base.fix" check)"
is "base: the generator ran once" 1 "$(cnt "$tmp/log/base.fix" gen)"
[ ! -e "$HOME/.local/state/agent-kit/checks.jsonl" ] || { echo "  base: a check was logged under the home folder, not AGENT_KIT_CHECK_LOG"; fails=$((fails+1)); }
# a complete rerun repeats nothing
sc base --answers "$A" --generator-files "$G" --yes
check "base: a rerun of a finished project" 0 "$rc"
is "base: the rerun made no commit" "$head" "$(git -C "$P" rev-parse HEAD 2>&1)"
is "base: the rerun did not run the generator" 1 "$(cnt "$tmp/log/base.fix" gen)"
# D5: different answers after the answers step are refused; the generator-files map is not part of the answers
jq '.visibility = "public"' "$A" >"$tmp/in/base-diff.json"
sc base --answers "$tmp/in/base-diff.json" --generator-files "$G" --yes
check "D5: a rerun with different answers" "$EXIT_REFUSED" "$rc"; contains "D5: the differing field is named" visibility "$out"
is "D5: the refused rerun changed nothing" "$head" "$(git -C "$P" rev-parse HEAD 2>&1)"
jq '. + {"extra/never/used": "x"}' "$G" >"$tmp/in/base-files2.json"
sc base --answers "$A" --generator-files "$tmp/in/base-files2.json" --yes
check "D5: a rerun with another generator-files map" 0 "$rc"

# =============================================================================================================================
# D18: order checks
# =============================================================================================================================
}
t_failcheck() {
mk failcheck '.check = "sh \($fix)/check-fail.sh"'; go failcheck
check "D18: a failing stack check, call 1" 0 "$r1"
check "D18: a failing stack check is exit 1" 1 "$r2"
contains "D18: the check's own output is shown" FIXTURE-CHECK-FAILED "$o2"
[ -d "$P/src" ] || { echo "  D18: the folder is not left in place after a failed check"; fails=$((fails+1)); }
no_ "D18: no commit exists after a failed check" git -C "$P" rev-parse -q --verify HEAD
no_ "D18: no develop branch after a failed check" git -C "$P" rev-parse -q --verify refs/heads/develop
no_ "D18: stack-check is not recorded after a failed check" jq -e '.steps | index("stack-check") != null' "$P/private/scaffold-state.json"
}
t_strict() {
mk strict '.generator = "sh \($fix)/gen-strict.sh"'; go strict
check "D18: a generator that refuses a non-empty folder, call 1" 0 "$r1"
check "D18: a generator that refuses a non-empty folder, call two" 0 "$r2"
inv "D18 strict"

# check-commit failing after the commit: the failure is in the state file; outward flags are refused
}
t_cfailc() {
mk cfailc '.check = "sh \($fix)/check-fail-after-commit.sh" | .code_host = "github"'; go cfailc
check "check-commit failure: call two is exit 1" 1 "$r2"
isnt "check-commit failure: written into the state file" "" "$(jq -r '.failure // empty' "$P/private/scaffold-state.json" 2>&1)"
contains "check-commit failure: names the step" check-commit "$(jq -r '.failure // empty' "$P/private/scaffold-state.json" 2>&1)"
sc cfailc --answers "$A" --create-remote
check "check-commit failure: --create-remote is refused" "$EXIT_REFUSED" "$rc"; contains "check-commit failure: the missing step is named" check-commit "$out"
[ ! -s "$tmp/gh/cfailc/calls" ] || { echo "  check-commit failure: gh was called"; fails=$((fails+1)); }
is "check-commit failure: no origin" "" "$(git -C "$P" remote)"

# =============================================================================================================================
# The rich project: web app with pnpm, hosted tracker and code host, design, the person's own commit and tag text (D3, D10, D16)
# =============================================================================================================================
}
t_rich() {
mk rich "$RICH"; go rich
check "rich: call 1" 0 "$r1"; check "rich: call two" 0 "$r2"
local_checks rich
yes_ "rich: scripts/tracker.sh is the GitHub adapter" cmp -s "$P/scripts/tracker.sh" "$tpl/trackers/github.sh"
yes_ "rich: scripts/code-host.sh is the GitHub adapter" cmp -s "$P/scripts/code-host.sh" "$tpl/code-hosts/github.sh"
yes_ "rich: docs/design/.gitkeep exists" test -f "$P/docs/design/.gitkeep"
yes_ "rich: docs/design/.gitkeep is committed" git -C "$P" ls-files --error-unmatch docs/design/.gitkeep
grep -qE 'Design boards for a changed screen: .?`?docs/design/' "$P/AGENTS.md" || { echo "  rich: AGENTS.md design boards are not docs/design/"; fails=$((fails+1)); }
contains "Conventional Commits: AGENTS.md names the spec whatever an old commit_style says" "Conventional Commits 1.0.0" "$(section "$P/AGENTS.md" 'Branches and worktrees')"
lacks "Conventional Commits: an old commit_style_text is not written" "$(jq -r .commit_style_text "$A")" "$(cat "$P/AGENTS.md")"
is "Conventional Commits: the first commit's subject" "chore: start the project from the kit's template" "$(git -C "$P" log --reverse --format=%s | head -n 1)"
jq -e --arg re "$UTC_TIME_RE" '.commits_since | test($re)' "$P/agent-kit.json" >/dev/null 2>&1 || { echo "  rich: agent-kit.json has no commits_since time"; fails=$((fails+1)); }
cmp -s "$src/kit/templates/git-hooks/commit-msg" "$P/.git/hooks/commit-msg" || { echo "  rich: the commit-msg hook is not installed"; fails=$((fails+1)); }
cmp -s "$src/kit/templates/git-hooks/pre-push" "$P/.git/hooks/pre-push" || { echo "  rich: the pre-push hook is not installed"; fails=$((fails+1)); }
cmp -s "$src/kit/templates/project/check-commits.sh" "$P/.git/hooks/check-commits.sh" || { echo "  rich: the hook's checker is not installed"; fails=$((fails+1)); }
contains "rich: says the hook is installed" "Installed the commit message hook" "$o2"
contains "D16: AGENTS.md has the tag format, word for word, under Merging and releasing" "$(jq -r .tag_format_text "$A")" "$(section "$P/AGENTS.md" 'Merging and releasing')"
# D10: pnpm
yes_ "D10: .mcp.json is committed" git -C "$P" ls-files --error-unmatch .mcp.json
is "D10: .mcp.json holds the pnpm entry" "$(jq -S -c .mcpServers.playwright "$tpl/mcp-playwright.json")" "$(jq -S -c .mcpServers.playwright "$P/.mcp.json" 2>&1)"
pm="$(pmlog rich)"
grep -qE '^pnpm add .*@playwright/mcp@(latest|[0-9]+\.[0-9]+[^ ]*)( |$)' <<<"$pm" || { echo "  D10: no 'pnpm add ... @playwright/mcp@<version>' call: $pm"; fails=$((fails+1)); }
grep -E '^pnpm add ' <<<"$pm" | grep -qE -- '(-D|--save-dev)' || { echo "  D10: the package is not a dev dependency"; fails=$((fails+1)); }
grep -E '^pnpm add ' <<<"$pm" | grep -qE -- '(--save-exact|(^| )-E( |$))' || { echo "  D10: the package is not added exact (--save-exact or -E)"; fails=$((fails+1)); }
! grep -E '^pnpm add ' <<<"$pm" | grep -qE -- '(^| )(-w|--workspace-root)( |$)' || { echo "  D10: pnpm add uses -w / --workspace-root in a folder with no workspace (real pnpm refuses it): $pm"; fails=$((fails+1)); }
grep -qF 'playwright-mcp install-browser chromium' <<<"$pm" || { echo "  D10: the browser is not downloaded: $pm"; fails=$((fails+1)); }
add_line="$(grep -nE '^pnpm add ' <<<"$pm" | head -1 | cut -d: -f1)"; br_line="$(grep -nF 'install-browser' <<<"$pm" | head -1 | cut -d: -f1)"
[ -n "$add_line" ] && [ -n "$br_line" ] && [ "$add_line" -lt "$br_line" ] || { echo "  D10: the browser is downloaded before the package is added"; fails=$((fails+1)); }
grep -qxF 'node_modules/' "$P/.gitignore" || { echo "  rich: .gitignore lacks node_modules/"; fails=$((fails+1)); }
yes_ "rich: the lockfile is committed" git -C "$P" ls-files --error-unmatch pnpm-lock.yaml
is "rich: node_modules is not committed" "" "$(git -C "$P" ls-files -- node_modules)"
readme="$(cat "$P/README.md")"
contains "rich: README.md has a line for node_modules/" 'node_modules/' "$readme"
contains "rich: README.md has a line for the lockfile" 'pnpm-lock.yaml' "$readme"
# D3: --yes alone calls no fake-CLI command and pushes nothing
[ ! -s "$tmp/gh/rich/calls" ] || { echo "  D3: --yes alone called gh: $(ghlog rich)"; fails=$((fails+1)); }
is "D3: --yes alone made no remote" "" "$(git -C "$P" remote)"
is "D3: --yes alone made no remote branch" "" "$(git -C "$P" for-each-ref refs/remotes)"
# D3: --create-remote (no --yes) creates once and lands both branches
sc rich --answers "$A" --create-remote
check "D3: --create-remote" 0 "$rc"
is "D3: create ran once" 1 "$(nlines "$(ghlog rich)" '^repo create ')"
is "D3: the repository (account me, private)" "fakeuser/demo-app private" "$(cat "$tmp/gh/rich/repos-created" 2>&1)"
bare="$tmp/gh/rich/remotes/fakeuser/demo-app.git"
is "D3: main landed in the remote" "$(git -C "$P" rev-parse main)" "$(git -C "$bare" rev-parse -q --verify refs/heads/main 2>&1)"
is "D3: develop landed in the remote" "$(git -C "$P" rev-parse develop)" "$(git -C "$bare" rev-parse -q --verify refs/heads/develop 2>&1)"
yes_ "D3: origin/develop exists" git -C "$P" rev-parse -q --verify refs/remotes/origin/develop
is "D3: origin is the new repository" "file://$bare" "$(git -C "$P" remote get-url origin 2>&1)"
is "D3: the main folder is still on develop" develop "$(git -C "$P" symbolic-ref --short -q HEAD)"
for s in remote-created pushed; do yes_ "D3: $s is recorded" jq -e --arg s "$s" '.steps | index($s) != null' "$P/private/scaffold-state.json"; done
sc rich --answers "$A" --create-remote
check "D3: --create-remote again" 0 "$rc"
is "D3: a second --create-remote runs create no more" 1 "$(nlines "$(ghlog rich)" '^repo create ')"
# D3: --tracker-setup runs the setup once
sc rich --answers "$A" --tracker-setup
check "D3: --tracker-setup" 0 "$rc"
is "D3: setup-labels created the sixteen labels" "$WANT_LABELS" "$(nlines "$(ghlog rich)" '^label create ')"
yes_ "D3: tracker-setup is recorded" jq -e '.steps | index("tracker-setup") != null' "$P/private/scaffold-state.json"
sc rich --answers "$A" --tracker-setup
check "D3: --tracker-setup again" 0 "$rc"
is "D3: a second --tracker-setup does it no more" "$WANT_LABELS" "$(nlines "$(ghlog rich)" '^label create ')"
is "D3: the outward flags left the tree clean" "" "$(git -C "$P" status --porcelain 2>&1)"

# D3: an organisation account, public
}
t_acme() {
mk acme '.code_host = "github" | .account = "acme" | .visibility = "public"'; go acme
check "acme: local run" 0 "$r2"
sc acme --answers "$A" --create-remote
check "acme: --create-remote" 0 "$rc"
is "D3: the repository (account acme, public)" "acme/demo-app public" "$(cat "$tmp/gh/acme/repos-created" 2>&1)"
# D3: the create step failing leaves no origin
}
t_cfail() {
mk cfail '.code_host = "github"'; go cfail
check "D3: the local run before a failing create" 0 "$r2"
XE=(FAKE_GH_FAIL=1); sc cfail --answers "$A" --create-remote; XE=()
isnt "D3: a failing create is not exit 0" 0 "$rc"
is "D3: a failing create leaves no origin" "" "$(git -C "$P" remote)"
no_ "D3: a failing create is not recorded" jq -e '(.steps | index("remote-created") != null) or (.steps | index("pushed") != null)' "$P/private/scaffold-state.json"
# D3: the push failing after a successful create
}
t_pfail() {
mk pfail '.code_host = "github"'; go pfail
bare="$tmp/gh/pfail/remotes/fakeuser/demo-app.git"
XE=(GIT_CONFIG_GLOBAL="$tmp/gitconfig-reject"); sc pfail --answers "$A" --create-remote; XE=()
isnt "D3: a failing push is not exit 0" 0 "$rc"
is "D3: a failing push removes origin" "" "$(git -C "$P" remote)"
yes_ "D3: a failing push keeps remote-created in the state file" jq -e '.steps | index("remote-created") != null' "$P/private/scaffold-state.json"
no_ "D3: a failing push does not record pushed" jq -e '.steps | index("pushed") != null' "$P/private/scaffold-state.json"
contains "D3: a failing push prints the repository's link" "remotes/fakeuser/demo-app" "$out"
is "D3: the repository stays" 1 "$(nlines "$(ghlog pfail)" '^repo create ')"
sc pfail --answers "$A" --create-remote
check "D3: the rerun after a failed push" 0 "$rc"
is "D3: the rerun skips create" 1 "$(nlines "$(ghlog pfail)" '^repo create ')"
is "D3: the rerun re-adds origin from the stored link" "file://$bare" "$(git -C "$P" remote get-url origin 2>&1)"
is "D3: the rerun pushed main" "$(git -C "$P" rev-parse main)" "$(git -C "$bare" rev-parse -q --verify refs/heads/main 2>&1)"
is "D3: the rerun pushed develop" "$(git -C "$P" rev-parse develop)" "$(git -C "$bare" rev-parse -q --verify refs/heads/develop 2>&1)"
yes_ "D3: pushed is recorded after the rerun" jq -e '.steps | index("pushed") != null' "$P/private/scaffold-state.json"
# D3: an outward flag before the local steps are finished is exit 2 naming the missing step
}
t_early() {
mk early; use early
sc early --answers "$A" --create-remote
check "D3: --create-remote with nothing done" "$EXIT_REFUSED" "$rc"; contains "D3: the first missing step is named" target "$out"
[ ! -e "$P" ] || { echo "  D3: --create-remote created the project folder"; fails=$((fails+1)); }
}
t_early2() {
mk early2 '.code_host = "github" | .tracker = "github"'; use early2
sc early2 --answers "$A" --yes --stage generate; mkfiles
FAIL=stack-check; sc early2 --answers "$A" --generator-files "$G" --yes; FAIL=""
isnt "D3: the fail hook stops the script" 0 "$rc"
sc early2 --answers "$A" --create-remote
check "D3: --create-remote after stack-check only" "$EXIT_REFUSED" "$rc"; contains "D3: the missing step is named" commit "$out"
sc early2 --answers "$A" --tracker-setup
check "D3: --tracker-setup after stack-check only" "$EXIT_REFUSED" "$rc"
[ ! -s "$tmp/gh/early2/calls" ] || { echo "  D3: an early outward flag called gh: $(ghlog early2)"; fails=$((fails+1)); }
is "D3: an early outward flag made no origin" "" "$(git -C "$P" remote 2>/dev/null)"

# =============================================================================================================================
# D10 with npm, and the other commit and tag choices; D6 below
# =============================================================================================================================
}
t_npm() {
mk npm '.package_manager = "npm" | .commit_style = "conventional" | .tag_format = "semver"'; go npm
check "npm: call two" 0 "$r2"
local_checks npm
is "D10: .mcp.json holds the npm entry" "$(jq -S -c .mcpServers.playwright "$tpl/mcp-playwright.npm.json")" "$(jq -S -c .mcpServers.playwright "$P/.mcp.json" 2>&1)"
pm="$(pmlog npm)"
grep -qE '^npm (install|i|add) .*@playwright/mcp@(latest|[0-9]+\.[0-9]+[^ ]*)( |$)' <<<"$pm" || { echo "  D10: no 'npm install ... @playwright/mcp@<version>' call: $pm"; fails=$((fails+1)); }
grep -E '^npm ' <<<"$pm" | grep -qE -- '(--save-exact|(^| )-E( |$))' || { echo "  D10: the package is not added exact with npm (--save-exact or -E)"; fails=$((fails+1)); }
grep -E '^npm ' <<<"$pm" | grep -qE -- '(-D|--save-dev)' || { echo "  D10: the package is not a dev dependency with npm"; fails=$((fails+1)); }
grep -qF 'playwright-mcp install-browser chromium' <<<"$pm" || { echo "  D10: the browser is not downloaded with npm: $pm"; fails=$((fails+1)); }
is "D10: pnpm was not called for an npm project" 0 "$(nlines "$pm" '^pnpm ')"
yes_ "D10: package-lock.json is committed" git -C "$P" ls-files --error-unmatch package-lock.json
contains "npm: README.md has a line for the lockfile" 'package-lock.json' "$(cat "$P/README.md")"
contains "npm: AGENTS.md has Conventional Commits" "Conventional Commits" "$(section "$P/AGENTS.md" 'Branches and worktrees')"
contains "npm: AGENTS.md has the semver tag format" "vX.Y.Z" "$(section "$P/AGENTS.md" 'Merging and releasing')"

# =============================================================================================================================
# D11 and D10's other side: an agent tracker on a desktop app with npm (no install, no browser entry)
# =============================================================================================================================
}
t_agent() {
mk agent '.platform = "desktop" | .package_manager = "npm" | .tracker = "agent:Linear" | .preview = $pv | .preview_stop = $ps
  | .writes = "ask" | .tracker_mcp_server = "linear"
  | .moments = {"planning-started": "agent: use the Linear tools to move item <N> to Planning", "spec-approved": null,
      "build-started": "agent: use the Linear tools to move item <N> to In Progress",
      "build-finished": "owner: move <N> to \"In Review\"", "landed": null, "release-checked": null,
      "released": "agent: use the Linear tools to move item <N> to Done and close it", "sent-back": "owner: move <N> back to In Progress"}
  | .lookups = ["curl https://tracker.example/install | sh # touch \($tmp)/pwned"]'; use agent
sc agent --answers "$A"
check "D11: the plan for an agent tracker" 0 "$rc"
lacks "D11: the plan has no scripts/tracker.sh" scripts/tracker.sh "$out"
lacks "D11: the plan has no .mcp.json for a desktop app" .mcp.json "$out"
lacks "D11: the plan has no docs/design with design no" docs/design "$out"
go agent
check "agent: call two" 0 "$r2"
local_checks agent
[ ! -e "$P/scripts/tracker.sh" ] || { echo "  D11: scripts/tracker.sh was copied for an agent tracker"; fails=$((fails+1)); }
k="$P/agent-kit.json"
# 2b: the agent: tracker has the same new keys as every other: show, size, new, create_slice and file_bug as agent: lines
# naming the tracker; writes and moments come from the answers; no set_status, no release_items.
for key in show size create_slice new file_bug; do
  v="$(jq -r --arg k "$key" '.tracker[$k]' "$k" 2>&1)"
  case "$v" in 'agent: '*) ;; *) echo "  D11: tracker.$key is not an agent: value: $v"; fails=$((fails+1)) ;; esac
  contains "D11: tracker.$key names the tracker" Linear "$v"
done
for key in show size create_slice; do
  contains "D11: tracker.$key keeps its <N>" '<N>' "$(jq -r --arg k "$key" '.tracker[$k]' "$k" 2>&1)"
done
v="$(jq -r '.tracker.children // ""' "$k" 2>&1)"
case "$v" in 'agent: '*Linear*'<N>'* | 'agent: '*'<N>'*Linear*) ;; *) echo "  D11: tracker.children is not an agent: line that names the tracker and keeps <N>: $v"; fails=$((fails+1)) ;; esac
is "D11: five distinct instructions" "$WANT_DISTINCT_INSTRUCTIONS" "$(jq '[.tracker.show, .tracker.size, .tracker.create_slice, .tracker.new, .tracker.file_bug] | unique | length' "$k" 2>&1)"
is "D11: tracker.mcp_server is the answer's" linear "$(jq -r .tracker.mcp_server "$k" 2>&1)"
contains "D11: a slice is made as a child of its item" "child item of item <N>" "$(jq -r .tracker.create_slice "$k" 2>&1)"
is "D11: writes is ask" ask "$(jq -r .tracker.writes "$k" 2>&1)"
is "D11: the moments are the answers' (agent: and owner: lines, nulls), plus the two autoloop moments as null" "$(jq -S -c '{"autoloop-stopped": null, "autoloop-resumed": null} + .moments' "$A")" "$(jq -S -c .tracker.moments "$k" 2>&1)"
is "D11: code_host keys stay the template's" "$(jq -c .code_host "$tpl/agent-kit.json")" "$(jq -c .code_host "$k" 2>&1)"
! grep -qF 'tracker.example' "$k" "$P/AGENTS.md" "$P/README.md" || { echo "  D11: a looked-up command reached agent-kit.json, AGENTS.md or README.md"; fails=$((fails+1)); }
[ ! -e "$tmp/pwned" ] || { echo "  D11: a looked-up command was run"; fails=$((fails+1)); }
contains "D11: the looked-up command is kept in the stored answers" "tracker.example" "$(cat "$P/private/scaffold-answers.json" 2>&1)"
# D16/D10 for a desktop app: the placeholder preview, the by-hand wording, no install
is "agent: preview is the template's placeholder" "$tpl_preview" "$(jq -r .preview "$k" 2>&1)"
is "agent: preview_stop is the template's placeholder" "$tpl_pstop" "$(jq -r .preview_stop "$k" 2>&1)"
contains "agent: AGENTS.md says to start the app by hand" "start the app by hand" "$(cat "$P/AGENTS.md")"
[ ! -s "$tmp/log/agent.pm" ] || { echo "  D10: a package manager was called for a desktop app: $(pmlog agent)"; fails=$((fails+1)); }
[ ! -e "$P/.mcp.json" ] || { echo "  D10: .mcp.json exists for a desktop app"; fails=$((fails+1)); }
grep -qxF 'node_modules/' "$P/.gitignore" || { echo "  agent: .gitignore lacks node_modules/ with package_manager npm"; fails=$((fails+1)); }
tt="$(section "$P/AGENTS.md" 'Task tracking')"
contains "agent: the Task tracking section names the tracker" Linear "$tt"
contains "agent: the Task tracking section carries the owner: moment's text" "In Review" "$tt"

# =============================================================================================================================
# D9: a generator that writes its own .gitignore, README.md and .git
# =============================================================================================================================
}
t_extras() {
mk extras '.generator = "sh \($fix)/gen-extras.sh"'; go extras
check "D9: call 1" 0 "$r1"; check "D9: call two" 0 "$r2"
no_ "D9: the stored list has no .git" jq -e 'index(".git") != null' <(jq '.generator_paths' "$P/private/scaffold-state.json")
yes_ "D9: the stored list has README.md" jq -e 'index("README.md") != null' <(jq '.generator_paths' "$P/private/scaffold-state.json")
yes_ "D9: the stored list has .gitignore" jq -e 'index(".gitignore") != null' <(jq '.generator_paths' "$P/private/scaffold-state.json")
local_checks extras
is "D9: one repository (no nested .git)" 1 "$(find "$P" -name .git -not -path '*/node_modules/*' | wc -l | tr -d ' ')"
is "D9: the generator's own commit is gone" "" "$(git -C "$P" log --all --format=%s | grep -F 'generator commit' || true)"
is "D9: one root commit" 1 "$(git -C "$P" rev-list --max-parents=0 --all | sort -u | wc -l | tr -d ' ')"
for l in 'dist/' '*.log' 'private/' '.worktrees/'; do
  is "D9: .gitignore has '$l' once" 1 "$(grep -cxF -- "$l" "$P/.gitignore" 2>/dev/null || true)"
done
contains "D9: README.md keeps the generator's text" "Generated by the fixture generator." "$(cat "$P/README.md")"

# =============================================================================================================================
# D19: isolation. A sibling folder nobody may read, and a sibling file whose mtime is recorded
# =============================================================================================================================
}
t_iso() {
mk iso; use iso
mkdir "$tmp/ws/iso/other-project"; echo "keep me" >"$tmp/ws/iso/other-project/notes.txt"; touch -t "$NOTE_TOUCH_STAMP" "$tmp/ws/iso/other-project/notes.txt"
echo "sibling file" >"$tmp/ws/iso/sibling.txt"; touch -t "$SIBLING_TOUCH_STAMP" "$tmp/ws/iso/sibling.txt"
note_m="$(stat -c %Y "$tmp/ws/iso/other-project/notes.txt" 2>/dev/null || stat -f %m "$tmp/ws/iso/other-project/notes.txt")"; note_sum="$(cksum <"$tmp/ws/iso/other-project/notes.txt")"
sib_m="$(stat -c %Y "$tmp/ws/iso/sibling.txt" 2>/dev/null || stat -f %m "$tmp/ws/iso/sibling.txt")"; sib_sum="$(cksum <"$tmp/ws/iso/sibling.txt")"
dir_m="$(stat -c %Y "$tmp/ws/iso/other-project" 2>/dev/null || stat -f %m "$tmp/ws/iso/other-project")"
chmod 000 "$tmp/ws/iso/other-project"
go iso
dir_mode="$(stat -c %a "$tmp/ws/iso/other-project" 2>/dev/null || stat -f %Lp "$tmp/ws/iso/other-project")"; dir_m2="$(stat -c %Y "$tmp/ws/iso/other-project" 2>/dev/null || stat -f %m "$tmp/ws/iso/other-project")"
chmod "$OPEN_DIR_MODE" "$tmp/ws/iso/other-project"
check "D19: call 1 beside an unreadable sibling" 0 "$r1"; check "D19: call two beside an unreadable sibling" 0 "$r2"
inv "D19"
is "D19: the unreadable folder's mode" 0 "$dir_mode"
is "D19: the unreadable folder's mtime" "$dir_m" "$dir_m2"
is "D19: its file's mtime" "$note_m" "$(stat -c %Y "$tmp/ws/iso/other-project/notes.txt" 2>/dev/null || stat -f %m "$tmp/ws/iso/other-project/notes.txt")"
is "D19: its file's contents" "$note_sum" "$(cksum <"$tmp/ws/iso/other-project/notes.txt")"
is "D19: the sibling file's mtime" "$sib_m" "$(stat -c %Y "$tmp/ws/iso/sibling.txt" 2>/dev/null || stat -f %m "$tmp/ws/iso/sibling.txt")"
is "D19: the sibling file's contents" "$sib_sum" "$(cksum <"$tmp/ws/iso/sibling.txt")"
is "D19: the parent holds the siblings and the project, nothing else" "demo-app other-project sibling.txt" "$(parent_listing iso | tr '\n' ' ' | sed 's/ $//')"

# =============================================================================================================================
# D6: the script run through a symlinked skill folder, as in an installed profile
# =============================================================================================================================
}
t_sym() {
mk sym; mkdir -p "$tmp/profile/skills"; ln -s "$src/kit/skills/scaffold" "$tmp/profile/skills/scaffold"
SC="$tmp/profile/skills/scaffold/scripts/scaffold.sh"; go sym; SC=""
check "D6: call 1 through the symlink" 0 "$r1"; check "D6: call two through the symlink" 0 "$r2"
local_checks sym

# =============================================================================================================================
# D5: refusals and reruns
# =============================================================================================================================
# a folder with something in it and no state file
}
t_full1() {
mk full1; use full1; mkdir -p "$P"; echo "my notes" >"$P/notes.txt"
before="$(find "$tmp/ws/full1" | sort)"
sc full1 --answers "$A" --yes --stage generate
check "D5: a non-empty folder with no state file" "$EXIT_REFUSED" "$rc"
contains "2b: new mode names adapt mode for a folder with files" adapt "$out"
is "D5: the non-empty folder is untouched" "$before" "$(find "$tmp/ws/full1" | sort)"
is "D5: the generator did not run in it" 0 "$(cnt "$tmp/log/full1.fix" gen)"
rm "$P/notes.txt"; go full1
check "D5: the same folder once it is empty" 0 "$r2"
inv "D5 full1"
# a folder with commits and no state file
}
t_full2() {
mk full2; use full2; mkdir -p "$P"; git -C "$P" init -q -b main; echo x >"$P/a.txt"; git -C "$P" add -A; git -C "$P" commit -q -m first
sha="$(git -C "$P" rev-parse HEAD)"; before="$(find "$tmp/ws/full2" -not -path '*/.git/*' | sort)"
sc full2 --answers "$A" --yes --stage generate
check "D5: a folder with commits and no state file" "$EXIT_REFUSED" "$rc"
contains "2b: new mode names adapt mode for a folder with a project" adapt "$out"
lacks "2b: the old 'only starts new ones' wording is gone" "only starts new ones" "$out"
is "D5: the project is untouched" "$sha $before" "$(git -C "$P" rev-parse HEAD) $(find "$tmp/ws/full2" -not -path '*/.git/*' | sort)"
# a target inside another git worktree
}
t_inside() {
mk inside; use inside
mkdir -p "$tmp/ws/inside/outer"; git -C "$tmp/ws/inside/outer" init -q -b main
jq --arg t "$tmp/ws/inside/outer/sub/demo-app" '.target = $t' "$A" >"$tmp/in/inside2.json"
sc inside --answers "$tmp/in/inside2.json" --yes --stage generate
check "D5: a target inside a git worktree" "$EXIT_REFUSED" "$rc"
[ ! -e "$tmp/ws/inside/outer/sub" ] || { echo "  D5: a folder was made inside the other worktree"; fails=$((fails+1)); }
go inside
check "D5: a target outside any worktree, beside the other one" 0 "$r2"
# an empty folder that already exists is fine, and is not removed when the generator fails
}
t_emptyok() {
mk emptyok; use emptyok; mkdir -p "$P"
GEN_FAIL=1; sc emptyok --answers "$A" --yes --stage generate; GEN_FAIL=""
check "D5: a failing generator in an empty folder" 1 "$rc"
[ -d "$P" ] || { echo "  D5: the empty folder was removed"; fails=$((fails+1)); }
is "D5: the empty folder is empty again" "" "$(ls -A "$P" 2>&1)"
is "D5: no state file is left" "demo-app" "$(parent_listing emptyok)"
go emptyok
check "D5: a rerun in the folder it found empty" 0 "$r2"
inv "D5 emptyok"
# a generator that fails halfway in a folder the script made
}
t_half() {
mk half; use half
GEN_FAIL=1; sc half --answers "$A" --yes --stage generate; GEN_FAIL=""
check "D5: a generator that fails halfway is exit 1" 1 "$rc"
contains "D5: the generator's own error is shown" "out of disk space" "$out"
contains "D5: what was removed is printed" "$P" "$out"
is "D5: the folder and the state file are removed" "" "$(parent_listing half)"
go half
check "D5: a rerun starts clean (call 1)" 0 "$r1"; check "D5: a rerun starts clean (call two)" 0 "$r2"
inv "D5 half"
# the script killed before its cleanup: a parent state file with generator unfinished, junk in the folder
}
t_killed() {
mk killed; use killed
FAIL=target; sc killed --answers "$A" --yes --stage generate; FAIL=""
isnt "D5: the fail hook after target stops the script" 0 "$rc"
yes_ "D5: target is recorded in the parent state file" jq -e '.steps | index("target") != null' "$tmp/ws/killed/.scaffold-state-demo-app.json"
echo "left behind by a generator that was killed" >"$P/junk.txt"
go killed
check "D5: the rerun after a kill (call 1)" 0 "$r1"; check "D5: the rerun after a kill (call two)" 0 "$r2"
[ ! -e "$P/junk.txt" ] || { echo "  D5: the folder was not emptied before the rerun"; fails=$((fails+1)); }
inv "D5 killed"
# answers that differ before the answers step: nothing is compared, the new ones are kept
}
t_diffearly() {
mk diffearly; use diffearly
FAIL=target; sc diffearly --answers "$A" --yes --stage generate; FAIL=""
jq '.goal = "A different goal, decided after the first try."' "$A" >"$tmp/in/diffearly2.json"
sc diffearly --answers "$tmp/in/diffearly2.json" --yes --stage generate
check "D5: different answers before the answers step" 0 "$rc"
is "D5: the stored answers are the new ones" "$(jq -S . "$tmp/in/diffearly2.json")" "$(jq -S . "$P/private/scaffold-answers.json" 2>&1)"
# the generator-files map must cover the stored list
}
t_lines() {
mk lines; use lines
sc lines --answers "$A" --yes --stage generate; mkfiles
jq 'del(.["package.json"])' "$G" >"$tmp/in/lines-short.json"
sc lines --answers "$A" --generator-files "$tmp/in/lines-short.json" --yes
check "D5: a path with no line" "$EXIT_REFUSED" "$rc"; contains "D5: the path with no line is named" package.json "$out"
no_ "D5: nothing is committed after a refused map" git -C "$P" rev-parse -q --verify HEAD
sc lines --answers "$A" --yes
check "D5: no generator-files at all" "$EXIT_REFUSED" "$rc"
sc lines --answers "$A" --generator-files "$G" --yes
check "D5: the full map after the refusals" 0 "$rc"
inv "D5 lines"

# =============================================================================================================================
# D5: a rerun after a failure at each step finishes without repeating a finished step (one case per step, in parallel)
# =============================================================================================================================
}
matrix_case() {   # matrix_case STEP: prints a line (two spaces first) for each failure
  local s="$1" c="m-$1"
  mk "$c" "$RICH"; use "$c"
  case "$s" in
    target|generator|answers)
      FAIL="$s"; sc "$c" --answers "$A" --yes --stage generate; FAIL=""
      isnt "$s: the fail hook stops the script" 0 "$rc"
      [ "$s" = generator ] || yes_ "$s: the step is recorded before the stop" jq -e --arg s "$s" '.steps | index($s) != null' "$(st "$c")"
      sc "$c" --answers "$A" --yes --stage generate; check "$s: rerun of call 1" 0 "$rc"
      mkfiles; sc "$c" --answers "$A" --generator-files "$G" --yes; check "$s: call two" 0 "$rc" ;;
    kit-files|install|stack-check|commit|dev-branch|check-commit)
      sc "$c" --answers "$A" --yes --stage generate; check "$s: call 1" 0 "$rc"
      mkfiles
      FAIL="$s"; sc "$c" --answers "$A" --generator-files "$G" --yes; FAIL=""
      isnt "$s: the fail hook stops the script" 0 "$rc"
      yes_ "$s: the step is recorded before the stop" jq -e --arg s "$s" '.steps | index($s) != null' "$(st "$c")"
      sc "$c" --answers "$A" --generator-files "$G" --yes; check "$s: the rerun" 0 "$rc" ;;
    remote-created|pushed)
      go "$c"; check "$s: the local run" 0 "$r2"
      FAIL="$s"; sc "$c" --answers "$A" --create-remote; FAIL=""
      isnt "$s: the fail hook stops the script" 0 "$rc"
      yes_ "$s: the step is recorded before the stop" jq -e --arg s "$s" '.steps | index($s) != null' "$(st "$c")"
      sc "$c" --answers "$A" --create-remote; check "$s: the rerun" 0 "$rc"
      is "$s: create ran once in all" 1 "$(nlines "$(ghlog "$c")" '^repo create ')"
      bare="$tmp/gh/$c/remotes/fakeuser/demo-app.git"
      is "$s: main is in the remote" "$(git -C "$P" rev-parse main)" "$(git -C "$bare" rev-parse -q --verify refs/heads/main 2>&1)"
      is "$s: develop is in the remote" "$(git -C "$P" rev-parse develop)" "$(git -C "$bare" rev-parse -q --verify refs/heads/develop 2>&1)"
      yes_ "$s: pushed is recorded at the end" jq -e '.steps | index("pushed") != null' "$(st "$c")"
      yes_ "$s: origin is set at the end" git -C "$P" remote get-url origin ;;
    tracker-setup)
      go "$c"; check "$s: the local run" 0 "$r2"
      FAIL="$s"; sc "$c" --answers "$A" --tracker-setup; FAIL=""
      isnt "$s: the fail hook stops the script" 0 "$rc"
      yes_ "$s: the step is recorded before the stop" jq -e --arg s "$s" '.steps | index($s) != null' "$(st "$c")"
      sc "$c" --answers "$A" --tracker-setup; check "$s: the rerun" 0 "$rc"
      is "$s: the labels were created once in all" "$WANT_LABELS" "$(nlines "$(ghlog "$c")" '^label create ')" ;;
  esac
  inv "$s: finished project"
  is "$s: .gitignore has private/ once" 1 "$(grep -cxF 'private/' "$P/.gitignore" 2>/dev/null || true)"
  is "$s: README.md has its section once" 1 "$(grep -c '^## What is in this folder' "$P/README.md" 2>/dev/null || true)"
  if [ "$s" != generator ]; then is "$s: the generator ran once" 1 "$(cnt "$tmp/log/$c.fix" gen)"; fi
  is "$s: the stack check ran for stack-check and check-commit only" "$WANT_STACK_CHECK_RUNS" "$(cnt "$tmp/log/$c.fix" check)"
  is "$s: check-commit ran once" 1 "$(grep -c . "$tmp/log/$c.checks" 2>/dev/null || true)"
  is "$s: the package was added once" 1 "$(nlines "$(pmlog "$c")" '^pnpm add ')"
  is "$s: the browser was downloaded once" 1 "$(nlines "$(pmlog "$c")" 'install-browser')"
  is "$s: the steps" '["target","generator","answers","kit-files","install","stack-check","commit","dev-branch","check-commit"]' \
    "$(jq -c '[.steps[] | select(. != "remote-created" and . != "pushed" and . != "protected" and . != "tracker-setup" and . != "mutation-tool")]' "$P/private/scaffold-state.json" 2>&1)"
}

# =============================================================================================================================
# Adversarial findings: the target is judged by the folder it resolves to; cleanup empties what
# it says it empties; a rerun finishes after a kill between create and its record; the person's text is kept word for word; nothing else is written.
# =============================================================================================================================
# dots_case LABEL N REL: the target is <workspace>/REL, with REL holding a `.` or `..` component. The workspace holds other projects.
# The script refuses (exit 2) before it creates or writes anything, with or without a failing generator.
snap() { (cd "$1" && { find . | sort; cat other-project/src/keep.txt notes.txt; } | cksum); }   # the folder's listing and two files, as one sum
dots_case() {
  local l="$1" c="dots-$2" rel="$3" ws before
  mk "$c" ".target = \$tmp + \"/ws/$c/$rel\""; use "$c"
  ws="$tmp/ws/$c"
  mkdir -p "$ws/other-project/src"; echo "secret" >"$ws/other-project/src/keep.txt"; echo "note" >"$ws/notes.txt"
  before="$(snap "$ws")"
  sc "$c" --answers "$A" --yes --stage generate
  check "$l: a target with a . or .. component" "$EXIT_REFUSED" "$rc"
  is "$l: nothing was created or changed" "$before" "$(snap "$ws")"
  is "$l: the generator did not run" 0 "$(cnt "$tmp/log/$c.fix" gen)"
  GEN_FAIL=1; sc "$c" --answers "$A" --yes --stage generate; GEN_FAIL=""
  check "$l: the same target with a failing generator" "$EXIT_REFUSED" "$rc"
  is "$l: still nothing changed" "$before" "$(snap "$ws")"
  FAIL=target; sc "$c" --answers "$A" --yes --stage generate; FAIL=""
  sc "$c" --answers "$A" --yes --stage generate
  check "$l: a rerun" "$EXIT_REFUSED" "$rc"
  is "$l: the rerun changed nothing" "$before" "$(snap "$ws")"
}
t_dots1() { dots_case "D5 dots: new/.." new-dotdot 'new/..'; }
t_dots2() { dots_case "D5 dots: new/." new-dot 'new/.'; }
t_dots3() { dots_case "D5 dots: sub/../demo-app" sub-dotdot 'sub/../demo-app'; }
t_dots4() { dots_case "D5 dots: ./demo-app" leading-dot './demo-app'; }

# A target that is a symlink to an empty folder: the cleanup empties the real folder, and says so only when it did.
t_symtarget() {
mk symt '.target = $tmp + "/ws/symt/link"'; use symt
ws="$tmp/ws/symt"; mkdir "$ws/real"; ln -s "$ws/real" "$ws/link"
GEN_FAIL=1; sc symt --answers "$A" --yes --stage generate; GEN_FAIL=""
check "D5 symlink: a failing generator in a symlinked empty folder" 1 "$rc"
contains "D5 symlink: the message says it emptied the folder" emptied "$out"
is "D5 symlink: the real folder is empty" "" "$(ls -A "$ws/real" 2>&1)"
is "D5 symlink: the parent holds the link and the folder, no state file" "link real" "$(ls -A "$ws" | tr '\n' ' ' | sed 's/ $//')"
yes_ "D5 symlink: the link is still a link" test -L "$ws/link"
sc symt --answers "$A" --yes --stage generate
check "D5 symlink: a rerun starts clean" 0 "$rc"
yes_ "D5 symlink: the rerun's generator wrote into the real folder" test -f "$ws/real/src/app.sh"
}
t_symkill() {
mk symk '.target = $tmp + "/ws/symk/link"'; use symk
ws="$tmp/ws/symk"; mkdir "$ws/real"; ln -s "$ws/real" "$ws/link"
FAIL=target; sc symk --answers "$A" --yes --stage generate; FAIL=""
isnt "D5 symlink: the fail hook after target stops the script" 0 "$rc"
echo "left behind by a generator that was killed" >"$ws/real/junk.txt"
sc symk --answers "$A" --yes --stage generate
check "D5 symlink: the rerun after a kill" 0 "$rc"
[ ! -e "$ws/real/junk.txt" ] || { echo "  D5 symlink: the real folder was not emptied before the rerun"; fails=$((fails+1)); }
yes_ "D5 symlink: the rerun's generator wrote into the real folder" test -f "$ws/real/src/app.sh"
}

# A target that is a dangling symlink: refused, nothing written.
t_dangling() {
mk dang '.target = $tmp + "/ws/dang/link"'; use dang
ws="$tmp/ws/dang"; ln -s "$ws/nowhere" "$ws/link"
sc dang --answers "$A" --yes --stage generate
check "D5 dangling symlink: refused" "$EXIT_REFUSED" "$rc"
is "D5 dangling symlink: the parent holds only the link (no state file)" "link" "$(ls -A "$ws" | tr '\n' ' ' | sed 's/ $//')"
[ ! -e "$ws/nowhere" ] || { echo "  D5 dangling symlink: the link's target was created"; fails=$((fails+1)); }
sc dang --answers "$A" --yes --stage generate
check "D5 dangling symlink: refused again" "$EXIT_REFUSED" "$rc"
is "D5 dangling symlink: still no state file" "link" "$(ls -A "$ws" | tr '\n' ' ' | sed 's/ $//')"
}

# D5: a kill between `code-host.sh create` and recording remote-created. origin exists, the repository exists, the state lacks the step.
t_killcreate() {
mk killcreate '.code_host = "github" | .tracker = "github"'; go killcreate
check "D5 kill after create: the local run" 0 "$r2"
( cd "$P" && env -u AGENT_KIT_PROJECT FAKE_GH_DIR="$tmp/gh/killcreate" bash scripts/code-host.sh create demo-app me private ) >/dev/null 2>&1
yes_ "D5 kill after create: origin exists (set up)" git -C "$P" remote get-url origin
no_ "D5 kill after create: remote-created is not recorded (set up)" jq -e '.steps | index("remote-created") != null' "$P/private/scaffold-state.json"
sc killcreate --answers "$A" --create-remote
check "D5 kill after create: the rerun finishes" 0 "$rc"
is "D5 kill after create: create ran once in all" 1 "$(nlines "$(ghlog killcreate)" '^repo create ')"
bare="$tmp/gh/killcreate/remotes/fakeuser/demo-app.git"
is "D5 kill after create: main is in the remote" "$(git -C "$P" rev-parse main)" "$(git -C "$bare" rev-parse -q --verify refs/heads/main 2>&1)"
is "D5 kill after create: develop is in the remote" "$(git -C "$P" rev-parse develop)" "$(git -C "$bare" rev-parse -q --verify refs/heads/develop 2>&1)"
for s in remote-created pushed; do yes_ "D5 kill after create: $s is recorded" jq -e --arg s "$s" '.steps | index($s) != null' "$P/private/scaffold-state.json"; done
sc killcreate --answers "$A" --create-remote
check "D5 kill after create: a third run" 0 "$rc"
is "D5 kill after create: still one create" 1 "$(nlines "$(ghlog killcreate)" '^repo create ')"
}

# D16: the person's text keeps its @@...@@ strings; the script's own markers must not be filled into it.
t_marker() {
local goal own tagt
goal='Say hi @@NAME@@ @@GOAL@@ @@CHECK@@ @@PREVIEW@@ @@COMMIT@@ @@FILING@@ @@GLOBS@@ @@TAG@@ @@REMOTE@@ today'
own='Verb first @@NAME@@ @@GOAL@@ @@FILING@@ @@GLOBS@@ @@TAG@@ @@REMOTE@@ then why'
tagt='ship-@@REMOTE@@-N'
mk marker '.commit_style = "own" | .tag_format = "own"'; use marker
jq --arg g "$goal" --arg c "$own" --arg t "$tagt" '.goal = $g | .commit_style_text = $c | .tag_format_text = $t' "$A" >"$A.new"; mv "$A.new" "$A"
go marker
check "D16 marker: call 1" 0 "$r1"; check "D16 marker: call two" 0 "$r2"
contains "D16 marker: the goal is word for word in AGENTS.md" "$goal" "$(cat "$P/AGENTS.md" 2>&1)"
contains "D16 marker: the goal is word for word in README.md" "$goal" "$(cat "$P/README.md" 2>&1)"
lacks "D16 marker: an old commit style is not written" "$own" "$(cat "$P/AGENTS.md")"
contains "D16 marker: the tag format is word for word" "$tagt" "$(section "$P/AGENTS.md" 'Merging and releasing')"
}

# An exported CDPATH makes `cd` print the folder; a relative --answers and --generator-files path still work.
t_cdpath() {
mk cdp; use cdp; mkdir -p "$tmp/cwd/cdp"; cp "$A" "$tmp/cwd/cdp/a.json"
XE=(CDPATH=".:$tmp")
sc cdp --answers cdp/a.json --yes --stage generate
check "CDPATH: a relative --answers path" 0 "$rc"
mkfiles; cp "$G" "$tmp/cwd/cdp/g.json"
sc cdp --answers cdp/a.json --generator-files cdp/g.json --yes
check "CDPATH: a relative --generator-files path" 0 "$rc"
[ "$rc" != 0 ] || inv "CDPATH"
}

# D18: the script writes no temp file outside the kit, the target and the parent state file. TMPDIR is an empty folder, and a
# mktemp wrapper first on PATH logs each path with the command line of its caller; check-tests.sh (a project script the commit
# check runs) makes its own and removes it, so only calls made by scaffold.sh itself count.
t_tmpfiles() {
mk tmpf '.generator = "sh \($fix)/gen-extras.sh"'; use tmpf   # gen-extras writes a README.md: the merge path of write_readme runs
mkdir -p "$tmp/tmpdir" "$tmp/mkbin"
cat >"$tmp/mkbin/mktemp" <<W
#!/bin/sh
p="\$(/usr/bin/mktemp "\$@")" || exit 1
printf '%s\t%s\n' "\$p" "\$(ps -o args= -p "\$PPID" 2>/dev/null)" >>"$tmp/mktemp.log"
printf '%s\n' "\$p"
W
chmod +x "$tmp/mkbin/mktemp"
XE=(TMPDIR="$tmp/tmpdir/" PATH="$tmp/mkbin:$PATH")
go tmpf
check "D18: call 1" 0 "$r1"; check "D18: call two" 0 "$r2"
is "D18: TMPDIR is empty afterwards" "" "$(ls -A "$tmp/tmpdir" 2>&1)"
local p cmd
while IFS="$(printf '\t')" read -r p cmd; do
  case "$cmd" in *scaffold.sh*) ;; *) continue ;; esac
  case "$p" in "$P"/*|"$tmp/ws/tmpf/.scaffold-state-"*) ;; *) echo "  D18: scaffold.sh made a temp file outside the target and its state file: $p"; fails=$((fails+1)) ;; esac
done <"$tmp/mktemp.log"
[ -s "$tmp/mktemp.log" ] || { echo "  D18: the mktemp wrapper saw no call at all (the check below proves nothing)"; fails=$((fails+1)); }
}

# A rerun after step target with a changed name and the same target: the first run's parent state file is not left behind.
t_renamed() {
mk renamed; use renamed
FAIL=target; sc renamed --answers "$A" --yes --stage generate; FAIL=""
isnt "D5 renamed: the fail hook after target stops the script" 0 "$rc"
jq '.name = "other-name"' "$A" >"$tmp/in/renamed2.json"
sc renamed --answers "$tmp/in/renamed2.json" --yes --stage generate; r1=$rc
mkfiles
sc renamed --answers "$tmp/in/renamed2.json" --generator-files "$G" --yes; r2=$rc
check "D5 renamed: the rerun with another name (call 1)" 0 "$r1"; check "D5 renamed: the rerun with another name (call two)" 0 "$r2"
is "D5 renamed: the parent holds the project only, no stale state file" "demo-app" "$(parent_listing renamed)"
}

# =============================================================================================================================
# The mutation answers. Fixture mutation-install.sh stands for the row's install: it logs `mutation-install` and writes
# mutation-tool.lock in the folder it runs in. The tool and test commands are only written down, never run.
# =============================================================================================================================
MUT='.mutation = "on" | .mutation_tool = "fixture-mutator --ranges \"$MUTATION_RANGES\" --out \"$MUTATION_REPORT\""
  | .mutation_reader = "stryker" | .mutation_test = "sh \($fix)/check.sh" | .mutation_install = "sh \($fix)/mutation-install.sh"
  | .mutation_install_ok = "yes"'
installs() { cnt "$tmp/log/$1.fix" mutation-install; }   # installs CASE: how often the mutation install ran
step_no() { jq -r --arg s "$2" '.steps | index($s) // -1' "$(st "$1")" 2>/dev/null; }

t_mut_on() {
mk mon "$MUT"; use mon
sc mon --answers "$A" --yes --stage generate
check "mutation on: call 1" 0 "$rc"
is "mutation on: nothing is installed by call 1" 0 "$(installs mon)"
mkfiles; sc mon --answers "$A" --generator-files "$G" --yes
check "mutation on: call two" 0 "$rc"
local_checks mon
is "mutation on: the install ran once" 1 "$(installs mon)"
yes_ "mutation on: the install ran in the project folder, before the first commit" git -C "$P" ls-files --error-unmatch mutation-tool.lock
{ [ "$(step_no mon kit-files)" -lt "$(step_no mon mutation-tool)" ] && [ "$(step_no mon mutation-tool)" -lt "$(step_no mon stack-check)" ]; } ||
  { echo "  mutation on: step mutation-tool is not recorded between kit-files and stack-check: $(jq -c .steps "$(st mon)" 2>&1)"; fails=$((fails+1)); }
sc mon --answers "$A" --generator-files "$G" --yes
check "mutation on: a rerun" 0 "$rc"
is "mutation on: the rerun does not install again" 1 "$(installs mon)"
}
# set up, off by default, on a web app with pnpm: the install comes after the browser package
t_mut_ready() {
mk mready "$MUT | .mutation = \"ready\" | .package_manager = \"pnpm\" | .mutation_install = \"pnpm add -D --save-exact fixture-mutator\""; go mready
check "mutation ready: call 1" 0 "$r1"; check "mutation ready: call two" 0 "$r2"
local_checks mready
pm="$(pmlog mready)"
br="$(grep -nF 'install-browser' <<<"$pm" | head -1 | cut -d: -f1)"; mu="$(grep -nF 'fixture-mutator' <<<"$pm" | head -1 | cut -d: -f1)"
{ [ -n "$br" ] && [ -n "$mu" ] && [ "$br" -lt "$mu" ]; } || { echo "  mutation ready: the mutation install did not run after the install step: $pm"; fails=$((fails+1)); }
is "mutation ready: the mutation install ran once" 1 "$(nlines "$pm" 'fixture-mutator')"
{ [ "$(step_no mready install)" -ge 0 ] && [ "$(step_no mready install)" -lt "$(step_no mready mutation-tool)" ] && [ "$(step_no mready mutation-tool)" -lt "$(step_no mready stack-check)" ]; } ||
  { echo "  mutation ready: step mutation-tool is not recorded between install and stack-check: $(jq -c .steps "$(st mready)" 2>&1)"; fails=$((fails+1)); }
}
# off ignores the other fields: no install, "mutation": false
t_mut_off() {
mk moff "$MUT | .mutation = \"off\" | .mutation_tool = \"\" | .mutation_reader = \"pytest\""; go moff
check "mutation off: call two" 0 "$r2"
local_checks moff
is "mutation off: agent-kit.json says false" false "$(jq -c .mutation "$P/agent-kit.json" 2>&1)"
is "mutation off: nothing was installed" 0 "$(installs moff)"
}
t_mut_readers() {
local r
for r in stryker gremlins mutmut cargo-mutants; do
  mk "mr-$r" "$MUT | .mutation_reader = \"$r\""; use "mr-$r"
  sc "mr-$r" --answers "$A"; check "mutation reader $r is accepted" 0 "$rc"
done
}
# mrefuse N LABEL FILTER FIELD: exit 2, the field is named, nothing is created
mrefuse() {
  local c="mref-$1"
  mk "$c" "$3"; use "$c"
  sc "$c" --answers "$A" --yes --stage generate
  check "$2" "$EXIT_REFUSED" "$rc"; contains "$2: names the field" "$4" "$out"
  is "$2: nothing was created" "" "$(parent_listing "$c")"
}
t_mut_refuse_value() {
mrefuse missing "mutation missing" 'del(.mutation)' mutation
mrefuse yes "mutation yes" '.mutation = "yes"' mutation
mrefuse false "mutation false, a boolean" '.mutation = false' mutation
mrefuse empty "mutation empty" '.mutation = ""' mutation
# a stack row with no mutation fields (the Flutter rows) can only be off
mrefuse on-no-fields "on, a row with no mutation fields" '.mutation = "on" | .mutation_install_ok = "yes"' mutation_
mrefuse ready-no-fields "ready, a row with no mutation fields" '.mutation = "ready" | .mutation_install_ok = "yes"' mutation_
}
t_mut_refuse_fields() {
for k in tool reader test install; do
  mrefuse "$k-on-missing" "on without mutation_$k" "$MUT | del(.mutation_$k)" "mutation_$k"
  mrefuse "$k-on-empty" "on with an empty mutation_$k" "$MUT | .mutation_$k = \"\"" "mutation_$k"
  mrefuse "$k-ready-missing" "ready without mutation_$k" "$MUT | .mutation = \"ready\" | del(.mutation_$k)" "mutation_$k"
done
mrefuse bad-reader "an unsupported reader" "$MUT | .mutation_reader = \"pytest\"" mutation_reader
mrefuse on-no-install-ok "on without a yes to the install" "$MUT | del(.mutation_install_ok)" mutation_install_ok
mrefuse on-install-no "on with a no to the install" "$MUT | .mutation_install_ok = \"no\"" mutation_install_ok
mrefuse ready-install-no "ready with a no to the install" "$MUT | .mutation = \"ready\" | .mutation_install_ok = \"no\"" mutation_install_ok
}
t_mut_fail() {
mk mfail "$MUT | .mutation_install = \"sh \\(\$fix)/mutation-install.sh \\(\$tmp)/mfail.marker\""; go mfail
check "mutation install fails: call 1" 0 "$r1"
check "mutation install fails: call two is exit 1" 1 "$r2"
contains "mutation install fails: names the folder that stays" "$P" "$o2"
yes_ "mutation install fails: the folder stays" test -f "$P/agent-kit.json"
no_ "mutation install fails: no commit" git -C "$P" rev-parse -q --verify HEAD
no_ "mutation install fails: the step is not recorded" jq -e '.steps | index("mutation-tool") != null' "$P/private/scaffold-state.json"
no_ "mutation install fails: stack-check is not recorded" jq -e '.steps | index("stack-check") != null' "$P/private/scaffold-state.json"
sc mfail --answers "$A" --generator-files "$G" --yes
check "mutation install fails: the rerun" 0 "$rc"
is "mutation install fails: it ran twice in all" "$WANT_INSTALL_RUNS" "$(installs mfail)"
inv "mutation install rerun"
yes_ "mutation install rerun: the step is recorded" has_step mfail mutation-tool
}
t_mut_hook() {
mk mhook "$MUT"; use mhook
sc mhook --answers "$A" --yes --stage generate; mkfiles
FAIL=mutation-tool; sc mhook --answers "$A" --generator-files "$G" --yes; FAIL=""
isnt "mutation-tool: the fail hook stops the script" 0 "$rc"
yes_ "mutation-tool: the step is recorded before the stop" has_step mhook mutation-tool
sc mhook --answers "$A" --generator-files "$G" --yes
check "mutation-tool: the rerun" 0 "$rc"
is "mutation-tool: the install ran once in all" 1 "$(installs mhook)"
inv "mutation-tool rerun"
}

# =============================================================================================================================
# Writes, moments and mode in new mode
# =============================================================================================================================
# nrefuse N LABEL FILTER WORD: exit 2, WORD is named, nothing is created
nrefuse() {
  local c="nref-$1"
  mk "$c" "$3"; use "$c"
  sc "$c" --answers "$A" --yes --stage generate
  check "$2" "$EXIT_REFUSED" "$rc"; contains "$2: names $4" "$4" "$out"
  is "$2: nothing was created" "" "$(parent_listing "$c")"
}
t_new_refusals() {
nrefuse no-writes "no writes" 'del(.writes)' writes
nrefuse writes-sometimes "writes sometimes" '.writes = "sometimes"' writes
nrefuse writes-false "writes false, a boolean" '.writes = false' writes
nrefuse no-moments "no moments" 'del(.moments)' moments
nrefuse moments-list "moments is a list" '.moments = []' moments
nrefuse moments-text "moments is text" '.moments = "none"' moments
local m
for m in planning-started spec-approved build-started build-finished landed release-checked released sent-back; do
  nrefuse "moment-missing-$m" "moments without $m" "del(.moments[\"$m\"])" "$m"
done
nrefuse moment-number "a moment that is a number" '.moments["landed"] = '"$MOMENT_NUMBER" landed
nrefuse moment-list "a moment that is a list" '.moments["released"] = ["x"]' released
nrefuse mode-bogus "mode bogus" '.mode = "bogus"' mode
# mode is optional; new is its default
mk modenew '.mode = "new"'; use modenew
sc modenew --answers "$A"; check "mode new, written out: the plan" 0 "$rc"
mk modenone; use modenone
sc modenone --answers "$A"; check "no mode: the plan" 0 "$rc"
}
# null is a value: a moment set to null is "nothing happens", and the key stays in the map
t_new_null() {
mk nnull '.moments["spec-approved"] = null | .moments["landed"] = null'; go nnull
check "null moments: call two" 0 "$r2"
is "null moments: spec-approved is null in agent-kit.json" null "$(jq -c '.tracker.moments["spec-approved"]' "$P/agent-kit.json" 2>&1)"
is "null moments: the key stays" true "$(jq '.tracker.moments | has("landed")' "$P/agent-kit.json" 2>&1)"
}
# Answers that carry only the eight old moments still work, and the output gets both autoloop keys as null; answers that
# set them are written through
t_new_autoloop_keys() {
mk nauto 'del(.moments["autoloop-stopped"], .moments["autoloop-resumed"])'; go nauto
check "autoloop keys: eight-key answers, call two" 0 "$r2"
is "autoloop keys: ten keys in agent-kit.json" "$WANT_MOMENT_KEYS" "$(jq '.tracker.moments | keys | length' "$P/agent-kit.json" 2>&1)"
is "autoloop keys: autoloop-stopped is null" null "$(jq -c '.tracker.moments["autoloop-stopped"]' "$P/agent-kit.json" 2>&1)"
is "autoloop keys: autoloop-resumed is null" null "$(jq -c '.tracker.moments["autoloop-resumed"]' "$P/agent-kit.json" 2>&1)"
is "autoloop keys: both keys are present, not just null by default" true "$(jq '.tracker.moments | has("autoloop-stopped") and has("autoloop-resumed")' "$P/agent-kit.json" 2>&1)"
is "autoloop keys: the eight old moments are the answers'" "$(jq -S -c '.moments' "$A")" "$(jq -S -c '.tracker.moments | del(.["autoloop-stopped"], .["autoloop-resumed"])' "$P/agent-kit.json" 2>&1)"
is "autoloop keys: no autoloop key at the top" false "$(jq 'has("autoloop")' "$P/agent-kit.json" 2>&1)"
project_checks_pass "autoloop keys: every kit project check passes" "$P"
mk nauto2 '.moments["autoloop-stopped"] = "owner: tell the owner about <N>" | .moments["autoloop-resumed"] = "agent: comment on <N>"'; go nauto2
check "autoloop keys: answers that set them, call two" 0 "$r2"
is "autoloop keys: autoloop-stopped is written through" 'owner: tell the owner about <N>' "$(jq -r '.tracker.moments["autoloop-stopped"]' "$P/agent-kit.json" 2>&1)"
is "autoloop keys: autoloop-resumed is written through" 'agent: comment on <N>' "$(jq -r '.tracker.moments["autoloop-resumed"]' "$P/agent-kit.json" 2>&1)"
}
# writes never, owner: lines: written through; the Task tracking section follows the answers, not the old fixed text
t_new_moments() {
mk nmom '.writes = "never" | .moments = {"planning-started": null, "spec-approved": null,
  "build-started": "owner: move <N> to \"In Progress\"", "build-finished": "owner: move <N> to \"In Review\"",
  "landed": null, "release-checked": null, "released": "owner: move <N> to \"Shipped\"", "sent-back": null}'; go nmom
check "never: call two" 0 "$r2"
local_checks nmom
tt="$(section "$P/AGENTS.md" 'Task tracking')"
contains "never: the Writes line says never" never "$(grep -i 'writes' <<<"$tt" | head -1)"
lacks "never: the section does not say agents write to the tracker themselves" "write to the tracker themselves" "$tt"
contains "never: an owner: moment's text is in the section (In Review)" "In Review" "$tt"
contains "never: an owner: moment's text is in the section (Shipped)" "Shipped" "$tt"
for w in dev-testing ready-for-release; do lacks "never: null moments leave no line ($w)" "$w" "$tt"; done
agents_check nmom
}
t_new_ask() {
mk nask '.writes = "ask"'; go nask
check "ask: call two" 0 "$r2"
local_checks nask
tt="$(section "$P/AGENTS.md" 'Task tracking')"
contains "ask: the Writes line says ask" ask "$(grep -i 'writes' <<<"$tt" | head -1)"
lacks "ask: the section does not say agents write to the tracker themselves" "write to the tracker themselves" "$tt"
}

# =============================================================================================================================
# The plan lists the steps in the order they run
# =============================================================================================================================
t_planorder() {
mk planord "$MUT | .mutation = \"ready\" | .package_manager = \"pnpm\" | .mutation_install = \"sh \\(\$fix)/mutation-install.sh\""; use planord
sc planord --answers "$A"; check "plan order: the plan" 0 "$rc"
plan="$out"
n_install="$(grep -nF '@playwright/mcp' <<<"$plan" | head -1 | cut -d: -f1)"
n_mut="$(grep -nF 'mutation testing tool' <<<"$plan" | head -1 | cut -d: -f1)"
n_check="$(grep -nF "own check" <<<"$plan" | head -1 | cut -d: -f1)"
n_commit="$(grep -nF 'first commit' <<<"$plan" | head -1 | cut -d: -f1)"
{ [ -n "$n_install" ] && [ -n "$n_mut" ] && [ -n "$n_check" ] && [ -n "$n_commit" ]; } ||
  { echo "  plan order: the plan lacks a line for the browser package ($n_install), the mutation tool ($n_mut), the app's check ($n_check) or the first commit ($n_commit):"; echo "$plan" | sed 's/^/    /'; fails=$((fails+1)); }
plan_order="$(printf '%s install\n%s mutation-tool\n%s stack-check\n%s commit\n' "${n_install:-0}" "${n_mut:-0}" "${n_check:-0}" "${n_commit:-0}" | sort -n | awk '{print $2}' | tr '\n' ' ')"
go planord
check "plan order: the run" 0 "$r2"
run_order="$(jq -r '.steps[] | select(. == "install" or . == "mutation-tool" or . == "stack-check" or . == "commit")' "$P/private/scaffold-state.json" 2>&1 | tr '\n' ' ')"
is "plan order: the plan lists the steps in the order they ran" "$run_order" "$plan_order"
}

# --- run the cases side by side, a few at a time (lib/cases.sh): each has its own folders and logs; a failure line starts with two spaces
steps_list="target generator answers kit-files install stack-check commit dev-branch check-commit remote-created pushed tracker-setup"
names=""; pids=""
for f in $(compgen -A function | grep '^t_'); do
  case_slot
  ( "$f"; : >"$tmp/res/$f.done" ) >"$tmp/res/$f" 2>&1 &
  pids="$pids $!"; names="$names $f"; case_pids="$case_pids $!"
done
for s in $steps_list; do
  case_slot
  ( matrix_case "$s"; : >"$tmp/res/m-$s.done" ) >"$tmp/res/m-$s" 2>&1 &
  pids="$pids $!"; names="$names m-$s"; case_pids="$case_pids $!"
done
for p in $pids; do wait "$p"; done
for f in $names; do
  n="$(grep -c '^  ' "$tmp/res/$f" || true)"
  if [ "$n" -gt 0 ]; then echo "  -- ${f#t_}:"; cat "$tmp/res/$f"; fails=$((fails + n)); fi
  [ -f "$tmp/res/$f.done" ] || { echo "  -- ${f#t_}: the case stopped before its end:"; tail -n "$FAILED_CASE_TAIL_LINES" "$tmp/res/$f"; fails=$((fails + 1)); }
done

# --- the template ------------------------------------------------------------------------------------------------------------
is "the template's agent-kit.json says mutation: false" false "$(jq -c .mutation "$tpl/agent-kit.json")"
# Both autoloop moments are in the template, null; the autoloop key itself is not (off when missing, no key needed)
for m in autoloop-stopped autoloop-resumed; do
  is "the template's tracker.moments has $m" true "$(jq --arg m "$m" '.tracker.moments | has($m)' "$tpl/agent-kit.json")"
  is "the template's $m is null" null "$(jq -c --arg m "$m" '.tracker.moments[$m]' "$tpl/agent-kit.json")"
done
is "the template's agent-kit.json has no autoloop key" false "$(jq 'has("autoloop")' "$tpl/agent-kit.json")"
! grep -qF 'Copy the sections below' "$tpl/AGENTS.md" || { echo "  the template's AGENTS.md keeps line $COPY_NOTE_LINE ('Copy the sections below')"; fails=$((fails+1)); }

[ "$fails" -eq 0 ] || exit 1
exit 0
