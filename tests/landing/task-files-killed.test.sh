#!/usr/bin/env bash
# kit/bin/landing/task-files when the holding folder takes nothing or a run is killed half way, its time budget, a one-branch project,
# reverts, links and local children.
# Fixture repos, ids, files and dates are made up; every run has its own HOME, holding folder, settings and logs.
# reads: kit/bin/gates/may-merge kit/bin/gates/playtest-verdict kit/bin/landing/handoff-archive kit/bin/landing/release-items kit/bin/stages/tracker-moment
# shellcheck source=tests/setup/task-files.sh
source "$(dirname "$0")/../setup/task-files.sh"

# ============================================================ held cannot take a folder (B2) ================================================
mkrepo h
land "$I_OK" "$(days "$AGE_LANDING")"; d="$feat/$I_OK-ok"; mk "$d" "$(days "$AGE_FILES")"; whole="$(snap "$d")"
echo file >"$tmp/a-file"
AGENT_KIT_HELD="$tmp/a-file/held" run sweep; check "held cannot take it" 0 "$rc"; same "and nothing is printed" "" "$out$err"
same "the folder is whole and in its place" "$whole" "$(snap "$d")"
AGENT_KIT_HELD="$tmp/a-file/held" run landed "$I_OK"; same "landed with no holding folder loses nothing" "$whole" "$(snap "$d")"
check "landed with no holding folder" 1 "$rc"; same "...nothing on stdout" "" "$out"; same "...one line on stderr" 1 "$(grep -c . <<<"$err")"
same "...no dot folder is left" "" "$(find "$feat" -mindepth 1 -maxdepth 1 -name '.*')"
run sweep; cleaned "the next run, with a holding folder" "$d"

# ============================================================ a run killed half way (B3, R4, R6) ============================================
nodots() { same "$1: no dot folder is left" "" "$(find "$feat" -mindepth 1 -maxdepth 1 -name '.*')"; }   # nodots LABEL
# held_text CONTENT: some file in the holding folder is exactly CONTENT, whatever path it came from.
held_text() {
  local f
  while IFS= read -r f; do [ "$(cat "$f" 2>/dev/null)" != "$1" ] || return 0; done < <(find "$AGENT_KIT_HELD" -type f 2>/dev/null)
  return 1
}
# in_place_or_held LABEL DIR FILES: every file of the list is in DIR, or in the holding folder under its path in DIR.
in_place_or_held() {
  local f
  for f in $3; do
    [ -f "$2/${f#./}" ] || held_find "$2/${f#./}" >/dev/null || { echo "  $1: ${f#./} is neither in the folder nor held under its path"; fails=$((fails+1)); }
  done
}
# all_back LABEL DIR SNAP: every line of SNAP (a file and its checksum) is in DIR again.
all_back() {
  local line now
  now="$(snap "$2")"
  while IFS= read -r line; do
    grep -qxF -- "$line" <<<"$now" || { echo "  $1: ${line%% *} is not back as it was"; fails=$((fails+1)); }
  done <<<"$3"
}
mkrepo k
land "$I_KILL_A" "$(days "$AGE_LANDING")"; land "$I_KILL_B" "$(days "$AGE_LANDING")"
mk "$feat/$I_KILL_A-a" "$(days "$AGE_FILES")"
# (a) a kept copy was being prepared, the folder is still there
mkdir -p "$feat/.$I_KILL_A-a.cleaning"; echo "half written" >"$feat/.$I_KILL_A-a.cleaning/item.md"
# (b) the folder is renamed out of the way, the kept copy is not yet in its place
d="$feat/$I_KILL_B-b"; mk "$d" "$(days "$AGE_FILES")"; b_files="$(files "$d")"; b_before="$(snap "$d")"
mkdir -p "$feat/.$I_KILL_B-b.cleaning"; cp -p "$d/item.md" "$d/playtest.md" "$feat/.$I_KILL_B-b.cleaning/"
mv "$d" "$feat/.$I_KILL_B-b.going"
# (c) a restore was killed: the present folder waits under its dot name
mk "$feat/.$I_KILL_C-c.live" "$(days "$AGE_FILES")"
# (d) the same, with a folder already brought back
mkdir -p "$feat/.$I_KILL_D-d.live" "$feat/$I_KILL_D-d"
echo newer >"$feat/.$I_KILL_D-d.live/item.md"; echo only-live >"$feat/.$I_KILL_D-d.live/live.md"
echo older >"$feat/$I_KILL_D-d/item.md"; echo only-there >"$feat/$I_KILL_D-d/there.md"
run sweep; check "the run after a killed one" 0 "$rc"; same "it says nothing" "" "$out$err"
absent "(a) the leftover is gone" "$feat/.$I_KILL_A-a.cleaning"
held_text "half written" || { echo "  (a) the leftover copy was deleted instead of held"; fails=$((fails+1)); }
same "(a) item.md is the real one" "$(printf 'Title: %s\nSize: S' "$I_KILL_A-a")" "$(cat "$feat/$I_KILL_A-a/item.md" 2>/dev/null)"
if [ ! -f "$feat/$I_KILL_A-a/brief.md" ]; then held_has "(a) the brief is not lost" "$feat/$I_KILL_A-a/brief.md" "brief of $I_KILL_A-a"; fi
absent "(b) no kept copy is left" "$feat/.$I_KILL_B-b.cleaning"; absent "(b) the renamed folder is finished" "$feat/.$I_KILL_B-b.going"
exists "(b) the kept copy is in its place" "$feat/$I_KILL_B-b/item.md"; exists "(b) with playtest.md" "$feat/$I_KILL_B-b/playtest.md"
in_place_or_held "(b)" "$feat/$I_KILL_B-b" "$b_files"
run restore "$I_KILL_B"; check "(b) restore" 0 "$rc"; all_back "(b) after restore" "$feat/$I_KILL_B-b" "$b_before"
absent "(c) no dot folder is left" "$feat/.$I_KILL_C-c.live"
same "(c) the folder is back" "./brief.md ./item.md ./playtest.md ./proof/shot.png ./review-1.md " "$(files "$feat/$I_KILL_C-c")"
absent "(d) no dot folder is left" "$feat/.$I_KILL_D-d.live"
same "(d) files of both" "./item.md ./live.md ./there.md " "$(files "$feat/$I_KILL_D-d")"
same "(d) the waiting files win" newer "$(cat "$feat/$I_KILL_D-d/item.md" 2>/dev/null)"

