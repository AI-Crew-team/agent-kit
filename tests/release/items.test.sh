#!/usr/bin/env bash
# kit/bin/landing/release-items [--dev REF] [--prod REF]: what ships is every item whose merge commit is on the dev branch and not
# on the production branch, read from the `Refs:` trailers, one `<id> <title>` line each, in the order it landed.
# Fixture repos, handoff folders and
# adapters are made up; no network.
source "$(dirname "$0")/../lib/lib.sh"
readonly HASH='#'
readonly MARK_H2='##'
readonly MARK_H3='###'
readonly MARK_H4='####'
readonly EXIT_USAGE=2
readonly SHIFT_DIR_AND_NAME=2
readonly MENTIONED_ID=800
readonly OLD_SLICE=41
readonly SLICE_TRACKER=8
readonly SLICE_LOCAL="5.1"
readonly ITEM_SEARCH=5
readonly ITEM_LOGIN=3
readonly ITEM_NOT_LANDED=33
readonly ITEM_TITLED=12
readonly ITEM_NO_FOLDER=9
readonly SIDE_BRANCH_ID=99
readonly ITEM_PUSHED=40
readonly ITEM_LOCAL_ONLY=41
readonly ITEM_NO_REMOTE=50
readonly ITEM_OTHER_BRANCHES=60
readonly XL_PARENT=20
readonly CHILD_A=21
readonly CHILD_B=22
readonly CHILD_C=23
readonly LOCAL_CHILD_A="20.1"
readonly LOCAL_CHILD_B="20.2"
readonly LOCAL_SLICE="20.1.1"
readonly OLD_PARENT=30
readonly OLD_CHILD_A=31
readonly OLD_CHILD_B=32
readonly OLD_ITEM=40
readonly DUP_ID=3
readonly FINE_ITEM=4
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
ri="$src/kit/bin/landing/release-items"
[ -x "$ri" ] || { echo "  kit/bin/landing/release-items is missing or not executable"; fails=$((fails+1)); }

