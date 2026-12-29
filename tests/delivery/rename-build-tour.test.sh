#!/usr/bin/env bash
# check-ledger: this suite scans whole folders, so these globs make every file below them an input: kit/* kit/*/ bin/* tests/*/
# the rename: the second stage command is now `/build` and the tour command was renamed (a later change made it part of /playtest). Like the old names are
# not kept: no alias skill, no shim, no fallback reader. This suite checks that
#
# 1. no tracked file under kit/, bin/ or tests/ names an old command or artifact, outside the short ALLOW list, and no path does;
# 2. the skill folder, the overview files and the script are in place (kit/skills/build, kit/skills/playtest, kit/bin/gates/build-ended), and the old ones are gone;
# 3. the stage tools speak the new names: build-ended, next-step, the handoff's resume file build-progress.md;
# 4. the docs name the new commands (docs/stages.md, skill-aliases.md);
#
# The old names are built from pieces below, so that this file does not spell them and passes its own scan.
# reads: kit bin tests
source "$(dirname "$0")/../lib/lib.sh"
cd "$src" || exit 1
readonly EXIT_USAGE=2
readonly NO_SUCH_ITEM=99
readonly GATE_ITEM=12
readonly GATE_FIRST_SLICE="12.1"
readonly MAX_PATHS_SHOWN=12
readonly MAX_LINT_LINES_SHOWN=8
readonly ALIAS_FIELDS=2
readonly STAGE_BUILD_HEADING='## Stage 2: `/build <N>`'

OLD_STAGE="assem"; OLD_STAGE="${OLD_STAGE}ble"          # the old stage name
OLD_TOUR="show-me"; OLD_TOUR="${OLD_TOUR}-around"       # the old tour name

# --- the allow list: one place -------------------------------------------------------------------------------------------------------
#   kit/hooks/next-step/test.sh  one case per old name proves the hook treats it as no stage
ALLOW="
kit/hooks/next-step/test.sh
"
allowed() { local e; for e in $ALLOW; do [ "$1" = "$e" ] && return 0; done; return 1; }

# --- 1: no old command or artifact name outside the allow list -----------------------------------------------------------------------
# Command and file forms only: the verb "assemble" in a sentence ("assemble the changelog") is not a hit, and the vendored files stay
# out (kit/skills/*/scripts/vendor/**).
stage_cmd="(^|[^A-Za-z0-9_./-])/${OLD_STAGE}([^A-Za-z0-9_-]|\$)"
old_artifact="${OLD_STAGE}-ended|${OLD_STAGE}-progress|skills/${OLD_STAGE}([^A-Za-z0-9_-]|\$)|${OLD_TOUR}|## ${OLD_STAGE} done"
for pair in "stage command:$stage_cmd" "artifact name:$old_artifact"; do
  label="${pair%%:*}"; pat="${pair#*:}"
  bad=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    allowed "$f" || bad="$bad $f"
  done < <(git grep -I -l -E -e "$pat" -- kit bin tests ':(exclude,glob)kit/skills/*/scripts/vendor/**' | LC_ALL=C sort)
  [ -z "$bad" ] || { echo "  an old $label is still named outside the allow list in:"; printf '    %s\n' $bad; fails=$((fails+1)); }
done
# No path spells an old name either (a folder, a script, a test, a fixture).
paths="$(git ls-files kit bin tests | /usr/bin/grep -E -e "$OLD_STAGE|$OLD_TOUR" | /usr/bin/grep -v -E '^kit/skills/[^/]*/scripts/vendor/' || true)"
[ -z "$paths" ] || { echo "  a tracked path still carries an old name:"; sed 's/^/    /' <<<"$paths" | head -n "$MAX_PATHS_SHOWN"; fails=$((fails+1)); }
# The hook test names both old commands.
for old in "/$OLD_STAGE" "/$OLD_TOUR"; do
  /usr/bin/grep -qF -- "$old" kit/hooks/next-step/test.sh || { echo "  kit/hooks/next-step/test.sh has no case for the old command $old"; fails=$((fails+1)); }
done

# --- 2: the new folders and script exist, the old ones are gone: no alias skill, no shim -----------------------------------------------
for s in build playtest; do
  f="kit/skills/$s/SKILL.md"
  if [ ! -f "$f" ]; then echo "  $f does not exist"; fails=$((fails+1)); continue; fi
  [ "$(sed -n 's/^name: *//p' "$f" | head -n 1)" = "$s" ] || { echo "  $f: frontmatter name is not $s"; fails=$((fails+1)); }