# ============================================================ the time budget (B5) ==========================================================
mkrepo t
ids=""; n=1
while [ "$n" -le "$BUDGET_ITEMS" ]; do ids="$ids${ids:+, }#$n"; n=$((n + 1)); done
commit_file "$(days "$AGE_LANDING")" src/many.txt "feat: many" "Refs: $ids"
n=1; while [ "$n" -le "$BUDGET_ITEMS" ]; do mk "$feat/$n-x" "$(days "$AGE_FILES")"; n=$((n + 1)); done
done_count() { find "$feat" -name cleanup.md | wc -l | tr -d ' '; }
n=1
while [ "$n" -le "$BUDGET_ITEMS" ]; do
  AGENT_KIT_TASK_FILES_SECONDS=0 run sweep; check "budget 0, run $n" 0 "$rc"
  same "budget 0: one folder for each run (run $n)" "$n" "$(done_count)"; n=$((n + 1))
done

mkrepo big
ids=""; n="$BIG_FIRST"
while [ "$n" -lt $(( BIG_FIRST + BIG_COUNT )) ]; do
  ids="$ids${ids:+, }#$n"; mkdir -p "$feat/$n-x"
  printf 'Title: x\n' >"$feat/$n-x/item.md"; printf 'Verdict: ready\n' >"$feat/$n-x/playtest.md"; echo brief >"$feat/$n-x/brief.md"
  n=$((n + 1))
