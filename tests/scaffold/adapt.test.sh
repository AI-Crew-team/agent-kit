#!/usr/bin/env bash
# kit/skills/scaffold/scripts/scaffold.sh, adapt mode: the kit's files go into a project that already exists.
# Every project here is a git repository made in a mktemp folder. No generator, no package manager, no account is involved.
#
# Interface these tests fix (the builder implements exactly this; tests/scaffold/scaffold.test.sh holds the new-mode side):
#   Answers file, adapt mode: `"mode": "adapt"` plus exactly these fields, all present: name, target (the repository's top
#     folder, absolute), layout (committed|private), code_host (git|github), dev_branch, prod_branch, dev_deploy, prod_deploy,
#     check, test_paths (list), runtime_paths (list), preview, preview_stop, smoke, smoke_prod, e2e, tracker (file, github or
#     agent:NAME), writes (auto|ask|never), moments (object, the eight moment keys, each text or null), sizes (object, may be
#     empty), mutation (on|ready|off), lookups (list). Refused with exit 2, naming the field: a missing field, a wrong type, a
#     value out of its set, and the new-mode-only fields generator, platform, package_manager and test_file.
#     Optional: migrate_old_keys ("yes" only) lets the script remove tracker.set_status and tracker.release_items from an
#     existing agent-kit.json (the owner's yes to the playback). The mutation_* fields and mutation_install_ok work as in new mode.
#   Call: scaffold.sh --answers FILE --yes (one call). No action flag prints the plan and changes nothing.
#   Layout committed: agent-kit.json at the root, scripts under scripts/, the Task tracking section in AGENTS.md (CLAUDE.md when
#     there is no AGENTS.md), ignore lines in .gitignore. One commit on a new branch `kit-setup` cut from the current head.
#     A dirty tree is refused (exit 2, the files named); a repository with no commit is refused (exit 2, "make a first commit").
#   Layout private: private/agent-kit.json, private/scripts/, the section in CLAUDE.local.md at the root, the ignore lines in
#     .git/info/exclude (private/, .worktrees/, CLAUDE.local.md). No commit, no branch.
#   Both: the section sits between the lines `<!-- agent-kit:task-tracking:start -->` and `<!-- agent-kit:task-tracking:end -->`
#     (a rerun replaces what is between them). The script keeps its state in <target>/private/scaffold-state.json (steps named
#     as in new mode where the step is the same: `mutation-tool` and `commit`) and the answers in private/scaffold-answers.json. It ends by running `doctor --project <target>` from the kit's bin and prints
#     every line of it that is not ok. The hand-over output names `kit-setup` and the word merge (committed layout), lists a key
#     whose value is still the template's placeholder on a line with the words `not set` and the key, and lists an existing
#     scripts/land.sh or scripts/tracker.sh that it left alone on a line with the path and the words `left alone`, followed by
#     what the template would change (a diff). The plan has one line with both `commit` and `kit-setup` (committed layout).
# The cases run the script from a copy of the kit whose bin/doctor is a stub; the last case also runs the kit's own doctor on the
# result. The kit's hook tests never run here: they test the kit and not the project, and they took most of this suite's time.
source "$(dirname "$0")/../lib/lib.sh"
source "$(dirname "$0")/../lib/cases.sh"
# shellcheck source=../fixtures/scaffold/lint-tools.sh
source "$src/tests/fixtures/scaffold/lint-tools.sh"
# project_checks_pass LABEL DIR: every kit project check passes or does not apply
project_checks_pass() {
  local report
  report="$("$src/kit/bin/checks/project-checks" "$2" 2>&1)" || { echo "  $1: $report"; fails=$((fails+1)); }
}
readonly EXIT_USAGE=2
readonly UTC_TIME_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9:]{8}Z$'
readonly SHIFT_LABEL_ARGS=2
readonly MODE_EXECUTABLE=755
readonly GIT_MODE_EXECUTABLE=100755
readonly SHA_BITS=256
readonly MOMENT_KEY_COUNT=8
readonly LAYOUT_CASE=4
readonly WANT_INSTALLS=2
readonly HEAD_LINES_SHORT=3
readonly HEAD_LINES_DIFF=8
readonly HEAD_LINES_LONG=12
readonly TAIL_LINES=5
readonly COMM_ONLY_SECOND="-13"
readonly PREVIEW_PORT=4173
readonly SIZES_JSON='{"XS":1,"S":2,"M":3,"L":5,"XL":8}'
readonly CUSTOM_NESTED_JSON='[1, 2, 3]'
readonly BAD_NUMBER=3
readonly START_WAIT_POLLS=3000   # a busy computer can need minutes to get to the install
readonly START_POLL_SECONDS=0.1
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'chmod -R u+rwx "$tmp" 2>/dev/null; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME" "$tmp/cwd" "$tmp/log" "$tmp/in" "$tmp/res" "$tmp/b" "$tmp/k" "$tmp/o"
export GIT_CONFIG_NOSYSTEM=1
unset AGENT_KIT_PROJECT CLAUDE_CONFIG_DIR SCAFFOLD_FAIL_AFTER
printf '[user]\n\tname = Test User\n\temail = t@example.com\n[commit]\n\tgpgsign = false\n' >"$tmp/gitconfig"
export GIT_CONFIG_GLOBAL="$tmp/gitconfig"

FIX="$src/tests/fixtures/scaffold"
sc="$src/kit/skills/scaffold/scripts/scaffold.sh"
tpl="$src/kit/templates/project"
[ -f "$sc" ] || { echo "  scaffold.sh: $sc does not exist"; exit 1; }
tpl_smoke="$(jq -r .smoke "$tpl/agent-kit.json")"

