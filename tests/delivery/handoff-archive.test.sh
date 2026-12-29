#!/usr/bin/env bash
# kit/bin/landing/handoff-archive [--apply] N: after done, the handoff folder <private_dir>/features/N-*/ shrinks to
# <private_dir>/shipped/N-*/ (playtest.md, a manual-check.md with exception lines, a spec inside the folder; an XL parent
# keeps status.md and planning-handoff.md). Statuses live in the tracker, so an item's status is not checked. A dry run changes nothing. Refusals are exit 2 and change nothing. Fixture repo is made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly ITEM_EXTRA_ARG=2
readonly BASH_MAJOR_MAC=3
readonly ITEM_GATE=12
readonly ITEM_GIT_SPEC=13
readonly ITEM_UNMERGED=17
readonly ITEM_SHIPPED_EXISTS=18
readonly ITEM_SYMLINK=19
readonly ITEM_XL_PARENT=20
readonly ITEM_XL_CHILD_DONE=21
readonly ITEM_XL_CHILD_OPEN=22
readonly ITEM_TWO_FOLDERS=33
readonly ITEM_WORKTREES=40
readonly ITEM_OLD_STATUS=51
readonly ITEM_CUSTOM_PRIVATE_DIR=60
readonly ITEM_LINKED_WORKTREE=70
readonly ITEM_EXCEPTION_LINES=77
readonly ITEM_OLD_NAMES=80
readonly ITEM_OLD_NAMES_WORKTREE=81
readonly ITEM_OLD_NAMES_XL=82
readonly ITEM_OLD_NAMES_XL_CHILD=83
readonly ITEM_NO_SUMMARY=84
readonly ITEM_BOTH_NAMES=85
readonly ITEM_NO_FOLDER=99
readonly ITEM_SLICES_KEPT=90
readonly ITEM_SLICES_NONE=91
readonly ITEM_SLICES_EMPTY=92
readonly ITEM_SLICES_XL=93
readonly ITEM_SLICES_XL_CHILD=94
readonly ITEM_RELEASED_BARE=95 ITEM_CLEANED=96 ITEM_XL_BY_GIT=97 ITEM_XL_GIT_CHILD=98 ITEM_NOT_RELEASED=86
readonly ITEM_PLANNED=87
readonly HELD_KEEP_DAYS=30
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
ha="$src/kit/bin/landing/handoff-archive"
export AGENT_KIT_HELD="$tmp/held" AGENT_KIT_SETTINGS="$tmp/settings.json" AGENT_KIT_OUTCOME_LOG="$tmp/state/outcomes.jsonl" AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl"
source "$src/tests/lib/held-lib.sh"
# The kit must work with macOS bash 3.2 (empty arrays under set -u): make "env bash" mean /bin/bash when it is 3.2.
if [ -x /bin/bash ] && /bin/bash -c '[ "${BASH_VERSINFO[0]}" = '"$BASH_MAJOR_MAC"' ]'; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first
feat="$repo/private/features"; shipped="$repo/private/shipped"; mkdir -p "$feat"

run() { ( cd "${DIR:-$repo}" && "$ha" "$@" 2>&1 ); }
tree() { ( cd "$1" 2>/dev/null && find . \( -type f -o -type l \) | LC_ALL=C sort | tr '\n' ' ' ) || echo absent; }
# record DIR: the kept files of a record; cleanup.md, the state file, is not what these lines are about.
record() { local t; t="$(tree "$1")"; echo "${t//.\/cleanup.md /}"; }
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
item() {   # item DIR: a merged item folder with the usual files
  local d="$1"
  mkdir -p "$d/S1"
  echo summary >"$d/playtest.md"; echo brief >"$d/S1/brief.md"; echo review >"$d/S1/review-1.md"
  echo handoff >"$d/playtest-handoff.md"; echo manual >"$d/manual-check.md"
}