done
stamp "$(days "$AGE_FILES")" "$feat"
commit_file "$(days "$AGE_LANDING")" src/many.txt "feat: many" "Refs: $ids"
unset AGENT_KIT_TASK_FILES_SECONDS
start="$(date +%s)"; run sweep; took=$(( $(date +%s) - start )); check "200 folders, one run" 0 "$rc"
[ "$took" -le "$BIG_MAX_SECONDS" ] || { echo "  200 folders: one run took ${took}s"; fails=$((fails+1)); }
[ "$(done_count)" -gt 0 ] || { echo "  200 folders: the first run cleaned none"; fails=$((fails+1)); }
# Later runs go on from there. Each folder costs the same, so they get $BIG_LEFT of the rest, and a budget too short for all of those.
n=0
for d in "$feat"/*/; do
  [ ! -e "${d}cleanup.md" ] || continue
  n=$((n + 1)); [ "$n" -le "$BIG_LEFT" ] || rm -r "$d"
done
all="$(find "$feat" -mindepth 1 -maxdepth 1 -name '*-x' | wc -l | tr -d ' ')"
[ "$(done_count)" -lt "$all" ] || { echo "  200 folders: the first run left none, so no later run is tested"; fails=$((fails+1)); }
export AGENT_KIT_TASK_FILES_SECONDS="$SHORT_BUDGET"
prev=0   # a slow computer cleans few folders in one run, but never none
while [ "$(done_count)" -lt "$all" ] && [ "$(done_count)" -gt "$prev" ]; do prev="$(done_count)"; run sweep; done
same "repeated runs clean them all" "$all" "$(done_count)"
export AGENT_KIT_TASK_FILES_SECONDS="$ALL_BUDGET"

# (e) the kept copy is in its place, the renamed folder is not held yet; (f) the move to another disk stopped half way: the
# holding folder has the whole folder, and the renamed one has lost a file already
mkrepo kg
land "$I_KILL_E" "$(days "$AGE_LANDING")"; land "$I_KILL_F" "$(days "$AGE_LANDING")"
kept_copy() {   # kept_copy DIR FROM: the folder a clean leaves, made of the files in FROM
  mkdir -p "$1"; cp -p "$2/item.md" "$2/playtest.md" "$1/"
  printf 'State: landed %s %s\n' "$(landing_sha "$I_KILL_E")" "$NOW" >"$1/cleanup.md"
}
e="$feat/$I_KILL_E-e"; mk "$e" "$(days "$AGE_FILES")"; e_files="$(files "$e")"; e_before="$(snap "$e")"
mv "$e" "$feat/.$I_KILL_E-e.going"; kept_copy "$e" "$feat/.$I_KILL_E-e.going"
h="$feat/$I_KILL_F-f"; mk "$h" "$(days "$AGE_FILES")"; h_files="$(files "$h")"; h_before="$(snap "$h")"
cp -pR "$h" "$feat/.$I_KILL_F-f.going"
"$src/kit/bin/stages/held" put --keep "$HELD_KEEP_DAYS" "$h" >/dev/null
kept_copy "$h" "$feat/.$I_KILL_F-f.going"; rm "$feat/.$I_KILL_F-f.going/item.md"
run sweep; check "the run after a kill behind the rename" 0 "$rc"; same "behind the rename: silent" "" "$out$err"
nodots "behind the rename"
in_place_or_held "(e)" "$e" "$e_files"; in_place_or_held "(f)" "$h" "$h_files"
run restore "$I_KILL_E"; check "(e) restore" 0 "$rc"; all_back "(e) after restore" "$e" "$e_before"
run restore "$I_KILL_F"; check "(f) restore" 0 "$rc"; all_back "(f) after restore" "$h" "$h_before"

# (g) a move to shipped/ was killed: the record is in its place, the renamed folder is not held yet
mkrepo kh
land "$I_KILL_G" "$(days "$AGE_OLD_LANDING")"; release "$(days "$AGE_MID_RELEASE")"
d="$feat/$I_KILL_G-g"; mk "$d" "$(days "$AGE_OLD_FILES")"; g_files="$(files "$d")"; g_before="$(snap "$d")"
mkdir -p "$shipped/$I_KILL_G-g"; cp -p "$d/item.md" "$d/playtest.md" "$shipped/$I_KILL_G-g/"
mv "$d" "$feat/.$I_KILL_G-g.going"
run sweep; check "(g) the run after a killed archive" 0 "$rc"
nodots "(g)"; absent "(g) nothing is left in features/" "$d"; exists "(g) the record stays" "$shipped/$I_KILL_G-g/item.md"
in_place_or_held "(g)" "$d" "$g_files"
run restore "$I_KILL_G"; check "(g) restore" 0 "$rc"; all_back "(g) after restore" "$d" "$g_before"

# a released folder that the holding folder cannot take: whole, in features/, and no record
mkrepo ha
land "$I_OK" "$(days "$AGE_OLD_LANDING")"; release "$(days "$AGE_MID_RELEASE")"
d="$feat/$I_OK-ok"; mk "$d" "$(days "$AGE_OLD_FILES")"; whole="$(snap "$d")"
AGENT_KIT_HELD="$tmp/a-file/held" run sweep; check "held cannot take a released folder" 0 "$rc"
same "released, held fails: the folder is whole and in its place" "$whole" "$(snap "$d")"
absent "released, held fails: no record" "$shipped/$I_OK-ok"; nodots "released, held fails"

# (R6) the owner's own dot folders, with no item id in the name, are nobody's leftover
mkrepo ow
land "$I_OK" "$(days "$AGE_LANDING")"; mk "$feat/$I_OK-ok" "$(days "$AGE_FILES")"
for n in .notes.cleaning .notes.live .notes.going .ideas.cleaning ideas; do mkdir -p "$feat/$n"; echo "mine $n" >"$feat/$n/mine.md"; done
owner_dots() { for n in .notes.cleaning .notes.live .notes.going .ideas.cleaning ideas; do echo "$n"; snap "$feat/$n"; done; files "$feat/notes"; }
mine="$(owner_dots)"
run sweep; check "owner's dot folders: sweep" 0 "$rc"; same "sweep leaves them alone" "$mine" "$(owner_dots)"
run landed "$I_OK"; same "landed leaves them alone" "$mine" "$(owner_dots)"
run restore "$I_OK"; check "owner's dot folders: restore" 0 "$rc"; same "restore leaves them alone" "$mine" "$(owner_dots)"

# ============================================================ a planned or unready item on a one-branch project (R1) ========================
mkrepo ob '{}'; g checkout -q main
plan_commit() { commit_file "$2" "docs/plan-$1.md" "docs(plan): plan item $1" "Refs: #$1"; }   # plan_commit ID EPOCH
planned() {   # planned DIR EPOCH: the folder of a planned M item, no playtest.md
  mk "$1" "$2" none
  printf 'Title: %s\nSize: M\n' "${1##*/}" >"$1/item.md"; printf 'Spec: approved\n' >"$1/planning-handoff.md"; stamp "$2" "$1"
}
plan_commit "$I_PLAN_OLD" "$(days "$AGE_NOVERDICT_LANDING")"
land "$I_BARE_OLD" "$(days "$AGE_NOVERDICT_LANDING")"; land "$I_BARE_TOUCHED" "$(days "$AGE_NOVERDICT_LANDING")"
plan_commit "$I_PLAN_YOUNG" "$(days "$AGE_LANDING")"
land "$I_UNREADY" "$(days "$AGE_LANDING")"; land "$I_DONE" "$(days "$AGE_LANDING")"
planned "$feat/$I_PLAN_OLD-planold" "$(days "$AGE_NOVERDICT_FILES")"
planned "$feat/$I_PLAN_YOUNG-planyoung" "$(days "$AGE_FILES")"
mk "$feat/$I_BARE_OLD-bare" "$(days "$AGE_NOVERDICT_FILES")" none
mk "$feat/$I_BARE_TOUCHED-touched" "$(days "$AGE_FILES")" none
mk "$feat/$I_UNREADY-unready" "$(days "$AGE_FILES")" "not ready"
mk "$feat/$I_DONE-done" "$(days "$AGE_FILES")"
stay=("$I_PLAN_OLD-planold" "$I_PLAN_YOUNG-planyoung" "$I_BARE_TOUCHED-touched" "$I_UNREADY-unready")
stay_before=(); i=0
for n in "${stay[@]}"; do stay_before[i]="$(snap "$feat/$n")"; i=$((i + 1)); done
run sweep --dry-run; dry="$out"
for n in "${stay[@]}"; do kept "one branch, not finished" "features/$n"; done
run sweep; check "one branch: sweep" 0 "$rc"; i=0
for n in "${stay[@]}"; do
  same "one branch: $n stays as it was" "${stay_before[i]}" "$(snap "$feat/$n")"; absent "one branch: $n has no record" "$shipped/$n"; i=$((i + 1))
