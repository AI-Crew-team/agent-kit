#!/usr/bin/env bash
# removing the old names (brief part 5). Part 4 renamed the stages `storyboard`, `implement` and `final-cut` to `planning`,
# `build` and `playtest` and kept the old names for one release: alias skills, script shims, an old-file-name fallback in the
# readers and the old names in the next-step lists. Part 5 removes all of it.
#
# 1. No kit text names an old stage command or an old artifact name, except in the files of ALLOW below (the shorter list).
# 2. The three alias folders and the three shims are gone; the three new skills and scripts stay.
# 3. No reader takes an old file name: lib.sh, the hook, next-step and the land.sh template do not spell one.
# 4. A handoff folder with only old file names is not found by the five gate scripts; the same folder with the new names is.
# 5. No kit text says "final cut" in any case, except in PROSE_ALLOW.
# 6. The one-release sentences are gone from the stage skills and stages.md.
# 7. The land-script check for projects stays.
# reads: kit
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2 ITEM=12 NO_SUCH_ITEM=99 HITS_SHOWN=4 LINT_LINES_SHOWN=8 BUILD_ORDER_FIRST=12.1 GATE_ARGS_SKIP=3 CUT_CHARS=110 HISTORY_ROW_FIELDS=3
cd "$src" || exit 1

# --- the allow list: one place -----------------------------------------------------------------------------------------------
# Paths relative to the repository root. An entry ending in `/` is a folder. Part 4 had fifteen entries; part 5 leaves two:
#   kit/project-checks/land-script-current.sh it must spell `final-cut-verdict` to find the line in a project's land script
#   kit/hooks/next-step/test.sh               one case per old name proves the hook no longer treats it as a stage
# kit/docs/project-adapter.md is NOT on the list (part 4 had it): the doc does not spell the old key, the old file names or the
# shims any more. The project check's message carries what a project owner needs to migrate.
ALLOW="
kit/project-checks/land-script-current.sh
kit/hooks/next-step/test.sh
"

# Where the prose "final cut" may stay: nowhere.
PROSE_ALLOW=""

allowed() {   # allowed LIST PATH: the path is a listed file, or inside a listed folder
  local entry
  for entry in $1; do
    case "$entry" in
      */) case "$2" in "$entry"*) return 0 ;; esac ;;
      *) [ "$2" = "$entry" ] && return 0 ;;
    esac
  done
  return 1
}

# --- 1: the two patterns over kit/ (the patterns of part 4, unchanged) ---------------------------------------------------------
stage_cmd='(^|[^A-Za-z0-9_./-])/(storyboard|implement|final-cut)([^A-Za-z0-9_-]|$)'
old_artifact='storyboard-handoff|final-cut-handoff|final-cut-verdict|final-cut\.md|implement-ended|implement-progress|storyboard\.branch|skills/(storyboard|implement|final-cut)/'
for pair in "stage command:$stage_cmd" "artifact name:$old_artifact"; do
  label="${pair%%:*}"; pat="${pair#*:}"
  bad=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    allowed "$ALLOW" "$f" || bad="$bad $f"
  done < <(/usr/bin/grep -rIlE -- "$pat" kit | LC_ALL=C sort)
  [ -z "$bad" ] || { echo "  an old $label is still named outside the allow list in:"; printf '    %s\n' $bad; fails=$((fails+1)); }
done
# the bare old names (an alias map, a list) hide from both patterns: the code that read them must not hold them either
for f in kit/hooks/next-step/run.sh kit/bin/gates/next-step kit/bin/lib.sh kit/templates/project/land.sh; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); continue; }
  hits="$(/usr/bin/grep -nE 'storyboard|final-cut|final cut|implement-|(^|[^A-Za-z])implement([^A-Za-z]|$)' "$f" | cut -c1-110 || true)"
  [ -z "$hits" ] || { echo "  $f still names an old stage or file name:"; sed 's/^/    /' <<<"$hits" | head -n "$HITS_SHOWN"; fails=$((fails+1)); }
done
# the doc of the alias feature and the adapter doc: no old name, no "for one release" about names
for f in kit/docs/skill-aliases.md kit/docs/project-adapter.md kit/README.md; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); continue; }
  hits="$(/usr/bin/grep -nE 'storyboard|final-cut|implement-(ended|progress)|three aliases of its own|old stage names kept|kept for one release|for one release' "$f" | cut -c1-110 || true)"
  [ -z "$hits" ] || { echo "  $f still describes the old names:"; sed 's/^/    /' <<<"$hits" | head -n "$HITS_SHOWN"; fails=$((fails+1)); }
done

# --- 5 (the prose rule): "final cut", any case ---------------------------------------------------------------------------------
bad=""
while IFS= read -r f; do
  [ -n "$f" ] || continue
  allowed "$PROSE_ALLOW" "$f" || bad="$bad $f"