# A copy of the kit: everything linked to the real kit except bin/doctor (a stub that logs its arguments, names the project and
# can be told to fail; it checks nothing) and the skill folder (copied, so the script finds this kit's bin and templates by its own path).
fk="$tmp/fakekit"; mkdir -p "$fk/bin" "$fk/skills"
for e in "$src"/kit/*; do n="$(basename "$e")"; case "$n" in bin|skills) ;; *) ln -s "$e" "$fk/$n" ;; esac; done
for e in "$src"/kit/bin/*; do n="$(basename "$e")"; [ "$n" = doctor ] || ln -s "$e" "$fk/bin/$n"; done
cp -R "$src/kit/skills/scaffold" "$fk/skills/scaffold"
cat >"$fk/bin/doctor" <<'STUB'
#!/bin/sh
echo "$*" >>"${DOCTOR_LOG:-/dev/null}"
dir=""; while [ $# -gt 0 ]; do case "$1" in --project) dir="$2"; shift ;; esac; shift; done
echo "doctor: project $dir"
[ -z "${STUB_DOCTOR_FAIL:-}" ] || { echo "  FAIL stub: a made-up failure line"; exit 1; }
exit 0
STUB
chmod +x "$fk/bin/doctor"
fksc="$fk/skills/scaffold/scripts/scaffold.sh"

# PATH shims that kill the script (their parent) at a chosen moment, used only by the cases that put them first on PATH:
#   chmod: the first call, with KILLFLAG set and not yet made, kills (that call sits inside the kit-files step, after the first script is copied).
#   git:   the first `git commit`, with GITFLAG set and not yet made, makes the commit and then kills.
realgit="$(command -v git)"; realchmod="$(command -v chmod)"
shim="$tmp/shim"; mkdir -p "$shim"
cat >"$shim/chmod" <<SHIM
#!/bin/bash
if [ -n "\${KILLFLAG:-}" ] && [ ! -f "\$KILLFLAG" ]; then touch "\$KILLFLAG"; kill -9 "\$PPID"; exit 1; fi
exec "$realchmod" "\$@"
SHIM
cat >"$shim/git" <<SHIM
#!/bin/bash
if [ "\${1:-}" = commit ] && [ -n "\${GITFLAG:-}" ] && [ ! -f "\$GITFLAG" ]; then touch "\$GITFLAG"; "$realgit" "\$@"; kill -9 "\$PPID"; exit 1; fi
exec "$realgit" "\$@"
SHIM
chmod +x "$shim/chmod" "$shim/git"

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
isnt() { [ "$2" != "$3" ] || { echo "  $1: unexpectedly '$3'"; fails=$((fails+1)); }; }
yes_() { local l="$1"; shift; "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
no_() { local l="$1"; shift; ! "$@" >/dev/null 2>&1 || { echo "  $l"; fails=$((fails+1)); }; }
cnt() { [ -f "$1" ] || { echo 0; return 0; }; grep -cF -- "$2" "$1" || true; }

XE=()
# sc CASE ARGS...: run the script from a neutral folder with the case's own logs; sets out (stdout and stderr) and rc.
sc() {
  local c="$1"; shift
  local e=(DOCTOR_LOG="$tmp/log/$c.doctor" FIXTURE_LOG="$tmp/log/$c.fix" AGENT_KIT_CHECK_LOG="$tmp/log/$c.checks")
  out="$(cd "$tmp/cwd" && env "${e[@]}" ${XE[@]+"${XE[@]}"} bash "${SC:-$fksc}" "$@" 2>&1)"; rc=$?
}

START='<!-- agent-kit:task-tracking:start -->'
END='<!-- agent-kit:task-tracking:end -->'

# mkrepo CASE [KIND]: the project in $tmp/ws/CASE/proj, on main with two commits, plus the branches develop and feature/x.
# KIND: std (default), claudeonly (CLAUDE.md and no AGENTS.md), nocommits (git init and one untracked file), scripts (own
# scripts/land.sh, scripts/tracker.sh and scripts/build.sh).
mkrepo() {
  local c="$1" kind="${2:-std}" p="$tmp/ws/$1/proj"
  mkdir -p "$p"; git -C "$p" init -q -b main
  if [ "$kind" = nocommits ]; then printf 'my notes\n' >"$p/notes.txt"; return 0; fi
  mkdir -p "$p/src" "$p/bin"
  printf 'echo hello\n' >"$p/src/app.sh"
  printf '#!/bin/sh\necho run\n' >"$p/bin/run"; chmod "$MODE_EXECUTABLE" "$p/bin/run"
  printf '# Proj\n\nMy own readme.\n' >"$p/README.md"
  printf 'check:\n\ttrue\n' >"$p/Makefile"
  case "$kind" in
    claudeonly) printf '# Rules for Claude\n\nBe nice.\n' >"$p/CLAUDE.md" ;;
    *) printf '# Proj rules\n\nUse tabs.\n\n## Commands\n\n- Check: `make check`.\n' >"$p/AGENTS.md"; printf '@AGENTS.md\n' >"$p/CLAUDE.md" ;;
  esac
  printf 'node_modules/\ndist/' >"$p/.gitignore"   # no newline at the end
  if [ "$kind" = scripts ]; then
    mkdir -p "$p/scripts"; printf '#!/bin/sh\necho custom land\n' >"$p/scripts/land.sh"; printf '#!/bin/sh\necho custom tracker\n' >"$p/scripts/tracker.sh"
    printf '#!/bin/sh\necho build\n' >"$p/scripts/build.sh"; chmod "$MODE_EXECUTABLE" "$p"/scripts/*.sh
  fi
  git -C "$p" add -A; git -C "$p" commit -q -m "first"
  mkdir -p "$p/docs"; printf 'A note.\n' >"$p/docs/notes.md"; git -C "$p" add -A; git -C "$p" commit -q -m "second"
  git -C "$p" branch develop; git -C "$p" branch feature/x
}
# amk CASE LAYOUT [KIND] [FILTER]: the repository and the case's answers file $tmp/in/CASE.json (FILTER is a jq filter on them).
amk() {
  local c="$1" lay="$2" kind="${3:-std}" pre=""
  mkrepo "$c" "$kind"
  [ "$lay" != private ] || pre="private/"
  jq -n --arg t "$tmp/ws/$c/proj" --arg lay "$lay" --arg pre "$pre" --arg fix "$FIX" --arg preview "echo http://localhost:$PREVIEW_PORT" '{
    mode: "adapt", name: "proj", target: $t, layout: $lay, code_host: "git",
    dev_branch: "develop", prod_branch: "main", dev_deploy: "echo deploy dev", prod_deploy: "echo deploy prod",
    check: "make check", test_paths: ["test/**", "**/*.test.*"], runtime_paths: ["src/**"],
    preview: $preview, preview_stop: "echo stopped",
    smoke: "echo smoke", smoke_prod: "echo smoke prod", e2e: "echo e2e",
    tracker: "file", writes: "ask",
    moments: {
      "planning-started": ($pre + "scripts/tracker.sh move <N> planning"),
      "spec-approved": null,
      "build-started": ($pre + "scripts/tracker.sh move <N> in-progress"),
      "build-finished": ($pre + "scripts/tracker.sh move <N> review"),
      "landed": "owner: move <N> to \"In QA\"",
      "release-checked": "agent: use the tracker tools to move item <N> to Ready",
      "released": ($pre + "scripts/tracker.sh move <N> done --close"),
      "sent-back": ($pre + "scripts/tracker.sh move <N> in-progress")
    },
    sizes: {}, mutation: "off", lookups: []
  }' | jq --arg fix "$FIX" --arg tmp "$tmp" "${4:-.}" >"$tmp/in/$c.json"
  A="$tmp/in/$c.json"; P="$tmp/ws/$c/proj"
}
MUT='.mutation = "on" | .mutation_tool = "fixture-mutator --ranges \"$MUTATION_RANGES\" --out \"$MUTATION_REPORT\""
  | .mutation_reader = "stryker" | .mutation_test = "sh \($fix)/check.sh" | .mutation_install = "sh \($fix)/mutation-install.sh"
  | .mutation_install_ok = "yes"'
mutation_want() {
  jq -S -c 'if .mutation == "off" then false
    else {tool: .mutation_tool, reader: .mutation_reader, test: .mutation_test} + (if .mutation == "ready" then {enabled: false} else {} end) end' "$1"
}

# sums DIR: "./path  sha256" for every file outside .git and private/, sorted
sums() { (cd "$1" && find . -path ./.git -prune -o -path ./private -prune -o -type f -print | LC_ALL=C sort | while IFS= read -r f; do printf '%s  %s\n' "$f" "$(shasum -a "$SHA_BITS" <"$f" | cut -d' ' -f1)"; done); }
# unchanged_except BEFORE AFTER ALLOWED...: prints each path of BEFORE (a sums file) that is gone or different in AFTER, except the allowed ones
unchanged_except() {
  local b="$1" a="$2" line p; shift "$SHIFT_LABEL_ARGS"
  while IFS= read -r line; do
    p="${line%%  *}"
    case " $* " in *" $p "*) continue ;; esac
    grep -qxF -- "$line" "$a" || echo "$p"
  done <"$b"
}
# snap DIR OUTFILE: refs, HEAD, status, file sums and the exclude file, as text
snap() {
  { git -C "$1" for-each-ref --format='%(refname) %(objectname)'; git -C "$1" symbolic-ref -q HEAD || git -C "$1" rev-parse HEAD
    git -C "$1" status --porcelain; sums "$1"; cat "$1/.git/info/exclude" 2>/dev/null; } >"$2" 2>&1
}
refs_now() { git -C "$1" for-each-ref --format='%(refname) %(objectname)'; }
# ktree CASE: the files of branch kit-setup extracted to $tmp/k/CASE
ktree() { rm -rf "${tmp:?}/k/$1"; mkdir -p "$tmp/k/$1"; git -C "$tmp/ws/$1/proj" archive kit-setup | tar -x -C "$tmp/k/$1"; }
# only_additions LABEL BEFORE AFTER: AFTER is BEFORE with lines added and none changed or removed
only_additions() {
  local gone
  gone="$(diff <(awk 1 "$2") <(awk 1 "$3") | grep '^<' || true)"
  [ -z "$gone" ] || { echo "  $1: lines of the original are gone or changed: $(head -n "$HEAD_LINES_SHORT" <<<"$gone" | tr '\n' ' ')"; fails=$((fails+1)); }
}
# prefix_kept LABEL BEFORE AFTER: AFTER starts with every byte of BEFORE
prefix_kept() { [ "$(head -c "$(wc -c <"$2" | tr -d ' ')" "$3" | shasum)" = "$(shasum <"$2")" ] || { echo "  $1: the file does not start with its original text"; fails=$((fails+1)); }; }
# marked FILE: the lines between the start and the end marker
marked() { awk -v s="$START" -v e="$END" '$0 == s {f=1; next} $0 == e {f=0} f' "$1"; }
# section_check LABEL FILE: one pair of markers, the Task tracking section between them, no slot left
section_check() {
  local l="$1" f="$2" m left
  is "$l: one start marker line" 1 "$(grep -cxF -- "$START" "$f" 2>/dev/null || true)"
  is "$l: one end marker line" 1 "$(grep -cxF -- "$END" "$f" 2>/dev/null || true)"
  m="$(marked "$f")"
  grep -qxF '## Task tracking' <<<"$m" || { echo "  $l: no '## Task tracking' heading between the markers"; fails=$((fails+1)); }
  contains "$l: the section names the tracker" "the file tracker" "$m"
  contains "$l: the Writes line says ask" ask "$(grep -i 'writes' <<<"$m" | head -1)"
  contains "$l: the owner: moment's text is in the section" "In QA" "$m"
  left="$(sed -E 's/<N>//g' <<<"$m" | grep -oE '<[A-Za-z][^<>]*>' | head -n "$HEAD_LINES_SHORT" || true)"
  is "$l: no angle-bracket slot left in the section" "" "$left"
}
# akcheck LABEL AKFILE ANSWERS PREFIX ROOT: a new agent-kit.json holds what the answers say. PREFIX is "" or "private/"; ROOT is
# the folder that holds the files it names.
akcheck() {
  local l="$1" k="$2" a="$3" pre="$4" root="$5" key v w
  yes_ "$l: agent-kit.json is valid JSON" jq -e . "$k"
  for key in writes show new create_slice file_bug moments; do
    [ -n "$(jq -r --arg k "$key" '.tracker[$k] // empty' "$k" 2>/dev/null)" ] || { echo "  $l: agent-kit.json lacks tracker.$key"; fails=$((fails+1)); }
  done
  is "$l: tracker.moments is the answers' moments, unchanged" "$(jq -S -c .moments "$a")" "$(jq -S -c .tracker.moments "$k" 2>&1)"
  is "$l: all eight moment keys" "$MOMENT_KEY_COUNT" "$(jq '.tracker.moments | keys | length' "$k" 2>&1)"
  is "$l: tracker.writes" "$(jq -r .writes "$a")" "$(jq -r .tracker.writes "$k" 2>&1)"
  for key in set_status release_items; do is "$l: no tracker.$key" false "$(jq --arg k "$key" '.tracker | has($k)' "$k" 2>&1)"; done
  case "$(jq -r .tracker "$a")" in
    file) is "$l: tracker.name" "the file tracker" "$(jq -r .tracker.name "$k" 2>&1)" ;;
    github) is "$l: tracker.name" "GitHub issues" "$(jq -r .tracker.name "$k" 2>&1)" ;;
  esac
  is "$l: mutation" "$(mutation_want "$a")" "$(jq -S -c .mutation "$k" 2>&1)"
  is "$l: dev branch" "$(jq -r .dev_branch "$a")" "$(jq -r .environments.dev.branch "$k" 2>&1)"
  is "$l: prod branch" "$(jq -r .prod_branch "$a")" "$(jq -r .environments.prod.branch "$k" 2>&1)"
  is "$l: dev deploy" "$(jq -r .dev_deploy "$a")" "$(jq -r .environments.dev.deploy "$k" 2>&1)"
  is "$l: prod deploy" "$(jq -r .prod_deploy "$a")" "$(jq -r .environments.prod.deploy "$k" 2>&1)"
  for key in preview preview_stop smoke smoke_prod e2e; do is "$l: $key" "$(jq -r --arg k "$key" '.[$k]' "$a")" "$(jq -r --arg k "$key" '.[$k]' "$k" 2>&1)"; done
  for key in test_paths runtime_paths; do is "$l: $key" "$(jq -c --arg k "$key" '.[$k]' "$a")" "$(jq -c --arg k "$key" '.[$k]' "$k" 2>&1)"; done
  contains "$l: check holds the answer's command" "$(jq -r .check "$a")" "$(jq -r .check "$k" 2>&1)"
  is "$l: risk_paths is filled with none" '[]' "$(jq -c .risk_paths "$k" 2>&1)"
  is "$l: critical_modules is filled with none" '[]' "$(jq -c .critical_modules "$k" 2>&1)"
  for key in open_item open merge revert; do
    [ -n "$(jq -r --arg k "$key" '.code_host[$k] // empty' "$k" 2>/dev/null)" ] || { echo "  $l: agent-kit.json lacks code_host.$key"; fails=$((fails+1)); }
  done
  # every command the kit's own keys run names a script that exists, under scripts/ or private/scripts/ as the layout says
  while IFS= read -r v; do
    w="${v%% *}"
    case "$w" in */*) ;; *) continue ;; esac
    case "$w" in "${pre}scripts/"*) ;; *) echo "  $l: the command '$v' does not run from ${pre}scripts/"; fails=$((fails+1)); continue ;; esac
    [ -f "$root/$w" ] || { echo "  $l: the command '$v' names $w, which does not exist"; fails=$((fails+1)); }
  done < <(jq -r '[.tracker.show, .tracker.new, .tracker.create_slice, .tracker.file_bug, .tracker.size, .code_host.open_item, .code_host.open, .code_host.merge, .code_host.revert, .land] | .[] | select(. != null and (startswith("agent:") | not))' "$k" 2>/dev/null)
}
# scripts_check LABEL DIR: the copied scripts are the kit's, executable
scripts_check() {
  local l="$1" d="$2" f
  yes_ "$l: land.sh is the template's" cmp -s "$d/land.sh" "$tpl/land.sh"
  yes_ "$l: tracker.sh is the file adapter" cmp -s "$d/tracker.sh" "$tpl/trackers/file.sh"
  yes_ "$l: code-host.sh is the git adapter" cmp -s "$d/code-host.sh" "$tpl/code-hosts/git.sh"
  for f in land.sh tracker.sh code-host.sh; do yes_ "$l: $f is executable" test -x "$d/$f"; done
}