done
for n in "$I_DONE-done" "$I_BARE_OLD-bare"; do
  exists "one branch: $n is archived" "$shipped/$n"; absent "one branch: $n leaves features/" "$feat/$n"
done

# ============================================================ a revert that names the item is no landing (R3) ==============================
mkrepo rv
land "$I_UNDO_BODY" "$(days "$AGE_LANDING")"; land "$I_UNDO_TRAILER" "$(days "$AGE_LANDING")"
full="$(g log --format=%H --grep="^feat: item $I_UNDO_BODY\$" -n 1)"
echo undo >>"$repo/src/$I_UNDO_BODY.txt"; g add -A
at "$(days "$AGE_UNDO")" g commit -q -m "fix: undo" -m "This reverts commit $full." -m "Refs: #$I_UNDO_BODY"
commit_file "$(days "$AGE_UNDO")" src/undo.txt "fix: undo again" "Refs: #$I_UNDO_TRAILER
Reverts: #$I_UNDO_TRAILER"
for n in "$I_UNDO_BODY-body" "$I_UNDO_TRAILER-trailer"; do mk "$feat/$n" "$(days "$AGE_FILES")"; done
before="$(snap "$repo/private")"
run sweep --dry-run; dry="$out"
kept "a revert with Refs: and a 'This reverts commit' line" "features/$I_UNDO_BODY-body"
kept "a revert with Refs: and a Reverts trailer" "features/$I_UNDO_TRAILER-trailer"
run sweep; check "reverts with Refs: sweep" 0 "$rc"; same "reverts with Refs: both folders stay" "$before" "$(snap "$repo/private")"
refused "a revert that names the item in Refs:" "$I_UNDO_BODY"
refused "a revert with Refs: and Reverts:" "$I_UNDO_TRAILER"