done
[ -f kit/skills/build/SKILL.md ] && /usr/bin/grep -qE '^[[:space:]]*## build done:( |$)' kit/skills/build/SKILL.md || { echo "  kit/skills/build/SKILL.md: no stop-block heading '## build done:'"; fails=$((fails+1)); }
for p in scripts/overview.mjs scripts/serve.mjs scripts/render.mjs scripts/lib.mjs scripts/viewer/viewer.js references/overview.md references/config.md references/notes.md; do
  [ -f "kit/skills/playtest/$p" ] || { echo "  kit/skills/playtest/$p is missing (the overview's scripts and references live with /playtest)"; fails=$((fails+1)); }
done
[ -f kit/skills/playtest/scripts/vendor/beautiful-mermaid.mjs ] || { echo "  kit/skills/playtest/scripts/vendor/beautiful-mermaid.mjs is missing (the vendored file moves with the scripts)"; fails=$((fails+1)); }
[ ! -e kit/skills/tour ] || { echo "  kit/skills/tour still exists (the overview has no command of its own)"; fails=$((fails+1)); }
for old in "$OLD_STAGE" "$OLD_TOUR"; do
  [ ! -e "kit/skills/$old" ] || { echo "  kit/skills/$old still exists (no alias skill)"; fails=$((fails+1)); }
done
[ ! -e "kit/bin/${OLD_STAGE}-ended" ] || { echo "  kit/bin/${OLD_STAGE}-ended still exists (no shim)"; fails=$((fails+1)); }
[ -x kit/bin/gates/build-ended ] || { echo "  kit/bin/gates/build-ended is missing or not executable"; fails=$((fails+1)); }
[ "$(/usr/bin/grep -rlE "^<!-- agent-kit alias-of: (${OLD_STAGE}|${OLD_TOUR}) -->\$" kit | wc -l | tr -d ' ')" = 0 ] \
  || { echo "  a kit file still carries an alias marker for an old name"; fails=$((fails+1)); }
# the skill linter passes on both skills (doctor runs it per skill)
if command -v node >/dev/null 2>&1; then node_cmd="node"; elif command -v mise >/dev/null 2>&1; then node_cmd="mise exec -- node"; else node_cmd=""; fi
if [ -n "$node_cmd" ]; then
  for s in build playtest; do
    [ -d "kit/skills/$s" ] || continue
    lint="$($node_cmd kit/bin/checks/check-skill.mjs "kit/skills/$s" 2>&1)"; rc=$?
    [ "$rc" = 0 ] || { echo "  check-skill.mjs fails on kit/skills/$s:"; sed 's/^/    /' <<<"$lint" | head -n "$MAX_LINT_LINES_SHOWN"; fails=$((fails+1)); }
  done
fi

# --- 3: the tools speak the new names -------------------------------------------------------------------------------------------------
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
repo="$tmp/repo"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first

# build-ended: the usage line, the error prefix
out="$(cd "$repo" && "$src/kit/bin/gates/build-ended" 2>&1)"; rc=$?
check "build-ended with no argument: usage, exit 2" "$EXIT_USAGE" "$rc"; contains "build-ended usage names itself" "usage: build-ended N" "$out"
out="$(cd "$repo" && "$src/kit/bin/gates/build-ended" "$NO_SUCH_ITEM" 2>&1)"; rc=$?
check "build-ended 99: no folder is exit 2" "$EXIT_USAGE" "$rc"; contains "build-ended error names itself" "build-ended:" "$out"; lacks "build-ended error does not name the old script" "${OLD_STAGE}-ended" "$out"

# next-step: `build` is the second stage, and the old stage word is an unknown stage
out="$(cd "$repo" && "$src/kit/bin/gates/next-step" build "$NO_SUCH_ITEM" 2>&1)"; rc=$?
check "next-step build 99: an XS or S with no folder passes" 0 "$rc"
for st in "$OLD_STAGE" "/$OLD_STAGE"; do
  out="$(cd "$repo" && "$src/kit/bin/gates/next-step" "$st" "$NO_SUCH_ITEM" 2>&1)"; rc=$?
  check "next-step $st 99: unknown stage" "$EXIT_USAGE" "$rc"
  contains "next-step $st: says unknown stage" "unknown stage" "$out"
  contains "next-step $st: lists the stages with build" "(playtest, build, planning, release)" "$out"
  lacks "next-step $st: the list no longer names the old stage" ", ${OLD_STAGE}," "$out"
done
# next-step names the new command when it sends the owner back a stage
out="$(cd "$repo" && "$src/kit/bin/gates/next-step" playtest "$NO_SUCH_ITEM" 2>&1)"; rc=$?
check "next-step playtest 99: an item never built is refused" 1 "$rc"
contains "next-step playtest 99 sends the owner to /build" "/build $NO_SUCH_ITEM" "$out"; lacks "next-step playtest 99 does not name /$OLD_STAGE" "/$OLD_STAGE" "$out"

