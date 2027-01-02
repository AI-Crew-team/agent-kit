# Shared set-up of the adapt-mode suites: the project maker, the stubs, the constants and the helpers. Sourced, not run.
# shellcheck shell=bash
# shellcheck disable=SC2034 # the suites read these
source "$(dirname "${BASH_SOURCE[0]}")/../lib/lib.sh"
source "$(dirname "${BASH_SOURCE[0]}")/../lib/cases.sh"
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
installs() { cnt "$tmp/log/$1.fix" mutation-install; }