# ============================================================ task files behind a link stay (R5) ============================================
linked() {   # linked NAME PATH: a repo whose PATH (below the repo) is a link to a folder outside it
  mkrepo "$1"
  echo private >>"$repo/.git/info/exclude"
  land "$I_OK" "$(days "$AGE_LANDING")"; land "$I_OLD" "$(days "$AGE_LANDING")"
  outside="$tmp/outside-$1"
  mk "$feat/$I_OK-ok" "$(days "$AGE_FILES")"; mkdir -p "$shipped"
  mv "$repo/$2" "$outside"; ln -s "$outside" "$repo/$2"
}
for pair in "lp:private" "lf:private/features"; do
  linked "${pair%%:*}" "${pair#*:}"; where="${pair#*:} is a link"
  before="$(snap "$outside")"; count="$(held_count)"
  run sweep; check "$where: sweep" 0 "$rc"; same "$where: sweep changes nothing" "$before" "$(snap "$outside")"
  run landed "$I_OK"; check "$where: landed refuses" 1 "$rc"; same "$where: landed changes nothing" "$before" "$(snap "$outside")"
  run restore "$I_OK"; same "$where: restore changes nothing" "$before" "$(snap "$outside")"
  same "$where: nothing held" "$count" "$(held_count)"
  [ -L "$repo/${pair#*:}" ] || { echo "  $where: the link was replaced"; fails=$((fails+1)); }
done

# ============================================================ a local child such as 304.1 (R7) ==============================================
mkrepo dot
land "$I_CHILD" "$(days "$AGE_LANDING")"
mk "$feat/$I_CHILD-foo" "$(days "$AGE_FILES")"; mk "$feat/$I_CHILD_OF-bar" "$(days "$AGE_FILES")"
bar="$(snap "$feat/$I_CHILD_OF-bar")"
run sweep; check "a child id with a dot" 0 "$rc"; cleaned "sweep cleans $I_CHILD-foo" "$feat/$I_CHILD-foo"
same "$I_CHILD_OF-bar has not landed: it stays" "$bar" "$(snap "$feat/$I_CHILD_OF-bar")"
mkrepo dotwt
land "$I_CHILD" "$(days "$AGE_LANDING")"; land "$I_CHILD_OF" "$(days "$AGE_LANDING")"
mk "$feat/$I_CHILD-foo" "$(days "$AGE_FILES")"; mk "$feat/$I_CHILD_OF-bar" "$(days "$AGE_FILES")"
foo="$(snap "$feat/$I_CHILD-foo")"
g worktree add -q -b "feat/$I_CHILD-foo" "$tmp/wt-dot"
run sweep; check "a worktree on the child's branch" 0 "$rc"; same "the child with a worktree stays" "$foo" "$(snap "$feat/$I_CHILD-foo")"
cleaned "the worktree of $I_CHILD does not hold back $I_CHILD_OF" "$feat/$I_CHILD_OF-bar"

exit "$fails"