# =============================================================================================================================
# the committed layout
# =============================================================================================================================
t_committed() {
amk com committed; local c=com
sums "$P" >"$tmp/b/$c.sums"; refs_now "$P" >"$tmp/b/$c.refs"; ls -A "$tmp/ws/$c" >"$tmp/b/$c.parent"
cp "$P/AGENTS.md" "$tmp/o/$c.agents"; cp "$P/.gitignore" "$tmp/o/$c.gitignore"
main0="$(git -C "$P" rev-parse main)"
sc $c --answers "$A" --yes
check "1: adapt mode, committed layout" 0 "$rc"
yes_ "1: the branch kit-setup exists" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
is "1: one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
is "1: kit-setup is cut from the head it started at" "$main0" "$(git -C "$P" rev-parse kit-setup~1 2>&1)"
is "1: main has the same head" "$main0" "$(git -C "$P" rev-parse main 2>&1)"
is "1: every other branch is where it was" "$(cat "$tmp/b/$c.refs")" "$(refs_now "$P" | grep -v '^refs/heads/kit-setup ')"
is "1: a file's executable bit is kept" "$GIT_MODE_EXECUTABLE" "$(git -C "$P" ls-tree kit-setup -- bin/run | awk '{print $1}')"
ktree $c; K="$tmp/k/$c"
is "1: nothing is deleted on kit-setup" "" "$(git -C "$P" diff --name-only --diff-filter=D main kit-setup)"
is "1: the files kit-setup changes" ".gitignore AGENTS.md" "$(git -C "$P" diff --name-only --diff-filter=M main kit-setup | tr '\n' ' ' | sed 's/ $//')"
added="$(git -C "$P" diff --name-only --diff-filter=A main kit-setup | LC_ALL=C sort | tr '\n' ' ')"
for f in agent-kit.json scripts/land.sh scripts/tracker.sh scripts/code-host.sh; do
  case " $added " in *" $f "*) ;; *) echo "  1: kit-setup does not add $f (adds: $added)"; fails=$((fails+1)) ;; esac