# mkrepo DIR [remote]: a repo with main (the production branch) and develop (the dev branch), one commit each branch point.
# With `remote` it has a bare origin and pushes both branches.
mkrepo() {
  local d="$1"
  git init -q -b main "$d"
  git -C "$d" config user.email t@example.com; git -C "$d" config user.name t; git -C "$d" config commit.gpgsign false
  printf 'private/\n' >"$d/.gitignore"; echo one >"$d/f"; git -C "$d" add -A; git -C "$d" commit -q -m first
  git -C "$d" checkout -q -b develop
  if [ "${2:-}" = remote ]; then
    git init -q --bare "$d.origin"; git -C "$d" remote add origin "$d.origin"
    git -C "$d" push -q origin main develop
  fi
}
land() { local d="$1"; shift; git -C "$d" commit -q --allow-empty -m "$1" ${2:+-m "$2"}; }   # land REPO SUBJECT [TRAILER]
folder() {   # folder REPO DIRNAME [LINE...]: private/features/DIRNAME, with item.md holding the lines when any are given
  local d="$1" n="$2"; shift "$SHIFT_DIR_AND_NAME"
  mkdir -p "$d/private/features/$n"
  [ $# -eq 0 ] || printf '%s\n' "$@" >"$d/private/features/$n/item.md"
}
# run: stdout in $out, stderr in $err, so the lists below are compared without the no-id report
run() { out="$( cd "$1" && shift && "$ri" "$@" 2>"$tmp/err" )"; rc=$?; err="$(cat "$tmp/err")"; }
runo() { out="$( cd "$1" && shift && "$ri" "$@" 2>/dev/null )"; rc=$?; }
want() {   # want LABEL WANT-OUTPUT: the whole output is exactly that text
  [ "$out" = "$2" ] || { echo "  $1: output is not what was wanted"; echo "    got:  $(printf '%s' "$out" | tr '\n' '|')"; echo "    want: $(printf '%s' "$2" | tr '\n' '|')"; fails=$((fails+1)); }
}
nl() { printf '%s\n' "$@"; }

# ======================================================== 8: landing order, titles, no slice ids ===========================================
r1="$tmp/r1"; r="$r1"; mkrepo "$r"
# item 5 lands first, with its slices 8 (a tracker id) and 5.1; item 3 lands second; both after main's head.
folder "$r" 5-search-box 'Title: Search box' 'Size: M (owner, 2026-12-11)'
folder "$r" 3-fix-login-bug
folder "$r" 33-other-item 'Title: Not landed'
folder "$r" 8-slice-of-five 'Title: A slice'
printf 'Integration branch: feature/5-search-box\nHead: 0000000000000000000000000000000000000000\nSlices: %s%s, %s\nManual check: none (docs)\n' "$HASH" "$SLICE_TRACKER" "$SLICE_LOCAL" \
  >"$r/private/features/5-search-box/playtest-handoff.md"
land "$r" "Merge feature/5-search-box into develop (item $ITEM_SEARCH)" "Refs: ${HASH}$ITEM_SEARCH, ${HASH}$SLICE_TRACKER, $SLICE_LOCAL"
land "$r" "Merge feature/3-fix-login-bug into develop (item $ITEM_LOGIN)" "Refs: ${HASH}$ITEM_LOGIN"
run "$r" --dev develop --prod main; check "two items landed" 0 "$rc"
want "landing order, titles from item.md or the slug, no slice id" "$(nl "$ITEM_SEARCH Search box" "$ITEM_LOGIN fix-login-bug")"
lacks "no slice id $SLICE_TRACKER" "$SLICE_TRACKER " "$out"; lacks "no slice id $SLICE_LOCAL" "$SLICE_LOCAL" "$out"
lacks "an item that has not landed is not listed" "$ITEM_NOT_LANDED" "$out"
lacks "an item that has not landed is not listed (title)" "Not landed" "$out"
# `Refs: 3` and `Refs: #3` are one item; an item lands once however many commits list it; the first landing fixes its place
land "$r" "Follow-up fix for item $ITEM_LOGIN" "Refs: $ITEM_LOGIN"
land "$r" "A commit with no trailer"
run "$r" --dev develop --prod main; check "an item listed twice" 0 "$rc"
want "an item listed twice is printed once, where it first landed" "$(nl "$ITEM_SEARCH Search box" "$ITEM_LOGIN fix-login-bug")"
# a non-numeric id, a body mention and a side branch merged without a trailer
folder "$r" ABC-7-thing 'Title: The ABC thing'
land "$r" "Merge ABC-7" "Refs: ABC-7"
land "$r" "Mentions ${HASH}${MENTIONED_ID} in the subject only"
git -C "$r" checkout -q -b side; land "$r" "Slice work on the side branch" "Refs: ${HASH}$SIDE_BRANCH_ID"; git -C "$r" checkout -q develop
git -C "$r" merge -q --no-ff -m "Merge side with no trailer" side
run "$r" --dev develop --prod main; check "ABC id, a subject mention and a side branch" 0 "$rc"
want "ABC-7 listed, ${HASH}$MENTIONED_ID and ${HASH}$SIDE_BRANCH_ID not" "$(nl "$ITEM_SEARCH Search box" "$ITEM_LOGIN fix-login-bug" 'ABC-7 The ABC thing')"
# the title comes from the first `Title:` line, wherever it sits in item.md
folder "$r" 12-titled 'Mutation: off (owner, /build, 2026-12-11)' 'Size: S' 'Title: Titled below other lines'
land "$r" "Merge $ITEM_TITLED" "Refs: ${HASH}$ITEM_TITLED"
run "$r" --dev develop --prod main; check "title below other lines" 0 "$rc"
contains "title below other lines" "12 Titled below other lines" "$out"
# 11: a landed id with no handoff folder
land "$r" "Merge $ITEM_NO_FOLDER, no folder anywhere" "Refs: ${HASH}$ITEM_NO_FOLDER"
run "$r" --dev develop --prod main; check "an id with no handoff folder" 0 "$rc"
line="$(grep "^$ITEM_NO_FOLDER " <<<"$out")"; [ "$line" = "$ITEM_NO_FOLDER (no handoff folder)" ] || { echo "  no handoff folder: the line for $ITEM_NO_FOLDER is '$line', want '$ITEM_NO_FOLDER (no handoff folder)'"; fails=$((fails+1)); }
# 9: after the production branch is merged up to the dev branch, nothing ships
git -C "$r" checkout -q main; git -C "$r" merge -q --no-ff -m "Release" develop; git -C "$r" checkout -q develop
run "$r" --dev develop --prod main; check "production merged up" 0 "$rc"; want "production merged up: no output" ""
# nothing has landed since: the dev and prod heads are one commit
r0="$tmp/r0"; mkrepo "$r0"
run "$r0" --dev develop --prod main; check "nothing landed" 0 "$rc"; want "nothing landed: no output" ""

# ======================================================== defaults: environments, origin/ prefix, the base key ======================================
r2="$tmp/r2"; mkrepo "$r2" remote
cfg="$tmp/agent-kit.json"
jq -n '{environments: {dev: {branch: "develop"}, prod: {branch: "main"}}, base: "no-such-ref"}' >"$cfg"; export AGENT_KIT_PROJECT="$cfg"
folder "$r2" 40-pushed 'Title: Pushed item'; folder "$r2" 41-local-only 'Title: Local only'
land "$r2" "Merge $ITEM_PUSHED" "Refs: ${HASH}$ITEM_PUSHED"
git -C "$r2" push -q origin develop
land "$r2" "Merge $ITEM_LOCAL_ONLY, not pushed" "Refs: ${HASH}$ITEM_LOCAL_ONLY"
# with an origin remote the defaults are origin/develop and origin/main: the unpushed 41 is not on origin/develop
run "$r2"; check "defaults with an origin remote" 0 "$rc"
want "defaults read origin/<dev> (41 is not pushed) and ignore the base key" "40 Pushed item"
run "$r2" --dev develop; check "--dev develop (local)" 0 "$rc"; want "--dev develop sees the unpushed item" "$(nl "$ITEM_PUSHED Pushed item" "$ITEM_LOCAL_ONLY Local only")"
# origin/main moves ahead of the local main: the default production branch is origin/main
git -C "$r2" push -q origin origin/develop:refs/heads/main
run "$r2"; check "origin/main merged up" 0 "$rc"; want "default prod is origin/<prod>, which now holds what origin/<dev> holds: nothing ships" ""
run "$r2" --dev develop; check "--dev develop after origin/main moved" 0 "$rc"; want "origin/main holds 40; the local develop adds 41" "41 Local only"
run "$r2" --dev develop --prod main; check "--prod main (local, stale)" 0 "$rc"; want "the local main is behind: both ship" "$(nl "$ITEM_PUSHED Pushed item" "$ITEM_LOCAL_ONLY Local only")"
# The base key (set to a ref that does not exist in the adapter above) did not stop any run: it does not apply
# no remote: the defaults are the local branches
r3="$tmp/r3"; mkrepo "$r3"; folder "$r3" 50-here 'Title: No remote'; land "$r3" "Merge $ITEM_NO_REMOTE" "Refs: ${HASH}$ITEM_NO_REMOTE"
run "$r3"; check "defaults, no origin remote" 0 "$rc"; want "defaults, no origin remote: the local branches" "50 No remote"
git -C "$r3" checkout -q main; git -C "$r3" merge -q --no-ff -m Release develop; git -C "$r3" checkout -q develop
run "$r3"; check "defaults, no remote, merged up" 0 "$rc"; want "defaults, no remote, merged up: nothing" ""
# the environments come from the adapter: other branch names
r4="$tmp/r4"; git init -q -b trunk "$r4"; git -C "$r4" config user.email t@example.com; git -C "$r4" config user.name t; git -C "$r4" config commit.gpgsign false
echo x >"$r4/f"; git -C "$r4" add f; git -C "$r4" commit -q -m first; git -C "$r4" checkout -q -b staging
folder "$r4" 60-renamed 'Title: Other branch names'; echo private/ >"$r4/.gitignore"; land "$r4" "Merge $ITEM_OTHER_BRANCHES" "Refs: ${HASH}$ITEM_OTHER_BRANCHES"
jq -n '{environments: {dev: {branch: "staging"}, prod: {branch: "trunk"}}}' >"$cfg"
run "$r4"; check "environments with other branch names" 0 "$rc"; want "dev staging, prod trunk" "60 Other branch names"

# ======================================================== 10: an XL parent ===============================================================================
unset AGENT_KIT_PROJECT
r5="$tmp/r5"; mkrepo "$r5"
folder "$r5" 20-big-thing 'Title: The big thing'
printf 'Spec: approved\n\n## Build order\n\n- %s first child (after nothing)\n- %s second child (after %s)\n' "$CHILD_A" "$CHILD_B" "$CHILD_A" >"$r5/private/features/20-big-thing/planning-handoff.md"
folder "$r5" 21-child-a 'Title: Child A'; printf 'Spec: approved\nParent: %s\n' "$XL_PARENT" >"$r5/private/features/21-child-a/planning-handoff.md"
folder "$r5" 22-child-b 'Title: Child B'; printf 'Spec: approved\nParent: %s\n' "$XL_PARENT" >"$r5/private/features/22-child-b/planning-handoff.md"
land "$r5" "Merge $CHILD_A" "Refs: ${HASH}$CHILD_A"
run "$r5" --dev develop --prod main; check "XL, one child of two landed" 0 "$rc"
want "XL with one child missing: the parent is not printed" "$CHILD_A Child A"
land "$r5" "Merge $CHILD_B" "Refs: ${HASH}$CHILD_B"
run "$r5" --dev develop --prod main; check "XL, both children landed" 0 "$rc"
want "XL with both children landed: the parent comes after them" "$(nl "$CHILD_A Child A" "$CHILD_B Child B" "$XL_PARENT The big thing")"
# a child released earlier sits under shipped/ and still counts
r6="$tmp/r6"; mkrepo "$r6"
folder "$r6" 20-big-thing; printf '## Build order\n\n- %s first child\n- %s second child\n' "$CHILD_A" "$CHILD_B" >"$r6/private/features/20-big-thing/planning-handoff.md"
folder "$r6" 22-child-b 'Title: Child B'; printf 'Parent: %s\n' "$XL_PARENT" >"$r6/private/features/22-child-b/planning-handoff.md"
mkdir -p "$r6/private/shipped/21-child-a"; printf 'Title: Child A\n' >"$r6/private/shipped/21-child-a/item.md"
land "$r6" "Merge $CHILD_B" "Refs: ${HASH}$CHILD_B"
run "$r6" --dev develop --prod main; check "XL, one child under shipped/" 0 "$rc"
want "XL, the other child shipped earlier: the parent follows the landed child, titled by its slug" "$(nl "$CHILD_B Child B" "$XL_PARENT big-thing")"
# a child neither landed nor under shipped/: no parent
rm -r "$r6/private/shipped/21-child-a"; mkdir -p "$r6/private/features/21-child-a"
run "$r6" --dev develop --prod main; check "XL, a child that has not landed" 0 "$rc"; want "XL, a child that has not landed: no parent" "$CHILD_B Child B"
# the parent is printed once, however many children landed
r7="$tmp/r7"; mkrepo "$r7"
folder "$r7" 20-big-thing 'Title: The big thing'; printf '## Build order\n\n- %s a\n- %s b\n- %s c\n' "$CHILD_A" "$CHILD_B" "$CHILD_C" >"$r7/private/features/20-big-thing/planning-handoff.md"
for c in "$CHILD_A" "$CHILD_B" "$CHILD_C"; do folder "$r7" "$c-c$c" "Title: C$c"; printf 'Parent: %s\n' "$XL_PARENT" >"$r7/private/features/$c-c$c/planning-handoff.md"; land "$r7" "Merge $c" "Refs: ${HASH}$c"; done
run "$r7" --dev develop --prod main; check "XL, three children" 0 "$rc"
want "XL, three children: the parent once, last" "$(nl "$CHILD_A C21" "$CHILD_B C22" "$CHILD_C C23" "$XL_PARENT The big thing")"
# With no tracker writes, an XL child has a local id and its own slices: 20.1 is a child, 20.1.1 its slice
r8="$tmp/r8"; mkrepo "$r8"
folder "$r8" 20-local-xl 'Title: Local XL'; printf '## Build order\n\n- %s first child\n- %s second child\n' "$LOCAL_CHILD_A" "$LOCAL_CHILD_B" >"$r8/private/features/20-local-xl/planning-handoff.md"
for c in "$LOCAL_CHILD_A" "$LOCAL_CHILD_B"; do folder "$r8" "$c-child" "Title: Child $c"; printf 'Parent: %s\n' "$XL_PARENT" >"$r8/private/features/$c-child/planning-handoff.md"; done
printf 'Slices: %s\nIntegration branch: feature/20.1-child\n' "$LOCAL_SLICE" >"$r8/private/features/20.1-child/playtest-handoff.md"
land "$r8" "Merge $LOCAL_CHILD_A" "Refs: $LOCAL_CHILD_A, $LOCAL_SLICE"; land "$r8" "Merge $LOCAL_CHILD_B" "Refs: $LOCAL_CHILD_B"
run "$r8" --dev develop --prod main; check "local ids for an XL's children" 0 "$rc"
want "local ids: children in order, the parent last, no slice 20.1.1" "$(nl "$LOCAL_CHILD_A Child $LOCAL_CHILD_A" "$LOCAL_CHILD_B Child $LOCAL_CHILD_B" "$XL_PARENT Local XL")"

# ======================================================== an XL parent whose build order is followed by another heading ===================
# The `## Build order` section ends at the next heading of any level. Bullets under `### Parallel sessions` (or `## Other`) are
# prose, not children: reading them as ids would make the parent wait for children that do not exist.
xlsection() {   # xlsection REPO HEADING: an XL parent 20 with landed children 21 and 22 and a section after the build order
  local d="$1" h="$2"; mkrepo "$d"
  folder "$d" 20-big-thing 'Title: The big thing'
  printf 'Spec: approved\n\n## Build order\n\n- %s first child (after nothing)\n- %s second child (after %s)\n\n%s\n\n- `/planning <child>` runs one child at a time\n- `landed-refs <child>` waits for a landing\n- `/build <child>` may run for several children\n' "$CHILD_A" "$CHILD_B" "$CHILD_A" "$h" \
    >"$d/private/features/20-big-thing/planning-handoff.md"
  for c in "$CHILD_A" "$CHILD_B"; do folder "$d" "$c-c$c" "Title: Child $c"; printf 'Parent: %s\n' "$XL_PARENT" >"$d/private/features/$c-c$c/planning-handoff.md"; land "$d" "Merge $c" "Refs: ${HASH}$c"; done
}
xlsection "$tmp/r10" "$MARK_H3 Parallel sessions"
run "$tmp/r10" --dev develop --prod main; check "XL, a $MARK_H3 heading after the build order" 0 "$rc"
want "XL, a $MARK_H3 heading after the build order: the parent follows its children" "$(nl "$CHILD_A Child $CHILD_A" "$CHILD_B Child $CHILD_B" "$XL_PARENT The big thing")"
xlsection "$tmp/r11" "$MARK_H2 Other"
run "$tmp/r11" --dev develop --prod main; check "XL, a $MARK_H2 heading after the build order" 0 "$rc"
want "XL, a $MARK_H2 heading after the build order: the parent follows its children" "$(nl "$CHILD_A Child $CHILD_A" "$CHILD_B Child $CHILD_B" "$XL_PARENT The big thing")"
xlsection "$tmp/r12" "$MARK_H4 Notes"
run "$tmp/r12" --dev develop --prod main; check "XL, a $MARK_H4 heading after the build order" 0 "$rc"
want "XL, a $MARK_H4 heading after the build order: the parent follows its children" "$(nl "$CHILD_A Child $CHILD_A" "$CHILD_B Child $CHILD_B" "$XL_PARENT The big thing")"

# ======================================================== the old file names are gone =====================================
# A folder written before the rename holds storyboard-handoff.md (Parent:, ## Build order) and final-cut-handoff.md (Slices:); neither is read.
r20="$tmp/r20"; mkrepo "$r20"
folder "$r20" 30-old-xl 'Title: Old XL'; printf '## Build order\n\n- %s first\n- %s second\n' "$OLD_CHILD_A" "$OLD_CHILD_B" >"$r20/private/features/30-old-xl/storyboard-handoff.md"
for c in "$OLD_CHILD_A" "$OLD_CHILD_B"; do folder "$r20" "$c-c$c" "Title: Child $c"; printf 'Parent: %s\n' "$OLD_PARENT" >"$r20/private/features/$c-c$c/storyboard-handoff.md"; land "$r20" "Merge $c" "Refs: ${HASH}$c"; done
run "$r20" --dev develop --prod main; check "old file names: two children of an XL parent" 0 "$rc"
want "old file names: the parent is not added (Parent: and Build order in storyboard-handoff.md are not read)" "$(nl "$OLD_CHILD_A Child $OLD_CHILD_A" "$OLD_CHILD_B Child $OLD_CHILD_B")"
r21="$tmp/r21"; mkrepo "$r21"
folder "$r21" 40-old-item 'Title: Old item'; folder "$r21" 41-old-slice 'Title: A slice'
printf 'Integration branch: feature/40-old-item\nHead: 0000000000000000000000000000000000000000\nSlices: %s%s\nManual check: none (docs)\n' "$HASH" "$OLD_SLICE" >"$r21/private/features/40-old-item/final-cut-handoff.md"
land "$r21" "Merge $OLD_ITEM" "Refs: ${HASH}$OLD_ITEM, ${HASH}$OLD_SLICE"
run "$r21" --dev develop --prod main; check "old file names: a slice listed in final-cut-handoff.md" 0 "$rc"
want "old file names: the slice is not left out (Slices: in final-cut-handoff.md is not read)" "$(nl "$OLD_ITEM Old item" "$OLD_SLICE A slice")"
# both names: the new file decides (the old one lists no slice, the new one lists #41)
printf 'Integration branch: feature/40-old-item\nHead: 0000000000000000000000000000000000000000\nManual check: none (docs)\n' >"$r21/private/features/40-old-item/final-cut-handoff.md"
printf 'Integration branch: feature/40-old-item\nHead: 0000000000000000000000000000000000000000\nSlices: %s%s\nManual check: none (docs)\n' "$HASH" "$OLD_SLICE" >"$r21/private/features/40-old-item/playtest-handoff.md"
run "$r21" --dev develop --prod main; check "both handoff names" 0 "$rc"
want "both handoff names: the new file's Slices line decides" "40 Old item"

# ======================================================== one id, several handoff folders ================================================
# 3-a/ and 3-b/ both match id 3: the tool cannot say which one is the item, so it stops (exit 2) and names the id. It never
# prints `3 (no handoff folder)`, which would say there is no folder at all.
r9="$tmp/r9"; mkrepo "$r9"; folder "$r9" 3-a 'Title: First folder'; folder "$r9" 3-b 'Title: Second folder'
folder "$r9" 4-fine 'Title: A fine item'
land "$r9" "Merge $FINE_ITEM" "Refs: ${HASH}$FINE_ITEM"; land "$r9" "Merge $DUP_ID" "Refs: ${HASH}$DUP_ID"
run "$r9" --dev develop --prod main; check "one id, two handoff folders" "$EXIT_USAGE" "$rc"
grep -Eq "(^|[^0-9A-Za-z._-])${DUP_ID}([^0-9A-Za-z._-]|\$)" <<<"$err" || { echo "  two folders for $DUP_ID: the message does not name id $DUP_ID: $err"; fails=$((fails+1)); }
lacks "two folders for 3: no '(no handoff folder)' line" "(no handoff folder)" "$out$err"
runo "$r9" --dev develop --prod main; lacks "two folders for 3: nothing wrong on stdout" "(no handoff folder)" "$out"

# ======================================================== landings behind a merge commit ==============================================================
# A host that puts a merge commit on top of the squash leaves only the merge on the dev line; the squash commit with `Refs:` is its
# second parent. It counts when it is the one commit the merge brought in and its subject ends with the task id suffix. A plan-only
# commit without the suffix does not: its item is not built.
readonly ITEM_MG_FIRST=70
readonly ITEM_MG_PLAN=71
readonly ITEM_MG_SECOND=72
readonly ITEM_MG_DIRECT=73
readonly ITEM_MG_SEVERAL=74
readonly KEY_MG=ENG-42
mgland() {   # mgland REPO BRANCH SUBJECT TRAILER: one commit on a branch from develop, merged with a merge commit that has no trailer
  local d="$1" b="$2"
  git -C "$d" checkout -q -b "$b" develop
  git -C "$d" commit -q --allow-empty -m "$3" -m "$4"
  git -C "$d" checkout -q develop
  git -C "$d" merge -q --no-ff -m "Merge branch '$b' into 'develop'" "$b"
}
r30="$tmp/r30"; mkrepo "$r30"
folder "$r30" 70-first-thing 'Title: First thing'; folder "$r30" 71-plan-only 'Title: Plan only'; folder "$r30" 72-second-thing 'Title: Second thing'
folder "$r30" 73-direct 'Title: Direct'; folder "$r30" "$KEY_MG-key" 'Title: A key'; folder "$r30" 74-several 'Title: Several'
mgland "$r30" chore/70-first "feat: first thing (${HASH}$ITEM_MG_FIRST)" "Refs: ${HASH}$ITEM_MG_FIRST"
mgland "$r30" chore/71-plan "docs(spec): plan the item" "Refs: $ITEM_MG_PLAN"
land "$r30" "feat: direct (${HASH}$ITEM_MG_DIRECT)" "Refs: ${HASH}$ITEM_MG_DIRECT"
mgland "$r30" chore/72-second "feat: second thing (${HASH}$ITEM_MG_SECOND)" "Refs: ${HASH}$ITEM_MG_SECOND"
git -C "$r30" checkout -q -b chore/74-several develop
land "$r30" "feat: part one (${HASH}$ITEM_MG_SEVERAL)" "Refs: ${HASH}$ITEM_MG_SEVERAL"; land "$r30" "feat: part two (${HASH}$ITEM_MG_SEVERAL)" "Refs: ${HASH}$ITEM_MG_SEVERAL"
git -C "$r30" checkout -q develop; git -C "$r30" merge -q --no-ff -m "Merge branch 'chore/74-several' into 'develop'" chore/74-several
mgland "$r30" chore/eng-42 "fix: reject empty names ($KEY_MG)" "Refs: $KEY_MG"
land "$r30" "fix: follow-up for the first thing" "Refs: ${HASH}$ITEM_MG_FIRST"
run "$r30" --dev develop --prod main; check "squash landings behind merge commits" 0 "$rc"
want "listed in the order they landed, once each; the plan-only branch and the several-commit branch are left out" "$(nl "$ITEM_MG_FIRST First thing" "$ITEM_MG_DIRECT Direct" "$ITEM_MG_SECOND Second thing" "$KEY_MG A key")"
lacks "the plan-only item is not listed" "Plan only" "$out"
git -C "$r30" checkout -q main; git -C "$r30" merge -q --no-ff -m "Release" develop; git -C "$r30" checkout -q develop
run "$r30" --dev develop --prod main; check "after the release" 0 "$rc"; want "after the release: nothing ships" ""

# ======================================================== entries that give no id are reported on stderr ==================================
# A merge counts only as one squash commit with `Refs:` behind it. Every other entry on the dev line is named on stderr, so a
# finished item is not left open without anyone knowing. Id 0 means "no item": never listed, never reported.
readonly ID_SEVERAL=80
readonly KEY_UNTRAILED=ENG-7
readonly ID_SUBJECT=81
readonly ID_COUNTED=82
readonly PR_MERGE_ID=83
readonly CLOSE_STEP=10
branch_merge() {   # branch_merge REPO BRANCH SUBJECT...: a commit per subject on BRANCH, then a merge commit into develop
  local d="$1" b="$2" m; shift "$SHIFT_DIR_AND_NAME"
  git -C "$d" checkout -q -b "$b" develop
  for m in "$@"; do git -C "$d" commit -q --allow-empty -m "$m"; done
  git -C "$d" checkout -q develop
  git -C "$d" merge -q --no-ff -m "Merge branch '$b' into 'develop'" "$b"
}
short() { git -C "$1" log -1 --format=%h "$2"; }
reported() {   # reported LABEL REPO REV SUBJECT [ID]: exactly one stderr line, with the short sha, the subject and the suggested id
  local line want
  line="$(grep -F -- "$(short "$2" "$3") " <<<"$err")"
  want="release-items: no item id: $(short "$2" "$3") $4"
  [ -z "${5:-}" ] || want="$want (suggests $5)"
  check "$1" "$want" "$line"
}
r40="$tmp/r40"; mkrepo "$r40"
branch_merge "$r40" feat/80-several "feat: part one" "feat: part two"; several="$(git -C "$r40" rev-parse HEAD)"
branch_merge "$r40" "feat/$KEY_UNTRAILED-untrailed" "fix: no trailer"; untrailed="$(git -C "$r40" rev-parse HEAD)"
land "$r40" "fix: direct with no trailer (${HASH}$ID_SUBJECT)"; direct="$(git -C "$r40" rev-parse HEAD)"
land "$r40" "docs: tidy up"; plain="$(git -C "$r40" rev-parse HEAD)"
branch_merge "$r40" feat/0-banner "feat: banner one" "feat: banner two"; zero_merge="$(git -C "$r40" rev-parse HEAD)"
land "$r40" "chore: nothing to track" "Refs: ${HASH}0"; zero_ref="$(git -C "$r40" rev-parse HEAD)"
git -C "$r40" checkout -q -b feat/82-counted develop; land "$r40" "feat: counted (${HASH}$ID_COUNTED)" "Refs: ${HASH}$ID_COUNTED"
git -C "$r40" checkout -q develop; git -C "$r40" merge -q --no-ff -m "Merge branch 'feat/82-counted' into 'develop'" feat/82-counted; counted="$(git -C "$r40" rev-parse HEAD)"
git -C "$r40" checkout -q -b pr develop; land "$r40" "feat: from a pull request"; git -C "$r40" checkout -q develop
git -C "$r40" merge -q --no-ff -m "Merge pull request ${HASH}12 from owner/feat/$PR_MERGE_ID-thing" pr; pull="$(git -C "$r40" rev-parse HEAD)"
run "$r40" --dev develop --prod main; check "entries with no id: exit code" 0 "$rc"
want "entries with no id: stdout holds only the counted item" "$ID_COUNTED (no handoff folder)"
reported "a several-commit branch" "$r40" "$several" "Merge branch 'feat/80-several' into 'develop'" "$ID_SEVERAL"
reported "a squash with no trailer, a tracker key" "$r40" "$untrailed" "Merge branch 'feat/$KEY_UNTRAILED-untrailed' into 'develop'" "$KEY_UNTRAILED"
reported "a direct commit, id from the subject" "$r40" "$direct" "fix: direct with no trailer (${HASH}$ID_SUBJECT)" "$ID_SUBJECT"
reported "a commit that suggests no id" "$r40" "$plain" "docs: tidy up"
reported "a pull request merge" "$r40" "$pull" "Merge pull request ${HASH}12 from owner/feat/$PR_MERGE_ID-thing" "$PR_MERGE_ID"
lacks "a 0 branch is not reported" "$(short "$r40" "$zero_merge")" "$err"
lacks "a commit with Refs: ${HASH}0 is not reported" "$(short "$r40" "$zero_ref")" "$err"
lacks "the merge of a squash that counted is not reported" "$(short "$r40" "$counted")" "$err"
# nothing counted at all: the report still comes
r41="$tmp/r41"; mkrepo "$r41"; branch_merge "$r41" feat/80-several "feat: one" "feat: two"
run "$r41" --dev develop --prod main; check "nothing counted: exit code" 0 "$rc"; want "nothing counted: no stdout" ""
reported "nothing counted: still reported" "$r41" HEAD "Merge branch 'feat/80-several' into 'develop'" "$ID_SEVERAL"
# id 0 is no item, wherever it is written
r42="$tmp/r42"; mkrepo "$r42"; land "$r42" "Merge 0" "Refs: ${HASH}0, ${HASH}$ID_COUNTED"
run "$r42" --dev develop --prod main; check "id 0: exit code" 0 "$rc"; want "id 0 is never listed" "$ID_COUNTED (no handoff folder)"

# ======================================================== one merge of several commits can hide several items ================================
# every id in the branch names, subjects and trailers of the commits a merge brings in is suggested, the listed ones marked so
r43="$tmp/r43"; mkrepo "$r43"
land "$r43" "feat: listed already (LAN-105)" "Refs: LAN-105"
git -C "$r43" checkout -q -b feat/LAN-108-big develop
land "$r43" "docs: record a decision" "Refs: LAN-106"
land "$r43" "test: cover LAN-119 and LAN-120, after LAN-105"
git -C "$r43" checkout -q -b feat/110-inner
land "$r43" "fix: see ${HASH}25, not pull request ${HASH}7" "Refs: ${HASH}0"
git -C "$r43" checkout -q feat/LAN-108-big; git -C "$r43" merge -q --no-ff -m "Merge branch 'feat/110-inner' into feat/LAN-108-big" feat/110-inner
git -C "$r43" checkout -q develop; git -C "$r43" merge -q --no-ff -m "Merge branch 'feat/LAN-108-big' into 'develop'" feat/LAN-108-big
run "$r43" --dev develop --prod main; check "several ids in one merge: exit code" 0 "$rc"
want "several ids in one merge: stdout holds only the counted item" "LAN-105 (no handoff folder)"
reported "several ids in one merge" "$r43" HEAD "Merge branch 'feat/LAN-108-big' into 'develop'" \
  "LAN-108, 25, 110, LAN-105 (already listed), LAN-106, LAN-119, LAN-120"
# a suggested id that is listed is marked, in a merge of one commit and a direct commit too
land "$r43" "docs: more on it (LAN-105)"
run "$r43" --dev develop --prod main
reported "a listed id on a direct commit" "$r43" HEAD "docs: more on it (LAN-105)" "LAN-105 (already listed)"

# ======================================================== a trailer that is only partly readable ===========================================
r44="$tmp/r44"; mkrepo "$r44"
land "$r44" "feat: three at once" "Refs: ${HASH}25, ${HASH}26 ${HASH}27"; partly="$(git -C "$r44" rev-parse HEAD)"
land "$r44" "feat: two with a space" "Refs: 28 29"; none="$(git -C "$r44" rev-parse HEAD)"
run "$r44" --dev develop --prod main; check "unreadable trailer: exit code" 0 "$rc"
want "unreadable trailer: the readable id is listed, no id is made up" "25 (no handoff folder)"
check "a partly unreadable trailer is shown" "release-items: unreadable Refs: $(short "$r44" "$partly") feat: three at once (Refs: ${HASH}25, ${HASH}26 ${HASH}27)" "$(grep -F -- "$(short "$r44" "$partly") " <<<"$err")"
check "a wholly unreadable trailer is shown, once" "release-items: unreadable Refs: $(short "$r44" "$none") feat: two with a space (Refs: 28 29)" "$(grep -F -- "$(short "$r44" "$none") " <<<"$err")"

# ======================================================== --help prints the header only ====================================================
run "$r1" --help; check "--help: exit code" 0 "$rc"
check "--help ends with the header's last line" "Adapter: agent-kit.json (see docs/project-adapter.md)." "$(tail -n 1 <<<"$out" | sed 's/^ *//')"
lacks "--help prints no code" "pipefail" "$out"

# ======================================================== the release skill settles them and reads the writes back ======================
skill="$(cat "$src/kit/skills/release/SKILL.md")"
step1="$(grep '^1\. ' <<<"$skill")"; step10="$(grep "^$CLOSE_STEP\\. " <<<"$skill")"
contains "step 1: the stderr lines" "no item id:" "$step1"
contains "step 1: how each is settled" "ships: add it" "$step1"
contains "step 1: the other answer" "not an item" "$step1"
contains "step 1: unsettled ones go to the owner" "unsettled" "$step1"
contains "step 10: read back with show" "tracker.show" "$step10"
contains "step 10: report what is not closed" "not closed" "$step10"
contains "step 10: a show with no state is not guessed" "state not shown, check by hand" "$step10"
contains "step 1: each suggested id on its own" "each suggested id on its own" "$step1"
contains "step 1: the unreadable trailer lines" "unreadable Refs:" "$step1"

# ======================================================== bad input ================================================================================================
run "$r1" --dev no-such-branch --prod main; check "--dev does not resolve" "$EXIT_USAGE" "$rc"; contains "--dev: names the ref" "no-such-branch" "$err"
run "$r1" --dev develop --prod no-such-branch; check "--prod does not resolve" "$EXIT_USAGE" "$rc"; contains "--prod: names the ref" "no-such-branch" "$err"
runo "$r1" --dev no-such-branch --prod main; [ -z "$out" ] || { echo "  a bad ref prints on stdout: $out"; fails=$((fails+1)); }
run "$r1" --bogus; check "unknown option" "$EXIT_USAGE" "$rc"
run "$tmp" ; check "outside a git worktree" "$EXIT_USAGE" "$rc"

# ======================================================== an XL child that is released and no longer in shipped/ =======================
rx="$tmp/released-child"; mkrepo "$rx"
folder "$rx" 20-big-thing 'Title: The big thing'
printf '## Build order\n\n- %s first child\n- %s second child\n' "$CHILD_A" "$CHILD_B" >"$rx/private/features/20-big-thing/planning-handoff.md"
land "$rx" "Merge $CHILD_A" "Refs: ${HASH}$CHILD_A"
git -C "$rx" checkout -q main; git -C "$rx" merge -q --no-ff -m Release develop; git -C "$rx" checkout -q develop
folder "$rx" 22-child-b 'Title: Child B'; printf 'Parent: %s\n' "$XL_PARENT" >"$rx/private/features/22-child-b/planning-handoff.md"
land "$rx" "Merge $CHILD_B" "Refs: ${HASH}$CHILD_B"
run "$rx" --dev develop --prod main; check "XL, a released child with no record left" 0 "$rc"
want "XL, a released child with no record left: the parent follows" "$(nl "$CHILD_B Child B" "$XL_PARENT The big thing")"

exit "$fails"