# --- a merged item with a spec inside the folder ----------------------------------------
item "$feat/12-gate"
echo spec >"$feat/12-gate/spec.md"
printf 'Spec: approved\nItem 12. Spec: `private/features/12-gate/spec.md`\nBuild on `notes.md`\n' >"$feat/12-gate/planning-handoff.md"
echo notes >"$feat/12-gate/notes.md"
item "$feat/123-other"
before="$(tree "$repo/private")"
out="$(run ${ITEM_GATE})"; rc=$?; check "dry run" 0 "$rc"
same "dry run deletes nothing" "$before" "$(tree "$repo/private")"
contains "dry run: keeps playtest.md" "playtest.md" "$out"
contains "dry run: lists a deleted file" "S1/brief.md" "$out"
contains "dry run: names the shipped folder" "$shipped/12-gate" "$out"
contains "dry run: says it is a dry run" "dry run" "$out"
lacks "12 never matches 123-other" "123-other" "$out"

out="$(run --apply ${ITEM_GATE})"; rc=$?; check "apply" 0 "$rc"
same "apply keeps playtest, the manual check and the spec inside the folder" "./manual-check.md ./playtest.md ./spec.md " "$(record "$shipped/12-gate")"
held_has "apply holds what it does not keep" "$feat/12-gate/S1/brief.md" brief
held_has "apply holds the notes" "$feat/12-gate/notes.md" notes
for e in "$AGENT_KIT_HELD"/*/; do same "a held entry stays 30 days" "$HELD_KEEP_DAYS" "$(cat "${e}.keep-days" 2>/dev/null)"; done
[ ! -e "$feat/12-gate" ] || { echo "  apply: the handoff folder is still there"; fails=$((fails+1)); }
same "apply leaves 123-other alone" "$(tree "$feat/123-other")" \
  "./S1/brief.md ./S1/review-1.md ./manual-check.md ./playtest-handoff.md ./playtest.md "

out="$(run ${ITEM_GATE})"; rc=$?; check "after archiving there is no folder" "$EXIT_USAGE" "$rc"

# --- a spec in git is left alone and not kept --------------------------------------------------------------------
mkdir -p "$repo/docs/specs"; echo spec >"$repo/docs/specs/13.md"
item "$feat/13-git-spec"
printf 'Spec: approved\nSpec: `docs/specs/13.md`\n' >"$feat/13-git-spec/planning-handoff.md"
out="$(run --apply ${ITEM_GIT_SPEC})"; rc=$?; check "apply, spec in git" 0 "$rc"
same "a spec in git is not kept" "./manual-check.md ./playtest.md " "$(record "$shipped/13-git-spec")"
[ -f "$repo/docs/specs/13.md" ] || { echo "  the spec in git was removed"; fails=$((fails+1)); }

# --- refusals change nothing ---------------------------------------------------------------------------------------
mkdir -p "$feat/17-unmerged"; printf "$ITEM_UNMERGED"' done\n' >"$feat/17-unmerged/status.md"
mkdir -p "$feat/33-a" "$feat/33-b"
item "$feat/18-again"; mkdir -p "$shipped/18-old"
item "$tmp/elsewhere"; ln -s "$tmp/elsewhere" "$feat/19-link"
before="$(tree "$repo/private")"; before_target="$(tree "$tmp/elsewhere")"
out="$(run --apply ${ITEM_UNMERGED})"; rc=$?; check "refuses an item with no playtest.md and no build order" "$EXIT_USAGE" "$rc"
out="$(run --apply ${ITEM_TWO_FOLDERS})"; rc=$?; check "refuses two matching folders" "$EXIT_USAGE" "$rc"
out="$(run --apply ${ITEM_SHIPPED_EXISTS})"; rc=$?; check "refuses an existing shipped/18-*" "$EXIT_USAGE" "$rc"
contains "names the shipped folder" "18-old" "$out"
out="$(run --apply ${ITEM_SYMLINK})"; rc=$?; check "refuses a symlinked folder" "$EXIT_USAGE" "$rc"
same "refusals change nothing" "$before" "$(tree "$repo/private")"
same "the symlink target is untouched" "$before_target" "$(tree "$tmp/elsewhere")"
[ -L "$feat/19-link" ] || { echo "  the symlink was removed"; fails=$((fails+1)); }
out="$(run)"; rc=$?; check "no argument" "$EXIT_USAGE" "$rc"
out="$(run 1 ${ITEM_EXTRA_ARG})"; rc=$?; check "two arguments" "$EXIT_USAGE" "$rc"
out="$(run ${ITEM_NO_FOLDER})"; rc=$?; check "no folder" "$EXIT_USAGE" "$rc"
out="$(DIR="$tmp" run ${ITEM_SHIPPED_EXISTS})"; rc=$?; check "not in a git worktree" "$EXIT_USAGE" "$rc"

# --- an XL parent: every build-order child needs a done line ---------------------------------------------------------
mkdir -p "$feat/20-big"
printf 'Spec: approved\nItem '"$ITEM_XL_PARENT"'\n\n## Build order\n\n- '"$ITEM_XL_CHILD_DONE"' first child: src/a (estimate)\n- **'"$ITEM_XL_CHILD_OPEN"'** second child, after '"$ITEM_XL_CHILD_DONE"'\n\n### Parallel sessions\n\n- /build '"$ITEM_XL_CHILD_DONE"' and '"$ITEM_XL_CHILD_OPEN"' one at a time\n' >"$feat/20-big/planning-handoff.md"
printf "$ITEM_XL_PARENT"' in-progress\n21 done\n20 done\n' >"$feat/20-big/status.md"
echo spec >"$feat/20-big/spec.md"
out="$(run --apply ${ITEM_XL_PARENT})"; rc=$?; check "refuses an XL parent with an open child" "$EXIT_USAGE" "$rc"
contains "names the open child" "${ITEM_XL_CHILD_OPEN}" "$out"
[ -d "$feat/20-big" ] || { echo "  the XL parent folder went away on a refusal"; fails=$((fails+1)); }
echo "${ITEM_XL_CHILD_OPEN} done" >>"$feat/20-big/status.md"
out="$(run --apply ${ITEM_XL_PARENT})"; rc=$?; check "XL parent with every child done" 0 "$rc"
same "XL parent keeps status.md and planning-handoff.md" "./planning-handoff.md ./status.md " "$(record "$shipped/20-big")"

# --- worktrees and branches are named, never removed ----------------------------------------------------------------
git -C "$repo" branch feature/40-wt; git -C "$repo" branch s40-1
git -C "$repo" worktree add -q "$tmp/wt40" feature/40-wt
item "$feat/40-wt"
printf 'Integration branch: feature/40-wt\nWorktree: `%s`\n- S40-1 branch `s40-1`, cut from `main`\n' "$tmp/wt40" >"$feat/40-wt/playtest-handoff.md"
out="$(run ${ITEM_WORKTREES})"; rc=$?; check "dry run with worktrees" 0 "$rc"
contains "names the integration branch" "branch:feature/40-wt" "$out"
contains "names the slice branch" "branch:s40-1" "$out"
contains "names the worktree" "worktree:$tmp/wt40" "$out"
contains "says to remove them by hand" "left in place: remove them yourself" "$out"
lacks "the current branch is not listed" "branch:main" "$out"
out="$(run --apply ${ITEM_WORKTREES})"; rc=$?; check "apply with worktrees" 0 "$rc"
[ -d "$tmp/wt40" ] || { echo "  the worktree was removed"; fails=$((fails+1)); }
git -C "$repo" show-ref --verify --quiet refs/heads/s40-1 || { echo "  the branch was removed"; fails=$((fails+1)); }

# --- an old status.md or slices.md in an item folder is not kept: statuses live in the tracker -----------------------
item "$feat/51-old"; printf "$ITEM_OLD_STATUS"' dev-testing\n' >"$feat/51-old/status.md"; echo '# S51-1' >"$feat/51-old/slices.md"
out="$(run --apply ${ITEM_OLD_STATUS})"; rc=$?; check "an item with an old status.md" 0 "$rc"
same "an old status.md and slices.md are not kept" "./manual-check.md ./playtest.md " "$(record "$shipped/51-old")"

# --- private_dir from the adapter -----------------------------------------------------------------------------------
item "$repo/handoffs/features/60-custom"
out="$(run ${ITEM_CUSTOM_PRIVATE_DIR})"; rc=$?; check "default private/ has no 60-*" "$EXIT_USAGE" "$rc"
printf '{"private_dir": "handoffs"}\n' >"$tmp/adapter.json"
out="$(AGENT_KIT_PROJECT="$tmp/adapter.json" run --apply ${ITEM_CUSTOM_PRIVATE_DIR})"; rc=$?; check "private_dir from the adapter" 0 "$rc"
same "shipped goes under private_dir" "./manual-check.md ./playtest.md " "$(record "$repo/handoffs/shipped/60-custom")"

# --- a linked worktree archives the main worktree's folder ----------------------------------------------------------
item "$feat/70-linked"
out="$(DIR="$tmp/wt40" run --apply ${ITEM_LINKED_WORKTREE})"; rc=$?; check "from a linked worktree" 0 "$rc"
[ -f "$shipped/70-linked/playtest.md" ] || { echo "  linked worktree: not archived in the main worktree"; fails=$((fails+1)); }

# --- manual-check.md is kept when it lists checks left for after the release ---------------------------------------
item "$feat/77-desk"
printf '# Manual check\n- web export: pass\n\n## After release (exception)\n- desktop export: no CDP endpoint for the desktop build\n' >"$feat/77-desk/manual-check.md"
out="$(run ${ITEM_EXCEPTION_LINES})"; rc=$?; check "dry run, exception lines" 0 "$rc"
contains "dry run keeps manual-check.md with exception lines" "manual-check.md" "$(sed -n '/^keep/,/^delete/p' <<<"$out")"
out="$(run --apply ${ITEM_EXCEPTION_LINES})"; rc=$?; check "apply, exception lines" 0 "$rc"
same "manual-check.md with exception lines is kept" "./manual-check.md ./playtest.md " "$(record "$shipped/77-desk")"

# --- the old file names are gone: a folder with only old names is not an item the archive knows -----------------------------------
olditem() {   # olditem DIR: a merged item folder written before the rename
  local d="$1"
  mkdir -p "$d/S1"
  echo summary >"$d/final-cut.md"; echo brief >"$d/S1/brief.md"; echo review >"$d/S1/review-1.md"
  echo handoff >"$d/final-cut-handoff.md"; echo manual >"$d/manual-check.md"
}
olditem "$feat/80-old"; echo spec >"$feat/80-old/spec.md"
printf 'Spec: approved\nItem 80. Spec: `private/features/80-old/spec.md`\n' >"$feat/80-old/storyboard-handoff.md"
out="$(run ${ITEM_OLD_NAMES})"; rc=$?; check "old names: dry run refuses" "$EXIT_USAGE" "$rc"; contains "old names: dry run names the new file" "playtest.md" "$out"; lacks "old names: dry run does not name the old summary" "final-cut" "$out"
out="$(run --apply ${ITEM_OLD_NAMES})"; rc=$?; check "old names: apply refuses" "$EXIT_USAGE" "$rc"
[ -f "$feat/80-old/final-cut.md" ] && [ ! -e "$shipped/80-old" ] || { echo "  old names: a refused archive changed something"; fails=$((fails+1)); }
git -C "$repo" branch feature/81-old-wt; git -C "$repo" worktree add -q "$tmp/wt81" feature/81-old-wt
olditem "$feat/81-old-wt"
printf 'Integration branch: feature/81-old-wt\nWorktree: `%s`\n' "$tmp/wt81" >"$feat/81-old-wt/final-cut-handoff.md"
out="$(run ${ITEM_OLD_NAMES_WORKTREE})"; rc=$?; check "old names: a folder with final-cut.md and final-cut-handoff.md only" "$EXIT_USAGE" "$rc"
[ -d "$tmp/wt81" ] || { echo "  old names: the worktree was removed"; fails=$((fails+1)); }
xl="$feat/82-old-big"; mkdir -p "$xl"
printf 'Spec: approved\n\n## Build order\n\n- '"$ITEM_OLD_NAMES_XL_CHILD"' first child\n' >"$xl/storyboard-handoff.md"; printf "$ITEM_OLD_NAMES_XL_CHILD"' done\n' >"$xl/status.md"
out="$(run --apply ${ITEM_OLD_NAMES_XL})"; rc=$?; check "old names: an XL parent with only storyboard-handoff.md: its build order is not read" "$EXIT_USAGE" "$rc"
[ -f "$xl/storyboard-handoff.md" ] && [ ! -e "$shipped/82-old-big" ] || { echo "  old names: a refused XL archive changed something"; fails=$((fails+1)); }
rm -rf "$feat/82-old-big"
mkdir -p "$feat/84-no-summary"; echo x >"$feat/84-no-summary/brief.md"
out="$(run --apply ${ITEM_NO_SUMMARY})"; rc=$?; check "no playtest.md, no build order" "$EXIT_USAGE" "$rc"; contains "names the new file" "playtest.md" "$out"
# both names: the new file is the one kept, the old one is deleted like any other file
olditem "$feat/85-both"; echo summary >"$feat/85-both/playtest.md"
out="$(run --apply ${ITEM_BOTH_NAMES})"; rc=$?; check "both summary names" 0 "$rc"
same "both summary names: only the new one is kept" "./manual-check.md ./playtest.md " "$(record "$shipped/85-both")"

# --- playtest-handoff.md is kept when its Slices: line names a slice: tracker-moment reads the slices from it later -------------------
item "$feat/$ITEM_SLICES_KEPT-sliced"; printf 'Head: x\nSlices: #9001, 9002\n' >"$feat/$ITEM_SLICES_KEPT-sliced/playtest-handoff.md"
out="$(run ${ITEM_SLICES_KEPT})"; rc=$?; check "dry run, slices" 0 "$rc"
contains "dry run lists playtest-handoff.md under keep" "playtest-handoff.md" "$(sed -n '/^keep/,/^delete/p' <<<"$out")"
lacks "dry run does not list playtest-handoff.md under delete" "playtest-handoff.md" "$(sed -n '/^delete/,$p' <<<"$out")"
out="$(run --apply ${ITEM_SLICES_KEPT})"; rc=$?; check "apply, slices" 0 "$rc"
same "a handoff with slices is kept" "./manual-check.md ./playtest-handoff.md ./playtest.md " "$(record "$shipped/$ITEM_SLICES_KEPT-sliced")"
grep -qx 'Slices: #9001, 9002' "$shipped/$ITEM_SLICES_KEPT-sliced/playtest-handoff.md" 2>/dev/null || { echo "  the kept handoff lost its Slices: line"; fails=$((fails+1)); }
for pair in "$ITEM_SLICES_NONE:Slices: none" "$ITEM_SLICES_EMPTY:Slices:"; do
  n="${pair%%:*}"; line="${pair#*:}"
  item "$feat/$n-nosl"; printf 'Head: x\n%s\n' "$line" >"$feat/$n-nosl/playtest-handoff.md"
  out="$(run --apply "$n")"; rc=$?; check "apply, '$line'" 0 "$rc"
  same "'$line': the handoff is not kept" "./manual-check.md ./playtest.md " "$(record "$shipped/$n-nosl")"
done
# an XL parent keeps its handoff too, next to status.md and planning-handoff.md
mkdir -p "$feat/$ITEM_SLICES_XL-xlsl"
printf 'Spec: approved\n\n## Build order\n\n- %s only child\n' "$ITEM_SLICES_XL_CHILD" >"$feat/$ITEM_SLICES_XL-xlsl/planning-handoff.md"
printf '%s done\n%s done\n' "$ITEM_SLICES_XL_CHILD" "$ITEM_SLICES_XL" >"$feat/$ITEM_SLICES_XL-xlsl/status.md"
printf 'Slices: %s\n' "$ITEM_SLICES_XL_CHILD" >"$feat/$ITEM_SLICES_XL-xlsl/playtest-handoff.md"
out="$(run --apply ${ITEM_SLICES_XL})"; rc=$?; check "apply, XL parent with slices" 0 "$rc"
same "an XL parent keeps its handoff with slices" "./planning-handoff.md ./playtest-handoff.md ./status.md " "$(record "$shipped/$ITEM_SLICES_XL-xlsl")"

# --- nothing is deleted; a release that git shows stands in for playtest.md and for a child's done line ------------------------
item "$feat/$ITEM_RELEASED_BARE-bare"; rm "$feat/$ITEM_RELEASED_BARE-bare/playtest.md"
landed_file() {   # landed_file REPO PATH SUBJECT ID: a commit that adds PATH, with `Refs: #ID`
  mkdir -p "$(dirname "$1/$2")"; echo "$4" >"$1/$2"; git -C "$1" add -- "$2"; git -C "$1" commit -q -m "$3" -m "Refs: #$4"
}
landed_file "$repo" src/bare.txt "feat: bare" "$ITEM_RELEASED_BARE"   # main is dev and production here
out="$(run --apply ${ITEM_RELEASED_BARE})"; rc=$?; check "no playtest.md, released by git" 0 "$rc"
[ -d "$shipped/$ITEM_RELEASED_BARE-bare" ] && [ ! -e "$feat/$ITEM_RELEASED_BARE-bare" ] || { echo "  released by git with no playtest.md: not archived"; fails=$((fails+1)); }
held_has "released, no playtest.md: the brief is held" "$feat/$ITEM_RELEASED_BARE-bare/S1/brief.md" brief
# a folder that was cleaned at its landing
d="$feat/$ITEM_CLEANED-cleaned"; mkdir -p "$d"
printf 'Title: cleaned\n' >"$d/item.md"; echo summary >"$d/playtest.md"; printf 'State: landed 0123456789ab 1\n' >"$d/cleanup.md"
out="$(run --apply ${ITEM_CLEANED})"; rc=$?; check "a cleaned folder" 0 "$rc"
same "a cleaned folder is archived with its item.md" "./item.md ./playtest.md " "$(record "$shipped/$ITEM_CLEANED-cleaned")"
# an XL parent whose child has no done line but is released by git
d="$feat/$ITEM_XL_BY_GIT-xlgit"; mkdir -p "$d"
printf 'Spec: approved\n\n## Build order\n\n- %s only child\n' "$ITEM_XL_GIT_CHILD" >"$d/planning-handoff.md"
out="$(run --apply ${ITEM_XL_BY_GIT})"; rc=$?; check "XL child neither done nor released" "$EXIT_USAGE" "$rc"
landed_file "$repo" src/child.txt "feat: child" "$ITEM_XL_GIT_CHILD"
out="$(run --apply ${ITEM_XL_BY_GIT})"; rc=$?; check "XL child released by git, no done line" 0 "$rc"
[ -d "$shipped/$ITEM_XL_BY_GIT-xlgit" ] || { echo "  XL parent with a released child: not archived"; fails=$((fails+1)); }
# landed on the dev branch only: that is no release, and the refusal stays
split="$tmp/split"; git init -q -b main "$split"; git -C "$split" config user.email t@example.com; git -C "$split" config user.name t; git -C "$split" config commit.gpgsign false
printf 'private/\n' >"$split/.gitignore"; printf '{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}\n' >"$split/agent-kit.json"
git -C "$split" add -A; git -C "$split" commit -q -m first; git -C "$split" checkout -q -b develop
landed_file "$split" src/unreleased.txt "feat: unreleased" "$ITEM_NOT_RELEASED"
item "$split/private/features/$ITEM_NOT_RELEASED-dev"; rm "$split/private/features/$ITEM_NOT_RELEASED-dev/playtest.md"
before="$(tree "$split/private")"
out="$(DIR="$split" run --apply ${ITEM_NOT_RELEASED})"; rc=$?; check "no playtest.md, landed but not released" "$EXIT_USAGE" "$rc"
same "not released: nothing changed" "$before" "$(tree "$split/private")"

# --- with no playtest.md a landing of Markdown only is a plan, not a finished item ------------------------------------------
d="$feat/$ITEM_PLANNED-planned"; mkdir -p "$d"
printf 'Title: planned\nSize: M\n' >"$d/item.md"; printf 'Spec: approved\n' >"$d/planning-handoff.md"; echo brief >"$d/brief.md"
landed_file "$repo" docs/plan.md "docs(plan): plan the item" "$ITEM_PLANNED"
before="$(tree "$repo/private")"
out="$(run --apply ${ITEM_PLANNED})"; rc=$?; check "no playtest.md, a landing of Markdown only" "$EXIT_USAGE" "$rc"
same "a planned item: nothing changed" "$before" "$(tree "$repo/private")"

# --- docs: /release, the only stage that sets done, names the script; /build asks short questions on an unclear XS or S --------------
grep -q 'kit-bin/landing/handoff-archive --apply' "$src/kit/skills/release/SKILL.md" || { echo "  release/SKILL.md does not name kit-bin/landing/handoff-archive --apply"; fails=$((fails+1)); }
for f in docs/stages.md docs/project-adapter.md templates/project/AGENTS.md; do
  grep -q 'handoff-archive' "$src/kit/$f" || { echo "  $f does not name handoff-archive"; fails=$((fails+1)); }
done
grep -qi 'three short questions' "$src/kit/skills/build/SKILL.md" || { echo "  build: no short questions for XS and S"; fails=$((fails+1)); }
grep -qi 'three short questions' "$src/kit/docs/stages.md" || { echo "  stages.md: no short questions for XS and S"; fails=$((fails+1)); }

exit "$fails"