done < <(/usr/bin/grep -rIliE -- 'final cut' kit | LC_ALL=C sort)
[ -z "$bad" ] || { echo "  kit text still says \"final cut\" (it is \"playtest\" now) in:"; printf '    %s\n' $bad; fails=$((fails+1)); }
# the ordinary verb stays allowed: the word "implement" outside a stage command is not a hit
/usr/bin/grep -qE 'implement' kit/docs/codebase-design/DEEPENING.md || { echo "  kit/docs/codebase-design/DEEPENING.md lost its ordinary use of the verb implement"; fails=$((fails+1)); }

# --- 2: the new skills stay ------------------------------------------------------------------------------------------------------
for s in planning build playtest; do
  f="kit/skills/$s/SKILL.md"
  if [ ! -f "$f" ]; then echo "  $f does not exist"; fails=$((fails+1)); continue; fi
  [ "$(sed -n 's/^name: *//p' "$f" | head -n 1)" = "$s" ] || { echo "  $f: frontmatter name is not $s"; fails=$((fails+1)); }
  /usr/bin/grep -qE "^[[:space:]]*## $s done:( |\$)" "$f" || { echo "  $f: no stop-block heading '## $s done:'"; fails=$((fails+1)); }
done
# --- 2: the three alias folders are gone, and nothing is left of them ------------------------------------------------------------------
for old in storyboard implement final-cut; do
  [ ! -e "kit/skills/$old" ] || { echo "  kit/skills/$old still exists (part 5 deletes the alias folder)"; fails=$((fails+1)); }
done
[ "$(/usr/bin/grep -rlE '^<!-- agent-kit alias-of: (storyboard|implement|final-cut) -->$' kit | wc -l | tr -d ' ')" = 0 ] \
  || { echo "  a kit file still carries an alias marker for an old stage name"; fails=$((fails+1)); }
# the skill linter passes on the three new skills (doctor runs it per skill)
if command -v node >/dev/null 2>&1; then node_cmd="node"; elif command -v mise >/dev/null 2>&1; then node_cmd="mise exec -- node"; else node_cmd=""; fi
if [ -n "$node_cmd" ]; then
  for s in planning build playtest; do
    [ -d "kit/skills/$s" ] || continue
    lint="$($node_cmd kit/bin/checks/check-skill.mjs "kit/skills/$s" 2>&1)"; rc=$?
    [ "$rc" = 0 ] || { echo "  check-skill.mjs fails on kit/skills/$s:"; sed 's/^/    /' <<<"$lint" | head -n "$LINT_LINES_SHOWN"; fails=$((fails+1)); }
  done
fi

# --- 2: the three shims are gone, the three new scripts stay ---------------------------------------------------------------------------
for old in final-cut-verdict final-cut-handoff implement-ended; do
  [ ! -e "kit/bin/$old" ] || { echo "  kit/bin/$old still exists (part 5 deletes the shim)"; fails=$((fails+1)); }
done
for new in playtest-verdict playtest-handoff build-ended; do
  [ -x "kit/bin/gates/$new" ] || { echo "  kit/bin/gates/$new is missing or not executable"; fails=$((fails+1)); }
done

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
repo="$tmp/repo"; git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first

# the new scripts name themselves, never an old name
out="$(cd "$repo" && "$src/kit/bin/gates/build-ended" "$NO_SUCH_ITEM" 2>&1)"; rc=$?
check "build-ended: no folder is exit 2" "$EXIT_USAGE" "$rc"; contains "build-ended names itself" "build-ended:" "$out"; lacks "build-ended does not name the old script" "implement-ended" "$out"
out="$(cd "$repo" && "$src/kit/bin/gates/playtest-verdict" --bogus 2>&1)"; rc=$?
check "playtest-verdict: unknown argument is exit 2" "$EXIT_USAGE" "$rc"; contains "playtest-verdict names itself" "playtest-verdict:" "$out"; lacks "playtest-verdict does not name the old script" "final-cut-verdict" "$out"
out="$(cd "$repo" && "$src/kit/bin/gates/playtest-handoff" "$NO_SUCH_ITEM" 2>&1)"; rc=$?
check "playtest-handoff: no folder is exit 2" "$EXIT_USAGE" "$rc"; contains "playtest-handoff names itself" "playtest-handoff:" "$out"; lacks "playtest-handoff does not name the old script" "final-cut-handoff" "$out"

# --- 3 and 4: an old stage name is unknown, and a handoff folder with only old file names is not found ----------------------------------
for st in storyboard implement final-cut /storyboard /implement /final-cut; do
  out="$(cd "$repo" && "$src/kit/bin/gates/next-step" "$st" "$ITEM" 2>&1)"; rc=$?
  check "next-step $st $ITEM: unknown stage" "$EXIT_USAGE" "$rc"
  contains "next-step $st: lists the stages" "playtest, build, planning, release" "$out"
done