done
for f in $added; do case "$f" in agent-kit.json|scripts/*|structure-baseline.json|literals-baseline.json|vue-template-baseline.json) ;; *) echo "  1: kit-setup adds $f, which is no kit file"; fails=$((fails+1)) ;; esac; done
for f in scripts/land.sh scripts/tracker.sh scripts/code-host.sh; do is "1: $f mode in git" "$GIT_MODE_EXECUTABLE" "$(git -C "$P" ls-tree kit-setup -- "$f" | awk '{print $1}')"; done
scripts_check "1" "$K/scripts"
akcheck "1" "$K/agent-kit.json" "$A" "" "$K"
is "1: the stored answers equal the answers" "$(jq -S . "$A")" "$(jq -S . "$P/private/scaffold-answers.json" 2>&1)"
is "1: private/ is not committed" "" "$(git -C "$P" ls-tree -r --name-only kit-setup -- private)"
# the instructions file: the original text, then the marked section
prefix_kept "1: AGENTS.md" "$tmp/o/$c.agents" "$K/AGENTS.md"
section_check "1: AGENTS.md" "$K/AGENTS.md"
only_additions "1: .gitignore" "$tmp/o/$c.gitignore" "$K/.gitignore"
for l in node_modules/ dist/ private/ .worktrees/; do is "1: .gitignore has $l once" 1 "$(grep -cxF -- "$l" "$K/.gitignore")"; done
# 2: no file that existed is deleted or overwritten, but the three
sums "$P" >"$tmp/b/$c.after"; sums "$K" >"$tmp/b/$c.kafter"
is "2: files of the work tree changed or gone, but the three" "" "$(unchanged_except "$tmp/b/$c.sums" "$tmp/b/$c.after" ./AGENTS.md ./agent-kit.json ./.gitignore | tr '\n' ' ')"
is "2: files of kit-setup changed or gone, but the three" "" "$(unchanged_except "$tmp/b/$c.sums" "$tmp/b/$c.kafter" ./AGENTS.md ./agent-kit.json ./.gitignore | tr '\n' ' ')"
is "2: the parent folder holds only the project" "$(cat "$tmp/b/$c.parent")" "$(ls -A "$tmp/ws/$c")"
# the hand-over and the closing doctor run
contains "1: the hand-over names kit-setup" kit-setup "$out"
contains "1: the hand-over says how to merge it" merge "$out"
grep -qF -- "--project $P" "$tmp/log/$c.doctor" 2>/dev/null || { echo "  1: the script did not end with doctor --project $P (log: $(cat "$tmp/log/$c.doctor" 2>&1))"; fails=$((fails+1)); }
contains "1: the doctor lines are shown" "doctor: project" "$out"
# 3: a second run with the same answers changes nothing
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "3: the second run" 0 "$rc"
snap "$P" "$tmp/b/$c.snap2"
yes_ "3: the second run changed nothing (refs, HEAD, status, files, exclude)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" || diff "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" | head -n "$HEAD_LINES_DIFF" | sed 's/^/    /'
is "3: still one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
# 9: the kit's project checks pass on the result
git -C "$P" checkout -q kit-setup 2>/dev/null
is "1: a clean tree on kit-setup" "" "$(git -C "$P" status --porcelain 2>&1)"
project_checks_pass "9: every kit project check passes (committed layout)" "$P"
}

# =============================================================================================================================
# the private layout
# =============================================================================================================================
t_private() {
amk prv private; local c=prv
printf '# my own local ignores\nmy-local-ignore\n' >>"$P/.git/info/exclude"
sums "$P" >"$tmp/b/$c.sums"; refs_now "$P" >"$tmp/b/$c.refs"; cp "$P/.git/info/exclude" "$tmp/o/$c.exclude"; ls -A "$tmp/ws/$c" >"$tmp/b/$c.parent"
head0="$(git -C "$P" rev-parse HEAD)"; commits0="$(git -C "$P" rev-list --all --count)"
sc $c --answers "$A" --yes
check "4: adapt mode, private layout" 0 "$rc"
is "4: no commit is made" "$head0" "$(git -C "$P" rev-parse HEAD 2>&1)"
is "4: no commit on any branch" "$commits0" "$(git -C "$P" rev-list --all --count 2>&1)"
is "4: no branch is made or moved" "$(cat "$tmp/b/$c.refs")" "$(refs_now "$P")"
is "4: git status --porcelain is empty" "" "$(git -C "$P" status --porcelain 2>&1)"
sums "$P" >"$tmp/b/$c.after"
is "4: no file that existed is changed or gone (AGENTS.md and .gitignore stay as they were)" "" "$(unchanged_except "$tmp/b/$c.sums" "$tmp/b/$c.after" | tr '\n' ' ')"
new="$(LC_ALL=C comm "$COMM_ONLY_SECOND" <(cut -d' ' -f1 "$tmp/b/$c.sums") <(cut -d' ' -f1 "$tmp/b/$c.after") | tr '\n' ' ')"
is "4: the only new file outside private/ is CLAUDE.local.md" "./CLAUDE.local.md " "$new"
[ ! -e "$P/agent-kit.json" ] || { echo "  4: agent-kit.json was written at the root"; fails=$((fails+1)); }
[ ! -e "$P/scripts" ] || { echo "  4: a scripts/ folder was made at the root"; fails=$((fails+1)); }
yes_ "4: private/agent-kit.json exists" test -f "$P/private/agent-kit.json"
scripts_check "$LAYOUT_CASE" "$P/private/scripts"
akcheck "$LAYOUT_CASE" "$P/private/agent-kit.json" "$A" "private/" "$P"
is "4: the stored answers equal the answers" "$(jq -S . "$A")" "$(jq -S . "$P/private/scaffold-answers.json" 2>&1)"
only_additions "$LAYOUT_CASE: .git/info/exclude" "$tmp/o/$c.exclude" "$P/.git/info/exclude"
for l in private/ .worktrees/ CLAUDE.local.md my-local-ignore; do is "4: .git/info/exclude has $l once" 1 "$(grep -cxF -- "$l" "$P/.git/info/exclude")"; done
yes_ "4: CLAUDE.local.md is ignored" git -C "$P" check-ignore -q CLAUDE.local.md
yes_ "4: private/agent-kit.json is ignored" git -C "$P" check-ignore -q private/agent-kit.json
section_check "$LAYOUT_CASE: CLAUDE.local.md" "$P/CLAUDE.local.md"
is "4: the parent folder holds only the project" "$(cat "$tmp/b/$c.parent")" "$(ls -A "$tmp/ws/$c")"
grep -qF -- "--project $P" "$tmp/log/$c.doctor" 2>/dev/null || { echo "  4: the script did not end with doctor --project $P"; fails=$((fails+1)); }
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "3: the second run, private layout" 0 "$rc"
snap "$P" "$tmp/b/$c.snap2"
yes_ "3: the second run changed nothing, private layout" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" || diff "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" | head -n "$HEAD_LINES_DIFF" | sed 's/^/    /'
project_checks_pass "9: every kit project check passes (private layout)" "$P"
}
# a CLAUDE.local.md that exists already (and is already ignored): its text stays, the section is added, the line is not doubled
t_private_local() {
amk prvl private; local c=prvl
printf 'CLAUDE.local.md\n' >>"$P/.git/info/exclude"
printf '# My local notes\n\nKeep this.\n' >"$P/CLAUDE.local.md"; cp "$P/CLAUDE.local.md" "$tmp/o/$c.local"
sc $c --answers "$A" --yes
check "4: a CLAUDE.local.md that exists" 0 "$rc"
prefix_kept "$LAYOUT_CASE: CLAUDE.local.md" "$tmp/o/$c.local" "$P/CLAUDE.local.md"
section_check "4: existing CLAUDE.local.md" "$P/CLAUDE.local.md"
is "4: the exclude line is not doubled" 1 "$(grep -cxF CLAUDE.local.md "$P/.git/info/exclude")"
is "4: git status --porcelain is empty" "" "$(git -C "$P" status --porcelain 2>&1)"
}

# =============================================================================================================================
# an agent-kit.json with the old tracker keys
# =============================================================================================================================
# migrate_case CASE LAYOUT YESNO: the project has its own agent-kit.json with set_status and release_items. YESNO is the value of
# migrate_old_keys in the answers ("yes", or "none" for no such field).
migrate_case() {
  local c="$1" lay="$2" yn="$3" f="" want have
  if [ "$yn" = none ]; then amk "$c" "$lay"; else amk "$c" "$lay" std ".migrate_old_keys = \"$yn\""; fi
  jq -n --argjson sizes "$SIZES_JSON" --arg preview "echo http://localhost:$PREVIEW_PORT" --argjson nested "$CUSTOM_NESTED_JSON" '{
    check: "make check", test_paths: ["test/**", "**/*.test.*"], risk_paths: ["src/auth/**"], critical_modules: ["src/pay"],
    environments: {
      dev: {branch: "develop", deploy: "echo deploy dev", address: "https://dev.example.invalid", writes: true, deploy_on: "merge"},
      prod: {branch: "main", deploy: "echo deploy prod", address: "https://prod.example.invalid", writes: false}},
    tracker: {name: "the file tracker", show: "task issue:show <N>", new: "task issue:new", create_slice: "task issue:slice <N>",
      file_bug: "task issue:bug", size: "task issue:size <N>", sizes: $sizes, search: "task issue:search",
      set_status: "task issue:status <N>", release_items: "task release:items", custom_note: "keep me"},
    code_host: {open_item: "task host:open-item", open: "task host:open", merge: "task host:merge", revert: "task host:revert <sha>"},
    preview: $preview, preview_stop: "echo stopped", land: "task land",
    smoke: "echo smoke", smoke_prod: "echo smoke prod", e2e: "echo e2e", runtime_paths: ["src/**"],
    custom_top: {nested: $nested, on: true}}' >"$tmp/o/$c.existing.json"
  jq -S '.' "$tmp/o/$c.existing.json" >/dev/null
  jq --argjson s "$SIZES_JSON" '.sizes = $s' "$A" >"$A.new"; mv "$A.new" "$A"
  if [ "$lay" = private ]; then
    mkdir -p "$P/private"; cp "$tmp/o/$c.existing.json" "$P/private/agent-kit.json"; f="$P/private/agent-kit.json"
    printf 'private/\n' >>"$P/.git/info/exclude"
  else
    cp "$tmp/o/$c.existing.json" "$P/agent-kit.json"; git -C "$P" add agent-kit.json; git -C "$P" commit -q -m "own agent-kit.json"
  fi
  sc "$c" --answers "$A" --yes
  check "5: $lay layout, migrate_old_keys $yn" 0 "$rc"
  if [ "$lay" = committed ]; then ktree "$c"; f="$tmp/k/$c/agent-kit.json"; fi
  cs="$(jq -r '.commits_since // ""' "$f" 2>/dev/null)"
  [[ $cs =~ $UTC_TIME_RE ]] || { echo "  5: $lay layout, migrate_old_keys $yn: commits_since is not a UTC time: '$cs'"; fails=$((fails+1)); }
  want="$(jq -S --argjson m "$(jq -c .moments "$A")" --arg yn "$yn" --arg cs "$cs" '
    (if $yn == "yes" then .tracker |= del(.set_status, .release_items) else . end)
    | .tracker.writes = "ask" | .tracker.moments = $m | .mutation = false | .tag_format = "default" | .commits_since = $cs' "$tmp/o/$c.existing.json")"
  # the check gets the new calls in front, and the project a profile (tests/scaffold-checks/ holds which)
  local prefix="" new_check old_check
  [ "$lay" != private ] || prefix="private/"
  old_check="$(jq -r .check <<<"$want")"
  new_check="$(jq -r .check "$f" 2>/dev/null | tr '\n' ' ')"; new_check="${new_check% }"
  [[ "$new_check" == *"${prefix}scripts/structure/check-structure.sh"*"$old_check"* ]] ||
    { echo "  5: $lay layout, migrate_old_keys $yn: check is not the structure check, then '$old_check': $new_check"; fails=$((fails+1)); }
  want="$(jq -S --arg c "$(jq -r .check "$f" 2>/dev/null)" '.check = $c | .layout.profile = "scripts"' <<<"$want")"
  have="$(jq -S . "$f" 2>&1)"
  if [ "$want" != "$have" ]; then
    echo "  5: $lay layout, migrate_old_keys $yn: agent-kit.json is not the old one plus the answers' keys:"
    diff <(echo "$want") <(echo "$have") | head -n "$HEAD_LINES_LONG" | sed 's/^/    /'
    fails=$((fails+1))
  fi
  if [ "$yn" != yes ]; then
    is "5: without the owner's yes the old keys stay (set_status)" "task issue:status <N>" "$(jq -r .tracker.set_status "$f")"
    is "5: without the owner's yes the old keys stay (release_items)" "task release:items" "$(jq -r .tracker.release_items "$f")"
  fi
  [ "$lay" != committed ] || git -C "$P" checkout -q kit-setup 2>/dev/null
  yes_ "5: the tracker-moments project check passes on the result" bash "$src/kit/project-checks/tracker-moments.sh" "$P"
}
t_migrate_committed_yes() { migrate_case mig1 committed yes; }
t_migrate_committed_no() { migrate_case mig2 committed no; }
t_migrate_committed_none() { migrate_case mig3 committed none; }
t_migrate_private_yes() { migrate_case mig4 private yes; }

# A project made from the kit's old template (before moments): tracker.set_status and release_items, and NO tracker.new.
# /build stops without tracker.new, so adapt mode must leave one, whatever the owner said about the old keys.
old_template_json() {
  cat <<'OLDJSON'
{
  "check": "npm run lint && npm test",
  "test_paths": ["test/**", "**/*.test.*", "e2e/**"],
  "risk_paths": ["src/auth/**", "src/billing/**", "migrations/**"],
  "environments": {
    "dev": { "branch": "develop", "deploy": "echo 'set environments.dev.deploy in agent-kit.json' >&2; exit 2", "address": "http://localhost:3000", "writes": true, "deploy_on": "merge" },
    "prod": { "branch": "main", "deploy": "echo 'set environments.prod.deploy in agent-kit.json' >&2; exit 2", "address": "https://example.invalid", "writes": false }
  },
  "tracker": {
    "show": "scripts/tracker.sh show <N>",
    "size": "scripts/tracker.sh size <N>",
    "create_slice": "scripts/tracker.sh create-slice <N>",
    "set_status": "scripts/tracker.sh set-status <N>",
    "file_bug": "scripts/tracker.sh file-bug",
    "release_items": "scripts/tracker.sh release-items"
  },
  "code_host": {
    "open_item": "scripts/code-host.sh open-item",
    "open": "scripts/code-host.sh open",
    "merge": "scripts/code-host.sh merge",
    "revert": "scripts/code-host.sh revert <sha>"
  },
  "preview": "echo 'set preview in agent-kit.json' >&2; exit 2",
  "preview_stop": "echo 'set preview_stop in agent-kit.json' >&2; exit 2",
  "land": "scripts/land.sh",
  "smoke": "echo 'set smoke in agent-kit.json' >&2; exit 2",
  "smoke_prod": "echo 'set smoke_prod in agent-kit.json' >&2; exit 2",
  "e2e": "echo 'set e2e in agent-kit.json' >&2; exit 2",
  "runtime_paths": ["src/**", "package.json", "package-lock.json"],
  "critical_modules": [],
  "mutation": false
}
OLDJSON
}
# oldtpl_case CASE YESNO [FILTER]: an existing agent-kit.json from the old template, adapt, then the keys the stages need
oldtpl_case() {
  local c="$1" yn="$2" key v f
  amk "$c" committed std ".migrate_old_keys = \"$yn\" | .sizes = $SIZES_JSON | ${3:-.}"
  old_template_json >"$P/agent-kit.json"; git -C "$P" add agent-kit.json; git -C "$P" commit -q -m "old kit template"
  sc "$c" --answers "$A" --yes
  check "old template, migrate_old_keys $yn" 0 "$rc"
  ktree "$c"; f="$tmp/k/$c/agent-kit.json"
  for key in writes new show create_slice file_bug moments size sizes name; do
    [ "$(jq -r --arg k "$key" '.tracker[$k] | if . == null then "" else "set" end' "$f" 2>/dev/null)" = set ] ||
      { echo "  old template, migrate_old_keys $yn: agent-kit.json lacks tracker.$key (the stages need it)"; fails=$((fails+1)); }
  done
  v="$(jq -r '.tracker.new | if type == "string" then . else "" end' "$f" 2>/dev/null)"
  [ -n "$v" ] || { echo "  old template, migrate_old_keys $yn: tracker.new is not a non-empty text"; fails=$((fails+1)); }
  ot_new="$v"
}
t_oldtpl_yes() {
local v; oldtpl_case ot1 yes; v="$ot_new"
case "$v" in scripts/tracker.sh*) ;; *) echo "  migrate yes: tracker.new for the file adapter is not a scripts/tracker.sh command: '$v'"; fails=$((fails+1)) ;; esac
}
t_oldtpl_no() {
local v; oldtpl_case ot2 no; v="$ot_new"
case "$v" in scripts/tracker.sh*) ;; *) echo "  migrate no: tracker.new for the file adapter is not a scripts/tracker.sh command: '$v'"; fails=$((fails+1)) ;; esac
is "migrate no: set_status stays" "scripts/tracker.sh set-status <N>" "$(jq -r .tracker.set_status "$tmp/k/ot2/agent-kit.json" 2>&1)"
}
t_oldtpl_agent() {
local v; oldtpl_case ot3 yes '.tracker = "agent:Linear" | .moments["planning-started"] = "agent: use the Linear tools to move item <N> to Planning"
  | .moments["build-started"] = "agent: use the Linear tools to move item <N> to In Progress"
  | .moments["build-finished"] = "owner: move <N> to \"In Review\"" | .moments["released"] = "agent: use the Linear tools to move item <N> to Done"
  | .moments["sent-back"] = null'; v="$ot_new"
case "$v" in 'agent: '*Linear*) ;; *) echo "  agent tracker: tracker.new is not an agent: line naming Linear: '$v'"; fails=$((fails+1)) ;; esac
}

# a project that was adapted and merged, with no state of the script: a run changes nothing and makes no commit
t_migrated_rerun() {
amk mrr committed; local c=mrr
sc $c --answers "$A" --yes; check "rerun: the first run" 0 "$rc"
git -C "$P" checkout -q main; git -C "$P" merge -q --ff-only kit-setup
rm -f "$P/private/scaffold-state.json" "$P/private/scaffold-answers.json"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "5: a rerun on a project that is already adapted" 0 "$rc"
snap "$P" "$tmp/b/$c.snap2"
yes_ "5: it changes nothing and makes no commit" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" || diff "$tmp/b/$c.snap1" "$tmp/b/$c.snap2" | head -n "$HEAD_LINES_DIFF" | sed 's/^/    /'
is "5: no commit after the merge" "" "$(git -C "$P" rev-list main..HEAD)"
}

# an old section between the markers is replaced; the text around it stays
t_stale_section() {
amk stl committed; local c=stl
{ cat "$P/AGENTS.md"; printf '\n%s\n## Task tracking\n\n- Tracker: an old one.\n- A stale line.\n%s\n\n## After the section\n\nMy own closing text.\n' "$START" "$END"; } >"$P/AGENTS.md.new"
mv "$P/AGENTS.md.new" "$P/AGENTS.md"; git -C "$P" add -A; git -C "$P" commit -q -m "old section"
cp "$P/AGENTS.md" "$tmp/o/$c.agents"
sc $c --answers "$A" --yes
check "section: a rerun on an old section" 0 "$rc"
ktree $c; f="$tmp/k/$c/AGENTS.md"
section_check "section" "$f"
! grep -qF 'A stale line.' "$f" || { echo "  section: the stale line is still there"; fails=$((fails+1)); }
! grep -qF 'an old one' "$f" || { echo "  section: the old tracker line is still there"; fails=$((fails+1)); }
contains "section: the text after the section stays" "My own closing text." "$(cat "$f")"
contains "section: the heading after the section stays" "## After the section" "$(cat "$f")"
contains "section: the text before the section stays" "Use tabs." "$(cat "$f")"
is "section: one Task tracking heading" 1 "$(grep -cxF '## Task tracking' "$f")"
}

# no AGENTS.md: the section goes into the instructions file the project's agents already read
t_claudemd_only() {
amk cmo committed claudeonly; local c=cmo
cp "$P/CLAUDE.md" "$tmp/o/$c.claude"
sc $c --answers "$A" --yes
check "instructions file: CLAUDE.md only" 0 "$rc"
ktree $c
prefix_kept "instructions file: CLAUDE.md" "$tmp/o/$c.claude" "$tmp/k/$c/CLAUDE.md"
section_check "instructions file: CLAUDE.md" "$tmp/k/$c/CLAUDE.md"
[ ! -e "$tmp/k/$c/AGENTS.md" ] || { echo "  instructions file: an AGENTS.md was made next to CLAUDE.md"; fails=$((fails+1)); }
}

# =============================================================================================================================
# Existing scripts are left alone and listed
# =============================================================================================================================
t_own_scripts() {
amk ows committed scripts; local c=ows
cp "$P/scripts/land.sh" "$tmp/o/$c.land"; cp "$P/scripts/tracker.sh" "$tmp/o/$c.tracker"; cp "$P/scripts/build.sh" "$tmp/o/$c.build"
sc $c --answers "$A" --yes
check "scripts: a project with its own land.sh and tracker.sh" 0 "$rc"
ktree $c; K="$tmp/k/$c"
yes_ "scripts: land.sh is left alone" cmp -s "$tmp/o/$c.land" "$K/scripts/land.sh"
yes_ "scripts: tracker.sh is left alone" cmp -s "$tmp/o/$c.tracker" "$K/scripts/tracker.sh"
yes_ "scripts: build.sh is left alone" cmp -s "$tmp/o/$c.build" "$K/scripts/build.sh"
yes_ "scripts: the missing code-host.sh is copied" cmp -s "$tpl/code-hosts/git.sh" "$K/scripts/code-host.sh"
for f in land.sh tracker.sh; do
  line="$(grep -F "scripts/$f" <<<"$out" | grep -i 'left alone' | head -1)"
  [ -n "$line" ] || { echo "  scripts: the hand-over has no line with scripts/$f and 'left alone'"; fails=$((fails+1)); }
done
contains "scripts: the hand-over shows what the template's land.sh would change" "echo custom land" "$out"
contains "scripts: the hand-over shows what the template's tracker.sh would change" "echo custom tracker" "$out"
yes_ "scripts: the project's own scripts keep their mode" test "$(git -C "$P" ls-tree kit-setup -- scripts/land.sh | awk '{print $1}')" = "$GIT_MODE_EXECUTABLE"
}

# The private layout, a project with NO private/ folder, the moments in the plain form adapt.md tells the session to write
# (scripts/tracker.sh move <N> <status>). Every command the kit runs must name a script that exists, under private/scripts/.
t_private_plain_moments() {
amk ppm private std '.moments |= with_entries(.value |= (if type == "string" then sub("^private/"; "") else . end))'; local c=ppm k w v
[ ! -e "$P/private" ] || { echo "  the fixture has a private/ folder already"; fails=$((fails+1)); }
contains "the answers use the plain form" '"scripts/tracker.sh move <N> planning"' "$(jq -c .moments "$A")"
sc $c --answers "$A" --yes
check "private layout, plain moments" 0 "$rc"
k="$P/private/agent-kit.json"
while IFS= read -r v; do
  w="${v%% *}"
  case "$w" in private/scripts/*) ;; *) echo "  the command '$v' does not run from private/scripts/"; fails=$((fails+1)); continue ;; esac
  (cd "$P" && test -x "$w") || { echo "  the command '$v': its first word $w is not an executable file from the project root"; fails=$((fails+1)); }
done < <(jq -r '[(.tracker.moments[]?), .tracker.show, .tracker.new, .tracker.size, .tracker.create_slice, .tracker.file_bug, .tracker.search, .land, (.code_host[]?)]
  | .[] | select(type == "string" and (startswith("agent:") | not) and (startswith("owner:") | not))' "$k" 2>/dev/null)
is "a moment is rewritten to the private path" "private/scripts/tracker.sh move <N> planning" "$(jq -r '.tracker.moments["planning-started"]' "$k" 2>&1)"
is "the released moment keeps its flag" "private/scripts/tracker.sh move <N> done --close" "$(jq -r '.tracker.moments.released' "$k" 2>&1)"
is "an owner: moment is left as it is" 'owner: move <N> to "In QA"' "$(jq -r '.tracker.moments.landed' "$k" 2>&1)"
}

# N1: committed layout. Back on the branch the script started from, the script's own files in private/ must not show as untracked.
t_committed_private_ignored() {
amk cpi committed; local c=cpi
sc $c --answers "$A" --yes
check "N1: adapt mode, committed layout" 0 "$rc"
is "N1: the script ends on the branch it started from" main "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
is "N1: git status --porcelain is empty on the original branch" "" "$(git -C "$P" status --porcelain 2>&1)"
for f in private/scaffold-answers.json private/scaffold-state.json; do
  yes_ "N1: $f is ignored on the original branch" git -C "$P" check-ignore -q "$f"
done
}

# N2: the mutation install fails in the committed layout. The script stops where it is: its files stay uncommitted on
# kit-setup, main is untouched, and the same command finishes.
t_mutation_fail_stop() {
amk mfr committed std "$MUT | .mutation_install = \"sh \\(\$fix)/mutation-install.sh \\(\$tmp)/mfr.marker\""; local c=mfr
main0="$(git -C "$P" rev-parse main)"
sc $c --answers "$A" --yes
check "N2: the install fails" 1 "$rc"
is "N2: HEAD stays on kit-setup" kit-setup "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
is "N2: nothing is committed" 0 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
is "N2: main is where it was" "$main0" "$(git -C "$P" rev-parse main 2>&1)"
yes_ "N2: the kit's agent-kit.json stays" test -f "$P/agent-kit.json"
contains "N2: the message points to git status" "git status" "$out"
yes_ "N2: the state file is there" test -f "$P/private/scaffold-state.json"
no_ "N2: the state file does not record mutation-tool" jq -e '.steps | index("mutation-tool") != null' "$P/private/scaffold-state.json"
sc $c --answers "$A" --yes
check "N2: the rerun" 0 "$rc"
is "N2: the rerun ends on the original branch" main "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
is "N2: after the rerun, one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
yes_ "N2: after the rerun, agent-kit.json is on kit-setup" git -C "$P" cat-file -e kit-setup:agent-kit.json
yes_ "N2: after the rerun, what the install wrote is on kit-setup" git -C "$P" cat-file -e kit-setup:mutation-tool.lock
is "N2: after the rerun, git status --porcelain is empty" "" "$(git -C "$P" status --porcelain 2>&1)"
}

# N3: an own scripts/tracker.sh that has no `move` is left alone, and the hand-over says the moments need it.
t_own_tracker_nomove() {
amk onm committed scripts; local c=onm line
sc $c --answers "$A" --yes
check "N3: an own tracker.sh without move" 0 "$rc"
line="$(grep -F 'scripts/tracker.sh' <<<"${out//"$src"/}" | grep -w 'move' | grep -vE '^    [-+ @]' | head -1 || true)"
[ -n "$line" ] || { echo "  N3: no hand-over line names scripts/tracker.sh and the word move (the moments need it)"; fails=$((fails+1)); }
# an own tracker.sh that does handle move: no such line
amk onm2 committed scripts; c=onm2
printf '#!/bin/sh\ncase "$1" in\n  move) echo moved ;;\n  *) echo custom tracker ;;\nesac\n' >"$P/scripts/tracker.sh"
git -C "$P" add -A; git -C "$P" commit -q -m "tracker with move"
sc $c --answers "$A" --yes
check "N3: an own tracker.sh with move" 0 "$rc"
line="$(grep -F 'scripts/tracker.sh' <<<"${out//"$src"/}" | grep -w 'move' | grep -vE '^    [-+ @]' | head -1 || true)"
[ -z "$line" ] || { echo "  N3: the hand-over warns about move although the own tracker.sh has it: $line"; fails=$((fails+1)); }
}

# =============================================================================================================================
# what adapt mode refuses
# =============================================================================================================================
t_refuse_nogit() {
local w="$tmp/ws/wrap/wrapper"; mkdir -p "$w/alpha" "$w/beta" "$w/docs"
git -C "$w/alpha" init -q -b main; git -C "$w/beta" init -q -b main; echo x >"$w/docs/a.txt"; echo y >"$w/notes.txt"
amk wrapa committed; jq --arg t "$w" '.target = $t' "$A" >"$tmp/in/wrap.json"
ls -A "$w" >"$tmp/b/wrap.list"
sc wrap --answers "$tmp/in/wrap.json" --yes
check "6: a folder that is not a git repository" "$EXIT_USAGE" "$rc"
contains "6: it names the repository alpha" alpha "$out"
contains "6: it names the repository beta" beta "$out"
lacks "6: it does not call docs a repository" docs "$out"
is "6: the folder is as it was (no git init, no files)" "$(cat "$tmp/b/wrap.list")" "$(ls -A "$w")"
[ ! -e "$w/.git" ] || { echo "  6: adapt mode ran git init in the wrapper folder"; fails=$((fails+1)); }
is "6: nothing was made in the parent" "wrapper" "$(ls -A "$tmp/ws/wrap")"
# a folder of files with no repository anywhere below it
local p="$tmp/ws/plain/proj"; mkdir -p "$p/src"; echo x >"$p/src/a.txt"
amk plaina committed; jq --arg t "$p" '.target = $t' "$A" >"$tmp/in/plain.json"
sc plain --answers "$tmp/in/plain.json" --yes
check "6: a folder with files and no repository" "$EXIT_USAGE" "$rc"
[ ! -e "$p/.git" ] || { echo "  6: adapt mode ran git init in a plain folder"; fails=$((fails+1)); }
is "6: the plain folder is as it was" "src" "$(ls -A "$p")"
}
t_refuse_dirty() {
amk drt committed; local c=drt
echo "changed" >>"$P/src/app.sh"; echo "new" >"$P/untracked-file.txt"
sums "$P" >"$tmp/b/$c.sums"; refs_now "$P" >"$tmp/b/$c.refs"
sc $c --answers "$A" --yes
check "6: uncommitted changes, committed layout" "$EXIT_USAGE" "$rc"
contains "6: the changed file is named" src/app.sh "$out"
contains "6: the untracked file is named" untracked-file.txt "$out"
sums "$P" >"$tmp/b/$c.after"
is "6: nothing changed" "$(cat "$tmp/b/$c.sums")" "$(cat "$tmp/b/$c.after")"
is "6: no branch was made" "$(cat "$tmp/b/$c.refs")" "$(refs_now "$P")"
[ ! -e "$P/private" ] || { echo "  6: a private/ folder was made before the refusal"; fails=$((fails+1)); }
}
t_nocommits() {
amk nco committed nocommits; local c=nco
sc $c --answers "$A" --yes
check "no commits, committed layout" "$EXIT_USAGE" "$rc"
contains "no commits: it says to make a first commit" "make a first commit" "$out"
is "no commits: nothing was written" "notes.txt" "$(cd "$P" && find . -mindepth 1 -maxdepth 1 -not -name .git | sed 's|^\./||' | LC_ALL=C sort | tr '\n' ' ' | sed 's/ $//')"
amk ncp private nocommits; local p=ncp
sc $p --answers "$A" --yes
check "no commits, private layout" 0 "$rc"
no_ "no commits: no commit is made" git -C "$P" rev-parse -q --verify HEAD
yes_ "no commits: private/agent-kit.json exists" test -f "$P/private/agent-kit.json"
is "no commits: the file that was there is as it was" "my notes" "$(cat "$P/notes.txt")"
is "no commits: git status shows only the file that was there" "?? notes.txt" "$(git -C "$P" status --porcelain 2>&1)"
}
# a private layout works on a dirty tree: it commits nothing
t_private_dirty() {
amk pdr private; local c=pdr
echo "changed" >>"$P/src/app.sh"; echo "new" >"$P/untracked-file.txt"
sc $c --answers "$A" --yes
check "6: uncommitted changes, private layout" 0 "$rc"
is "6: git status shows the same two files" " M src/app.sh
?? untracked-file.txt" "$(git -C "$P" status --porcelain 2>&1)"
}

# =============================================================================================================================
# the answers file of adapt mode
# =============================================================================================================================
# arefuse N LABEL FILTER WORD [LAYOUT]: exit 2, WORD is named, the repository is as it was
arefuse() {
  local c="ar$1" lay="${5:-committed}"
  amk "$c" "$lay" std "$3"
  refs_now "$P" >"$tmp/b/$c.refs"
  sc "$c" --answers "$A" --yes
  check "$2" "$EXIT_USAGE" "$rc"; contains "$2: names $4" "$4" "$out"
  is "$2: no branch was made" "$(cat "$tmp/b/$c.refs")" "$(refs_now "$P")"
  [ ! -e "$P/private" ] && [ ! -e "$P/agent-kit.json" ] || { echo "  $2: files were written before the refusal"; fails=$((fails+1)); }
}
t_adapt_missing() {
local f n=0
for f in name target layout code_host dev_branch prod_branch dev_deploy prod_deploy check test_paths runtime_paths preview preview_stop \
  smoke smoke_prod e2e tracker writes moments sizes mutation lookups; do
  n=$((n+1)); arefuse "m$n" "adapt: no $f" "del(.$f)" "$f"
done
}
t_adapt_forbidden() {
local f n=0
for f in generator platform package_manager test_file; do
  n=$((n+1)); arefuse "f$n" "adapt: the new-mode field $f" ".$f = \"x\"" "$f"
done
}
t_adapt_values() {
arefuse v1 "adapt: layout both" '.layout = "both"' layout
arefuse v2 "adapt: writes sometimes" '.writes = "sometimes"' writes
arefuse v3 "adapt: mode bogus" '.mode = "bogus"' mode
arefuse v4 "adapt: code_host svn" '.code_host = "svn"' code_host
arefuse v5 "adapt: tracker bogus" '.tracker = "bogus"' tracker
arefuse v6 "adapt: test_paths is text" '.test_paths = "test/**"' test_paths
arefuse v7 "adapt: runtime_paths is a number" ".runtime_paths = $BAD_NUMBER" runtime_paths
arefuse v8 "adapt: moments is a list" '.moments = []' moments
arefuse v9 "adapt: sizes is a list" '.sizes = ["XS"]' sizes
arefuse v10 "adapt: lookups is text" '.lookups = "none"' lookups
arefuse v11 "adapt: mutation maybe" '.mutation = "maybe"' mutation
arefuse v12 "adapt: tracker agent: with no name" '.tracker = "agent:"' tracker
arefuse v13 "adapt: layout bogus, private" '.layout = "x"' layout private
}
# a moment key missing from the answers is refused, and so is a moment that is not text or null (8)
t_adapt_moments() {
local m n=0
for m in planning-started spec-approved build-started build-finished landed release-checked released sent-back; do
  n=$((n+1)); arefuse "mm$n" "adapt: moments without $m" "del(.moments[\"$m\"])" "$m"
done
arefuse mn1 "adapt: a moment that is a number" ".moments[\"landed\"] = $BAD_NUMBER" landed
arefuse mn2 "adapt: a moment that is a list" '.moments["released"] = ["x"]' released
}
t_adapt_mutation_refusals() {
local k n=0
for k in tool reader test install; do
  n=$((n+1)); arefuse "mu$n" "adapt: on without mutation_$k" "$MUT | del(.mutation_$k)" "mutation_$k"
  n=$((n+1)); arefuse "mu$n" "adapt: ready without mutation_$k" "$MUT | .mutation = \"ready\" | del(.mutation_$k)" "mutation_$k"
done
arefuse mu20 "adapt: an unsupported reader" "$MUT | .mutation_reader = \"pytest\"" mutation_reader
arefuse mu21 "adapt: on without a yes to the install" "$MUT | del(.mutation_install_ok)" mutation_install_ok
arefuse mu22 "adapt: ready with a no to the install" "$MUT | .mutation = \"ready\" | .mutation_install_ok = \"no\"" mutation_install_ok
}
# mode defaults to new: an answers file of adapt fields without "mode" is a new-mode file, and refused as one
t_adapt_nomode() {
amk nmd committed std 'del(.mode)'; local c=nmd
sc $c --answers "$A" --yes
check "adapt fields with no mode are read as new mode" "$EXIT_USAGE" "$rc"
no_ "no kit-setup branch" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
}

# =============================================================================================================================
# Trackers: an agent: tracker gets agent: lines, no script
# =============================================================================================================================
t_agent_tracker() {
amk agt committed std '.tracker = "agent:Linear" | .tracker_mcp_server = "none" | .moments["planning-started"] = "agent: use the Linear tools to move item <N> to Planning"
  | .moments["build-started"] = "agent: use the Linear tools to move item <N> to In Progress"
  | .moments["build-finished"] = "owner: move <N> to \"In Review\"" | .moments["released"] = "agent: use the Linear tools to move item <N> to Done"
  | .moments["sent-back"] = null'; local c=agt
sc $c --answers "$A" --yes
check "agent tracker: adapt mode" 0 "$rc"
ktree $c; k="$tmp/k/$c/agent-kit.json"
for key in show size create_slice new file_bug; do
  v="$(jq -r --arg k "$key" '.tracker[$k]' "$k" 2>&1)"
  case "$v" in 'agent: '*) ;; *) echo "  agent tracker: tracker.$key is not an agent: value: $v"; fails=$((fails+1)) ;; esac
  contains "agent tracker: tracker.$key names the tracker" Linear "$v"
done
is "agent tracker: tracker.mcp_server" none "$(jq -r .tracker.mcp_server "$k" 2>&1)"
is "agent tracker: tracker.name" Linear "$(jq -r .tracker.name "$k" 2>&1)"
is "agent tracker: moments are the answers'" "$(jq -S -c .moments "$A")" "$(jq -S -c .tracker.moments "$k" 2>&1)"
for key in set_status release_items; do is "agent tracker: no tracker.$key" false "$(jq --arg k "$key" '.tracker | has($k)' "$k" 2>&1)"; done
[ ! -e "$tmp/k/$c/scripts/tracker.sh" ] || { echo "  agent tracker: scripts/tracker.sh was copied"; fails=$((fails+1)); }
contains "agent tracker: the section names the tracker" Linear "$(marked "$tmp/k/$c/AGENTS.md")"
}
t_github_tracker() {
amk ght committed std '.tracker = "github" | .code_host = "github"'; local c=ght
sc $c --answers "$A" --yes
check "github tracker: adapt mode" 0 "$rc"
ktree $c
yes_ "github tracker: scripts/tracker.sh is the GitHub adapter" cmp -s "$tmp/k/$c/scripts/tracker.sh" "$tpl/trackers/github.sh"
yes_ "github tracker: scripts/code-host.sh is the GitHub adapter" cmp -s "$tmp/k/$c/scripts/code-host.sh" "$tpl/code-hosts/github.sh"
is "github tracker: tracker.name" "GitHub issues" "$(jq -r .tracker.name "$tmp/k/$c/agent-kit.json" 2>&1)"
}

# =============================================================================================================================
# Mutation testing in adapt mode: the same step, mutation-tool
# =============================================================================================================================
installs() { cnt "$tmp/log/$1.fix" mutation-install; }
t_mutation_on() {
amk mon committed std "$MUT"; local c=mon
sc $c --answers "$A" --yes
check "mutation on: adapt mode" 0 "$rc"
is "mutation on: the install ran once" 1 "$(installs $c)"
ktree $c
yes_ "mutation on: what the install wrote is in the kit-setup commit" test -f "$tmp/k/$c/mutation-tool.lock"
is "mutation on: still one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
is "mutation on: agent-kit.json holds the object" "$(mutation_want "$A")" "$(jq -S -c .mutation "$tmp/k/$c/agent-kit.json" 2>&1)"
yes_ "mutation on: mutation-tool is recorded" jq -e '.steps | index("mutation-tool") != null' "$P/private/scaffold-state.json"
sc $c --answers "$A" --yes
check "mutation on: a rerun" 0 "$rc"
is "mutation on: the rerun does not install again" 1 "$(installs $c)"
git -C "$P" checkout -q kit-setup 2>/dev/null
project_checks_pass "9: every kit project check passes with the mutation object" "$P"
}
t_mutation_ready() {
amk mrd committed std "$MUT | .mutation = \"ready\""; local c=mrd
sc $c --answers "$A" --yes
check "mutation ready: adapt mode" 0 "$rc"
is "mutation ready: the install ran once" 1 "$(installs $c)"
ktree $c
is "mutation ready: agent-kit.json holds the object with enabled false" "$(mutation_want "$A")" "$(jq -S -c .mutation "$tmp/k/$c/agent-kit.json" 2>&1)"
}
t_mutation_off() {
amk mof committed std "$MUT | .mutation = \"off\" | .mutation_tool = \"\" | .mutation_reader = \"pytest\""; local c=mof
sc $c --answers "$A" --yes
check "mutation off: adapt mode" 0 "$rc"
is "mutation off: nothing was installed" 0 "$(installs $c)"
ktree $c
is "mutation off: agent-kit.json says false" false "$(jq -c .mutation "$tmp/k/$c/agent-kit.json" 2>&1)"
}
t_mutation_fail() {
amk mfl committed std "$MUT | .mutation_install = \"sh \\(\$fix)/mutation-install.sh \\(\$tmp)/mfl.marker\""; local c=mfl
main0="$(git -C "$P" rev-parse main)"
sc $c --answers "$A" --yes
check "mutation install fails: adapt mode is exit 1" 1 "$rc"
is "mutation install fails: main is where it was" "$main0" "$(git -C "$P" rev-parse main 2>&1)"
is "mutation install fails: no commit on kit-setup" 0 "$(git -C "$P" rev-list --count main..kit-setup 2>/dev/null || echo 0)"
sc $c --answers "$A" --yes
check "mutation install fails: the rerun" 0 "$rc"
is "mutation install fails: it ran twice in all" "$WANT_INSTALLS" "$(installs $c)"
is "mutation install fails: one commit on kit-setup after the rerun" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
yes_ "mutation install fails: agent-kit.json is on kit-setup" git -C "$P" cat-file -e kit-setup:agent-kit.json
}

# =============================================================================================================================
# Round 2 of the review: a failed run and its rerun never touch what the owner made.
# =============================================================================================================================
# owner_work P: an edit to a tracked file and a new untracked file, as the owner makes them between two runs
owner_work() { printf 'owner edit\n' >>"$1/src/app.sh"; printf 'owner untracked\n' >"$1/owner-new.txt"; }
# owner_kept LABEL P APPSUM NEWSUM: both files are there, byte for byte as the owner left them
owner_kept() {
  is "$1: the owner's edit to a tracked file is as left" "$3" "$(shasum <"$2/src/app.sh" 2>&1)"
  is "$1: the owner's untracked file is as left" "$4" "$(shasum <"$2/owner-new.txt" 2>&1)"
}
# The install string that always fails, and the one that kills the script (its parent) the first time and fails after that.
INST_FAIL='echo mutation-install >>"$FIXTURE_LOG"; echo "mutation install: no network" >&2; exit 1'
inst_kill() { echo "if [ -f '$1' ]; then echo mutation-install >>\"\$FIXTURE_LOG\"; echo 'mutation install: no network' >&2; exit 1; else touch '$1'; echo partial >mutation-tool.lock; kill -9 \$PPID; fi"; }

# R5: the install fails and the script stops on kit-setup. The owner then works there and reruns, the install failing again.
# A rerun holds a state file and the tree is not as the script left it: it refuses.
t_rollback_rerun_fails() {
INST="$INST_FAIL" amk rrf committed std "$MUT | .mutation_install = \$ENV.INST"; local c=rrf a n
sc $c --answers "$A" --yes
check "R5: the first run fails" 1 "$rc"
is "R5: the stop stays on kit-setup" kit-setup "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
owner_work "$P"
a="$(shasum <"$P/src/app.sh")"; n="$(shasum <"$P/owner-new.txt")"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "R5: the rerun refuses" "$EXIT_USAGE" "$rc"
contains "R5: the message names the uncommitted changes" "uncommitted" "$out"
contains "R5: the message names the owner's tracked file" "src/app.sh" "$out"
contains "R5: the message names the owner's untracked file" "owner-new.txt" "$out"
owner_kept "R5" "$P" "$a" "$n"
snap "$P" "$tmp/b/$c.snap2"
yes_ "R5: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
is "R5: the install did not run again" 1 "$(installs $c)"
is "R5: nothing is committed" 0 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
}
# The same, the install passing on the rerun: the owner's work must not go into the kit's commit or be wiped either.
t_rollback_rerun_passes() {
amk rrp committed std "$MUT | .mutation_install = \"sh \\(\$fix)/mutation-install.sh \\(\$tmp)/rrp.marker\""; local c=rrp a n
sc $c --answers "$A" --yes
check "R5: the first run fails" 1 "$rc"
owner_work "$P"
a="$(shasum <"$P/src/app.sh")"; n="$(shasum <"$P/owner-new.txt")"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "R5: the rerun refuses although the install would pass" "$EXIT_USAGE" "$rc"
contains "R5: the message names the uncommitted changes" "uncommitted" "$out"
owner_kept "R5 (install passes)" "$P" "$a" "$n"
snap "$P" "$tmp/b/$c.snap2"
yes_ "R5: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
is "R5: the install did not run again" 1 "$(installs $c)"
is "R5: nothing is committed" 0 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
# the owner takes the work out again: the same command picks up where it stopped
git -C "$P" checkout -q -- src/app.sh; mv "$P/owner-new.txt" "$tmp/b/$c.owner-new"
sc $c --answers "$A" --yes
check "R5: without the owner's changes the rerun goes through" 0 "$rc"
is "R5: one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
}

# R2: the run is killed during the install (state records the branch, HEAD is on kit-setup, the kit's files are not committed).
# The owner commits on kit-setup, edits a file and adds one; the rerun's install fails. Nothing of theirs may go.
t_rollback_killed_owner_commit() {
local c=rkc inst; inst="$(inst_kill "$tmp/$c.marker")"
INST="$inst" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"; local a n oc
sc $c --answers "$A" --yes
isnt "R2: the first run was killed in the install" 0 "$rc"
is "R2: the state records the branch" kit-setup "$(jq -r '.branch // ""' "$P/private/scaffold-state.json" 2>&1)"
is "R2: HEAD is on kit-setup" kit-setup "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
printf 'owner work\n' >"$P/src/owner.sh"; git -C "$P" add src/owner.sh; git -C "$P" commit -q -m "owner commit on kit-setup"
oc="$(git -C "$P" rev-parse HEAD)"
owner_work "$P"
a="$(shasum <"$P/src/app.sh")"; n="$(shasum <"$P/owner-new.txt")"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "R2: the rerun refuses to roll back" "$EXIT_USAGE" "$rc"
contains "R2: the message names the branch" "kit-setup" "$out"
lacks "R2: the script does not claim it removed the branch" "removed the branch" "$out"
owner_kept "R2" "$P" "$a" "$n"
is "R2: kit-setup still holds the owner's commit" "$oc" "$(git -C "$P" rev-parse kit-setup 2>&1)"
is "R2: HEAD is where the owner left it" "$oc" "$(git -C "$P" rev-parse HEAD 2>&1)"
is "R2: the owner's committed file is there" "owner work" "$(cat "$P/src/owner.sh" 2>&1)"
snap "$P" "$tmp/b/$c.snap2"
yes_ "R2: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
}

# R3: the same killed state, but the owner went back to main (the kit's files set aside) and edited a file there.
t_rollback_killed_on_main() {
local c=rkm inst; inst="$(inst_kill "$tmp/$c.marker")"
INST="$inst" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"; local a n
sc $c --answers "$A" --yes
isnt "R3: the first run was killed in the install" 0 "$rc"
git -C "$P" stash -q -u; git -C "$P" checkout -q main
owner_work "$P"
a="$(shasum <"$P/src/app.sh")"; n="$(shasum <"$P/owner-new.txt")"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "R3: the rerun stops" "$EXIT_USAGE" "$rc"
[ -n "$out" ] || { echo "  R3: the script stopped without a message"; fails=$((fails+1)); }
lacks "R3: the script does not claim it put the project back" "put the project back" "$out"
owner_kept "R3" "$P" "$a" "$n"
is "R3: HEAD is on main" main "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
snap "$P" "$tmp/b/$c.snap2"
yes_ "R3: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
}

# =============================================================================================================================
# A stop undoes nothing: no restore, no delete, no reset, no checkout. A rerun that finds the files changed refuses, names
# them and leaves the owner's lines as they are.
# =============================================================================================================================
# left_alone LABEL TEXT: the message says the owner's files were left as they were
left_alone() {
  grep -Eqi 'left alone|left as (it|they|you)|untouched|not touched' <<<"$2" || { echo "  $1: the message does not say the owner's files were left alone"; fails=$((fails+1)); }
}
# has_line LABEL FILE LINE: the file still has the owner's line
has_line() { grep -qxF -- "$3" "$2" 2>/dev/null || { echo "  $1: the owner's line '$3' is gone from $2"; fails=$((fails+1)); }; }

# V7b: the run is killed inside the kit-files step (before the step is recorded), so the script has recorded nothing it wrote.
# The owner edits AGENTS.md and .gitignore, which the script had touched; the rerun's install fails. Both lines must survive.
t_rollback_killed_in_kit_files() {
local c=rkf; INST="$INST_FAIL" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"
XE=(PATH="$shim:$PATH" KILLFLAG="$tmp/$c.kill")
sc $c --answers "$A" --yes
XE=()
isnt "V7b: the first run was killed in the kit-files step" 0 "$rc"
no_ "V7b: the state does not record kit-files" jq -e '.steps | index("kit-files") != null' "$P/private/scaffold-state.json"
is "V7b: the state records the branch" kit-setup "$(jq -r '.branch // ""' "$P/private/scaffold-state.json" 2>&1)"
printf 'OWNER LINE\n' >>"$P/AGENTS.md"; printf 'owner-key-note\n' >>"$P/.gitignore"
sc $c --answers "$A" --yes
isnt "V7b: the rerun does not succeed" 0 "$rc"
has_line "V7b" "$P/AGENTS.md" "OWNER LINE"
has_line "V7b" "$P/.gitignore" "owner-key-note"
contains "V7b: the message names AGENTS.md" "AGENTS.md" "$out"
contains "V7b: the message names .gitignore" ".gitignore" "$out"
left_alone "V7b" "$out"
}

# V8: the owner edits a tracked file and adds a file while the install runs, and the install fails. Both survive byte for
# byte and are not listed as the script's; nothing is undone, and a rerun refuses and names them.
t_rollback_owner_edits_during_install() {
local c=roi path; INST="touch '$tmp/$c.started'; sleep 3; echo 'mutation install: no network' >&2; exit 1" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"
( i=0; while [ ! -f "$tmp/$c.started" ] && [ "$i" -lt "$START_WAIT_POLLS" ]; do sleep "$START_POLL_SECONDS"; i=$((i+1)); done
  printf 'EDIT DURING INSTALL\n' >>"$P/src/app.sh"; printf 'note\n' >"$P/notes.txt" ) &
local bg=$!
sc $c --answers "$A" --yes
wait "$bg"
check "V8: the install fails, so does the run" 1 "$rc"
is "V8: src/app.sh is as the owner left it" "$(printf 'echo hello\nEDIT DURING INSTALL\n' | shasum)" "$(shasum <"$P/src/app.sh" 2>&1)"
is "V8: notes.txt is as the owner left it" "$(printf 'note\n' | shasum)" "$(shasum <"$P/notes.txt" 2>&1)"
for path in 'src/app\.sh' 'notes\.txt'; do
  no_ "V8: $path is listed as the script's" grep -qE "^[[:space:]]*([-*][[:space:]]+)?${path}[[:space:]]*\$" <<<"$out"
done
is "V8: HEAD stays on kit-setup" kit-setup "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
[ -f "$P/agent-kit.json" ] || { echo "  V8: the kit's agent-kit.json is gone"; fails=$((fails+1)); }
no_ "V8: the state file does not record mutation-tool" jq -e '.steps | index("mutation-tool") != null' "$P/private/scaffold-state.json"
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A" --yes
check "V8: the rerun refuses" "$EXIT_USAGE" "$rc"
contains "V8: the rerun names src/app.sh" "src/app.sh" "$out"
contains "V8: the rerun names notes.txt" "notes.txt" "$out"
snap "$P" "$tmp/b/$c.snap2"
yes_ "V8: the rerun changed nothing (refs, HEAD, status, files)" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
}

# V9: killed during the install; the owner adds a file under .worktrees/, which only the kit's new .gitignore line hides.
# The rerun's install fails. The owner's file must survive.
t_rollback_ignored_owner_file() {
local c=rig inst
# the install leaves no partial file, so the tree is as the script recorded it and the rerun goes on to the install
inst="if [ -f '$tmp/$c.marker' ]; then echo 'mutation install: no network' >&2; exit 1; else touch '$tmp/$c.marker'; kill -9 \$PPID; fi"
INST="$inst" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"
sc $c --answers "$A" --yes
isnt "V9: the first run was killed in the install" 0 "$rc"
yes_ "V9: the state records kit-files" jq -e '.steps | index("kit-files") != null' "$P/private/scaffold-state.json"
mkdir -p "$P/.worktrees/plan"; printf 'owner plan\n' >"$P/.worktrees/plan/notes.md"
sc $c --answers "$A" --yes
isnt "V9: the rerun does not succeed (the install fails)" 0 "$rc"
is "V9: .worktrees/plan/notes.md is as the owner left it" "$(printf 'owner plan\n' | shasum)" "$(shasum <"$P/.worktrees/plan/notes.md" 2>&1)"
}

# V3: a submodule with ignore=all hides the owner's edits inside it from git status, and submodule.recurse makes a reset reach
# into it. The install fails; the owner's edit and new file inside sub/ stay.
t_rollback_submodule() {
local c=rsm sub; INST="$INST_FAIL" amk $c committed std "$MUT | .mutation_install = \$ENV.INST"
sub="$tmp/ws/$c/sublib"; mkdir -p "$sub"; git -C "$sub" init -q -b main; printf 's\n' >"$sub/s.txt"; git -C "$sub" add -A; git -C "$sub" commit -q -m s
git -C "$P" -c protocol.file.allow=always submodule add -q "$sub" sub >/dev/null 2>&1
git -C "$P" config -f .gitmodules submodule.sub.ignore all
git -C "$P" add -A; git -C "$P" commit -q -m "add a submodule"
git -C "$P" config submodule.recurse true
printf 'OWNER-SUB-WIP\n' >>"$P/sub/s.txt"; printf 'newsub\n' >"$P/sub/n.txt"
yes_ "V3: the fixture has the submodule" test -f "$P/sub/s.txt"
sc $c --answers "$A" --yes
isnt "V3: the install fails, so does the run" 0 "$rc"
is "V3: the owner's edit inside sub/ is as left" "$(printf 's\nOWNER-SUB-WIP\n' | shasum)" "$(shasum <"$P/sub/s.txt" 2>&1)"
is "V3: the owner's new file inside sub/ is as left" "$(printf 'newsub\n' | shasum)" "$(shasum <"$P/sub/n.txt" 2>&1)"
}

# V5b: killed right after the script's own git commit. The branch kit-setup is exactly one commit above its base, with the
# script's commit. A rerun accepts that and finishes like an uninterrupted run; it does not call those commits foreign.
t_resume_after_own_commit() {
local c=rac main0; amk $c committed
main0="$(git -C "$P" rev-parse main)"
XE=(PATH="$shim:$PATH" GITFLAG="$tmp/$c.git")
sc $c --answers "$A" --yes
XE=()
isnt "V5b: the first run was killed right after its commit" 0 "$rc"
is "V5b: the commit was made" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
no_ "V5b: the state does not record commit" jq -e '.steps | index("commit") != null' "$P/private/scaffold-state.json"
sc $c --answers "$A" --yes
check "V5b: the rerun finishes" 0 "$rc"
lacks "V5b: the rerun does not call the commit foreign" "did not make" "$out"
is "V5b: still one commit on kit-setup" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>&1)"
is "V5b: kit-setup is cut from where main is" "$main0" "$(git -C "$P" rev-parse kit-setup~1 2>&1)"
is "V5b: main is where it was" "$main0" "$(git -C "$P" rev-parse main 2>&1)"
yes_ "V5b: agent-kit.json is on kit-setup" git -C "$P" cat-file -e kit-setup:agent-kit.json
is "V5b: HEAD is on the original branch" main "$(git -C "$P" symbolic-ref --short HEAD 2>&1)"
is "V5b: git status --porcelain is empty" "" "$(git -C "$P" status --porcelain 2>&1)"
yes_ "V5b: the state records commit" jq -e '.steps | index("commit") != null' "$P/private/scaffold-state.json"
}

# Note 3: the private layout writes private/scripts/ for scripts/ anywhere a kit command names it, after an optional interpreter
# word. owner: and agent: values are prose for people and the agent; they stay as written.
t_private_moment_paths() {
amk pmp private std '.moments = {
  "planning-started": "sh scripts/tracker.sh move <N> planning", "spec-approved": null,
  "build-started": "scripts/tracker.sh move <N> in-progress",
  "build-finished": "bash scripts/tracker.sh move <N> review", "landed": "owner: run scripts/tracker.sh move <N> by hand",
  "release-checked": "agent: run scripts/tracker.sh move <N> ready", "released": "bash scripts/tracker.sh move <N> done --close",
  "sent-back": null}'; local c=pmp k
sc $c --answers "$A" --yes
check "note 3: private layout, interpreter words before the path" 0 "$rc"
k="$P/private/agent-kit.json"
is "note 3: bash scripts/ is rewritten" "bash private/scripts/tracker.sh move <N> review" "$(jq -r '.tracker.moments["build-finished"]' "$k" 2>&1)"
is "note 3: sh scripts/ is rewritten" "sh private/scripts/tracker.sh move <N> planning" "$(jq -r '.tracker.moments["planning-started"]' "$k" 2>&1)"
is "note 3: a flag after the path stays" "bash private/scripts/tracker.sh move <N> done --close" "$(jq -r '.tracker.moments.released' "$k" 2>&1)"
is "note 3: a bare scripts/ path is rewritten" "private/scripts/tracker.sh move <N> in-progress" "$(jq -r '.tracker.moments["build-started"]' "$k" 2>&1)"
is "note 3: an owner: value is left as it is" "owner: run scripts/tracker.sh move <N> by hand" "$(jq -r '.tracker.moments.landed' "$k" 2>&1)"
is "note 3: an agent: value is left as it is" "agent: run scripts/tracker.sh move <N> ready" "$(jq -r '.tracker.moments["release-checked"]' "$k" 2>&1)"
yes_ "note 3: the script the rewritten commands name exists" test -x "$P/private/scripts/tracker.sh"
}

# =============================================================================================================================
# The plan, and its order
# =============================================================================================================================
t_plan() {
amk pln committed std "$MUT"; local c=pln
snap "$P" "$tmp/b/$c.snap1"; ls -A "$tmp/ws/$c" >"$tmp/b/$c.parent"
sc $c --answers "$A"
check "plan: no action flag" 0 "$rc"
plan="$out"
snap "$P" "$tmp/b/$c.snap2"
yes_ "plan: nothing was changed" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
[ ! -e "$P/private" ] || { echo "  plan: a private/ folder was made"; fails=$((fails+1)); }
is "plan: the parent folder is as it was" "$(cat "$tmp/b/$c.parent")" "$(ls -A "$tmp/ws/$c")"
is "plan: the install did not run" 0 "$(installs $c)"
for w in kit-setup agent-kit.json scripts/ "Task tracking" mutation-install.sh; do contains "plan: names $w" "$w" "$plan"; done
n_mut="$(grep -nF 'mutation-install.sh' <<<"$plan" | head -1 | cut -d: -f1)"
n_commit="$(grep -n 'commit' <<<"$plan" | grep 'kit-setup' | tail -1 | cut -d: -f1)"
{ [ -n "$n_mut" ] && [ -n "$n_commit" ]; } || { echo "  plan: no line for the mutation install ($n_mut) or no line with both 'commit' and 'kit-setup' ($n_commit)"; fails=$((fails+1)); }
plan_order="$(printf '%s mutation-tool\n%s commit\n' "${n_mut:-0}" "${n_commit:-0}" | sort -n | awk '{print $2}' | tr '\n' ' ')"
sc $c --answers "$A" --yes
check "plan: the run" 0 "$rc"
run_order="$(jq -r '.steps[] | select(. == "mutation-tool" or . == "commit")' "$P/private/scaffold-state.json" 2>&1 | tr '\n' ' ')"
is "plan: the plan lists the steps in the order they ran" "$run_order" "$plan_order"
}
t_plan_private() {
amk plp private; local c=plp
snap "$P" "$tmp/b/$c.snap1"
sc $c --answers "$A"
check "plan, private layout: no action flag" 0 "$rc"
snap "$P" "$tmp/b/$c.snap2"
yes_ "plan, private layout: nothing was changed" cmp -s "$tmp/b/$c.snap1" "$tmp/b/$c.snap2"
[ ! -e "$P/private" ] || { echo "  plan, private layout: a private/ folder was made"; fails=$((fails+1)); }
contains "plan, private layout: names private/" "private/" "$out"
contains "plan, private layout: names CLAUDE.local.md" "CLAUDE.local.md" "$out"
}

# =============================================================================================================================
# The hand-over
# =============================================================================================================================
t_handover() {
amk hov committed std ".smoke = \"$tpl_smoke\""; local c=hov
sc $c --answers "$A" --yes
check "hand-over: a key still at the template's placeholder" 0 "$rc"
line="$(grep -i 'not set' <<<"$out")"
grep -qw smoke <<<"$line" || { echo "  hand-over: no line with 'not set' and smoke: $line"; fails=$((fails+1)); }
! grep -qw smoke_prod <<<"$line" || { echo "  hand-over: smoke_prod, which is set, is listed as not set"; fails=$((fails+1)); }
! grep -qw e2e <<<"$line" || { echo "  hand-over: e2e, which is set, is listed as not set"; fails=$((fails+1)); }
amk hv2 committed; c=hv2
sc $c --answers "$A" --yes
check "hand-over: every key set" 0 "$rc"
lacks "hand-over: nothing is listed as not set" "not set" "$out"
}
t_doctor_lines() {
amk dlf committed; local c=dlf
XE=(STUB_DOCTOR_FAIL=1); sc $c --answers "$A" --yes; XE=()
contains "doctor: a line that is not ok is shown" "FAIL stub: a made-up failure line" "$out"
}

# =============================================================================================================================
# The real doctor on the result, once on the committed layout as the script left it and once with a setting broken. The private
# layout and the mutation object are covered by kit/bin/checks/project-checks, which doctor --project runs, in the cases above.
# =============================================================================================================================
kit_checkout="$(cd "$src" && pwd -P)"
# real_doctor DIR: the kit's own doctor on the project; sets out and rc. --staged comes last and names no file, so doctor leaves
# out every hook test. It would add the files this checkout's index deletes: the ceiling keeps git in kit/ from finding that index.
real_doctor() {
  out="$(cd "$tmp/cwd" && GIT_CEILING_DIRECTORIES="$kit_checkout" "$src/kit/bin/doctor" --project "$1" --staged 2>&1)"; rc=$?
}
# doctor_agrees LABEL DIR: the last real_doctor did the project's checks, with the result they give when run directly, and
# reported nothing else as failed
doctor_agrees() {
  local l="$1" direct direct_rc
  direct="$("$src/kit/bin/checks/project-checks" "$2" --all 2>&1)"; direct_rc=$?
  contains "$l: doctor names the project" "doctor: project $2" "$out"
  check "$l: doctor ends like the project checks" "$direct_rc" "$rc"
  is "$l: doctor fails the checks that fail when run directly, and nothing else" \
    "$(sed -n 's/^FAIL \([a-z0-9-]*\):.*/project check \1/p' <<<"$direct" | sort)" \
    "$(sed -n 's/^  FAIL //p' <<<"$out" | sed 's/^\(project check [a-z0-9-]*\):.*/\1/' | sort)"
  if [ "$direct_rc" -eq 0 ]; then
    contains "$l: doctor counts the checks that passed" "project checks: $(grep -c '^ok ' <<<"$direct") pass," "$out"
    lacks "$l: a check passed" "project checks: 0 pass" "$out"
    contains "$l: doctor ran to its end" "doctor: 0 failed," "$out"
  fi
}
t_real_doctor() {
amk rdc committed; local c=rdc
sc $c --answers "$A" --yes
check "9: adapt mode, committed layout" 0 "$rc"
git -C "$P" checkout -q kit-setup; check "9: the branch kit-setup is checked out" 0 $?
is "9: git in the project finds the project" "$P" "$(git -C "$P" rev-parse --show-toplevel 2>&1)"
no_ "9: under the ceiling git in kit/ finds no checkout" env GIT_CEILING_DIRECTORIES="$kit_checkout" git -C "$kit_checkout/kit" rev-parse --show-toplevel
real_doctor "$P"
check "9: the real doctor passes" 0 "$rc"
doctor_agrees "9, as set up" "$P"
hook_count="$(find "$src/kit/hooks" -mindepth 1 -maxdepth 1 -type d | wc -l | tr -d ' ')"
contains "9: no hook test ran" "hook tests left out: $hook_count of $hook_count" "$out"
jq 'del(.tracker.moments)' "$P/agent-kit.json" >"$tmp/b/$c.json"; cp "$tmp/b/$c.json" "$P/agent-kit.json"
real_doctor "$P"
isnt "9: a project without its moments fails the real doctor" 0 "$rc"
contains "9: doctor names the check that failed" "FAIL project check tracker-moments:" "$out"
doctor_agrees "9, moments gone" "$P"
}

# --- run the cases side by side, a few at a time (lib/cases.sh): each has its own folders and logs; a failure line starts with two spaces
names=""; pids=""
for f in $(compgen -A function | grep '^t_'); do
  case_slot
  ( t_fn="$f"; "$t_fn"; : >"$tmp/res/$t_fn.done" ) >"$tmp/res/$f" 2>&1 &
  pids="$pids $!"; names="$names $f"; case_pids="$case_pids $!"
done
for p in $pids; do wait "$p"; done
for f in $names; do
  n="$(grep -c '^  ' "$tmp/res/$f" || true)"
  if [ "$n" -gt 0 ]; then echo "  -- ${f#t_}:"; cat "$tmp/res/$f"; fails=$((fails + n)); fi
  [ -f "$tmp/res/$f.done" ] || { echo "  -- ${f#t_}: the case stopped before its end:"; tail -n "$TAIL_LINES" "$tmp/res/$f"; fails=$((fails + 1)); }
done

[ "$fails" -eq 0 ] || exit 1
exit 0