# The hook: it takes `/build` as a stage, calls build-ended, and keeps no old name in its code
hook=kit/hooks/next-step/run.sh
/usr/bin/grep -qE '\(planning\|build\|playtest\|release\)' "$hook" || { echo "  $hook: the stage regex does not list planning|build|playtest|release in that order"; fails=$((fails+1)); }
/usr/bin/grep -qF 'build-ended' "$hook" || { echo "  $hook does not call build-ended"; fails=$((fails+1)); }
/usr/bin/grep -qF -e "$OLD_STAGE" "$hook" && { echo "  $hook still names the old stage word"; fails=$((fails+1)); }
/usr/bin/grep -qF -e "$OLD_STAGE" kit/bin/gates/next-step && { echo "  kit/bin/gates/next-step still names the old stage word"; fails=$((fails+1)); }

# The resume file of an unfinished /build: build-progress.md counts, the old file name is not read.
g() { git -C "$repo" "$@"; }
g checkout -q -b feature/12-gate; echo two >>"$repo/f"; g commit -q -am second; g checkout -q main
feat="$repo/private/features"
fold() {   # fold PROGRESS-NAME: item 12 is fully reviewed, has no playtest-handoff.md, and has this resume file
  rm -rf "$feat/12-gate"; mkdir -p "$feat/12-gate/S1"
  echo brief >"$feat/12-gate/S1/brief.md"; printf '# Review\nVerdict: merge\n' >"$feat/12-gate/S1/review-1.md"
  printf 'Spec: approved\n\n## Build order\n\n- %s first\n' "$GATE_FIRST_SLICE" >"$feat/12-gate/planning-handoff.md"
  printf 'resume\n' >"$feat/12-gate/$1"
}
fold build-progress.md
out="$(cd "$repo" && "$src/kit/bin/gates/build-ended" "$GATE_ITEM" 2>&1)"; rc=$?
check "build-progress.md is a resume file: /build may end its turn" 0 "$rc"
fold "${OLD_STAGE}-progress.md"
out="$(cd "$repo" && "$src/kit/bin/gates/build-ended" "$GATE_ITEM" 2>&1)"; rc=$?
check "the old resume file name is not read: the missing handoff is reported" 1 "$rc"
contains "the report names the /build command" "/build 12 is not finished" "$out"
fold build-progress.md; rm -rf "$feat"

# --- 4: the docs name the new commands -----------------------------------------------------------------------------------------------
stages=kit/docs/stages.md
/usr/bin/grep -qxF -- "$STAGE_BUILD_HEADING" "$stages" || { echo "  $stages: no heading '$STAGE_BUILD_HEADING'"; fails=$((fails+1)); }
line3="$(sed -n 3p "$stages")"
for c in '`/planning`' '`/build`' '`/playtest`' '`/release`'; do contains "$stages line 3 names $c" "$c" "$line3"; done
case "$line3" in
  *'`/planning`'*'`/build`'*'`/playtest`'*'`/release`'*) ;;
  *) echo "  $stages line 3: the four stage commands are not in the order /planning, /build, /playtest, /release: $line3"; fails=$((fails+1)) ;;
esac
# skill-aliases.md: the example must not map a stage name to a real stage name or to any skill name. `build` is a real stage now, so
# the old example line (old stage name, then build) is wrong: install would refuse it (the second column is already a skill's name).
doc=kit/docs/skill-aliases.md
alias_lines="$(awk -F'\t' -v want="$ALIAS_FIELDS" '/^[[:space:]]*```/ { inb = !inb; next } inb && $0 !~ /^[[:space:]]*#/ && NF == want { gsub(/^[ \t]+/, "", $1); print $1 "\t" $2 }' "$doc")"
[ -n "$alias_lines" ] || { echo "  $doc: no example alias line (a tab-separated pair in the code block)"; fails=$((fails+1)); }
stage_names="planning build playtest release $OLD_STAGE"
while IFS="$(printf '\t')" read -r first second; do
  [ -n "$first" ] || continue
  for a in $stage_names; do for b in $stage_names; do
    [ "$first" = "$a" ] && [ "$second" = "$b" ] && { echo "  $doc: the example maps the stage name '$first' to the stage name '$second'"; fails=$((fails+1)); }
  done; done
  [ -d "kit/skills/$first" ] || { echo "  $doc: the example's first column '$first' is no kit skill"; fails=$((fails+1)); }
  [ ! -d "kit/skills/$second" ] || { echo "  $doc: the example's second column '$second' is already a kit skill's name"; fails=$((fails+1)); }
done <<<"$alias_lines"
/usr/bin/grep -qF '/build' "$doc" || { echo "  $doc: the list of stages a typed alias counts as does not name /build"; fails=$((fails+1)); }

exit "$fails"