g() { git -C "$repo" "$@"; }
g checkout -q -b feature/12-gate; echo two >>"$repo/f"; g commit -q -am second; tip="$(g rev-parse HEAD)"; g checkout -q main
feat="$repo/private/features"; shipped="$repo/private/shipped"
mkdir -p "$feat"
# fold SPEC SUMMARY HANDOFF PROGRESS: a folder 12-gate with the four files under the given names (an empty name skips the file)
fold() {
  rm -rf "$feat/12-gate" "$shipped"; mkdir -p "$feat/12-gate/S1"
  echo brief >"$feat/12-gate/S1/brief.md"; printf '# Review\nVerdict: merge\nDoor candidates: none\nDoor: two-way\n' >"$feat/12-gate/S1/review-1.md"
  printf 'Door: two-way (playtest, 2026-12-14)\n' >"$feat/12-gate/item.md"
  [ -z "$1" ] || printf 'Spec: approved\n\n## Build order\n\n- %s first\n' "$BUILD_ORDER_FIRST" >"$feat/12-gate/$1"
  [ -z "$2" ] || printf '# Summary\n\nHead: %s\nVerdict: ready\n' "$tip" >"$feat/12-gate/$2"
  [ -z "$3" ] || printf 'Integration branch: feature/12-gate\nHead: %s\nManual check: none (docs)\n' "$tip" >"$feat/12-gate/$3"
  [ -z "$4" ] || echo resume >"$feat/12-gate/$4"
}
gate() {   # gate LABEL WANT-EXIT SCRIPT [ARGS]: one of the gate scripts on the folder as it is; the output is kept in $out
  local l="$1" want="$2" s="$3" rc sp; shift "$GATE_ARGS_SKIP"; sp=("$src"/kit/bin/*/"$s")
  out="$(cd "$repo" && "${sp[0]}" "$@" 2>&1)"; rc=$?; check "$l: $s" "$want" "$rc"
}

fold storyboard-handoff.md final-cut.md final-cut-handoff.md ""
l="old file names"
gate "$l" 1 spec-approved "$ITEM";     contains "$l: spec-approved names the new file" "planning-handoff.md" "$out"
gate "$l" 1 playtest-handoff "$ITEM";  contains "$l: playtest-handoff names the new file" "playtest-handoff.md" "$out"
gate "$l" 1 build-ended "$ITEM";    contains "$l: build-ended names the new file" "playtest-handoff.md" "$out"
gate "$l" "$EXIT_USAGE" handoff-archive --apply "$ITEM"; contains "$l: handoff-archive names the new file" "playtest.md" "$out"
[ -d "$feat/12-gate" ] && [ ! -e "$shipped" ] || { echo "  $l: a refused archive changed something"; fails=$((fails+1)); }
fold planning-handoff.md playtest.md playtest-handoff.md ""
l="new file names"
gate "$l" 0 spec-approved "$ITEM"
gate "$l" 0 playtest-handoff "$ITEM"
gate "$l" 0 build-ended "$ITEM"
gate "$l" 0 playtest-verdict --rev "$tip" "$feat/12-gate/playtest.md"
gate "$l" 0 handoff-archive --apply "$ITEM"
[ "$(cd "$shipped/12-gate" && find . -type f | LC_ALL=C sort | tr '\n' ' ')" = "./item.md ./playtest.md " ] || { echo "  $l: the archive keeps something other than ./item.md ./playtest.md"; fails=$((fails+1)); }
# the resume file: build-progress.md is one, implement-progress.md is not
fold planning-handoff.md "" "" build-progress.md
gate "build-progress.md" 0 build-ended "$ITEM"
fold storyboard-handoff.md "" "" implement-progress.md
gate "implement-progress.md" 1 build-ended "$ITEM"
# the new name decides when both exist
fold planning-handoff.md playtest.md playtest-handoff.md ""
printf 'Spec: in progress\n' >"$feat/12-gate/planning-handoff.md"; printf 'Spec: approved\n' >"$feat/12-gate/storyboard-handoff.md"
gate "both names, new one stale" 1 spec-approved "$ITEM"

# --- 6: the one-release sentences are gone from the stage skills and stages.md ---------------------------------------------------------------
for f in kit/skills/planning/SKILL.md kit/skills/build/SKILL.md kit/skills/playtest/SKILL.md kit/docs/stages.md; do
  [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); continue; }
  hits="$(awk -v n="$CUT_CHARS" '/older file name/ && /one release/ { print FILENAME ": " substr($0, 1, n) }' "$f")"
  [ -z "$hits" ] || { echo "  $f still has the sentence about older file names kept for one release:"; sed 's/^/    /' <<<"$hits"; fails=$((fails+1)); }
done

# --- 7: the land-script check stays for projects ------------------------------------------------------
chk="kit/project-checks/land-script-current.sh"
[ -f "$chk" ] || { echo "  $chk does not exist (it stays: it is the check for projects)"; fails=$((fails+1)); }
[ ! -f "$chk" ] || case "$(sed -n 2p "$chk")" in "# changelog: "?*) ;; *) echo "  $chk: line 2 is not a '# changelog: <first words>' comment"; fails=$((fails+1)) ;; esac
exit "$fails"
