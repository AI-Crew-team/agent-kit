#!/usr/bin/env bash
# kit/bin/landing/task-files restore N, a released item and its record, private_dir, the machine setting, and what later steps do with a
# cleaned folder (landing/handoff-archive among them).
# Fixture repos, ids, files and dates are made up; every run has its own HOME, holding folder, settings and logs.
# reads: kit/bin/stages/held
# shellcheck source=tests/setup/task-files.sh
source "$(dirname "$0")/../setup/task-files.sh"

# ============================================================ restore (A3) ==================================================================
mkrepo r
land "$I_AGAIN" "$(days "$AGE_LANDING")"
d="$feat/$I_AGAIN-again"; mk "$d" "$(days "$AGE_FILES")"
before="$(snap "$d")"
run restore "$I_NOTHING"; check "restore with nothing to bring back" 0 "$rc"; same "it prints nothing" "" "$out$err"
same "it makes no folder" "" "$(find "$feat" -name "$I_NOTHING-*")"
run landed "$I_AGAIN"; check "clean for the restore" 0 "$rc"
echo "Title: newer" >"$d/item.md"; echo "added later" >"$d/added.md"
run restore "$I_AGAIN"; check "restore" 0 "$rc"; same "restore prints nothing" "" "$out$err"
same "every file is back" "./added.md ./brief.md ./cleanup.md ./item.md ./playtest.md ./proof/shot.png ./review-1.md " "$(files "$d")"
same "the newer copy of a kept file wins" "Title: newer" "$(cat "$d/item.md")"
same "a brought back file has its content" "brief of $I_AGAIN-again" "$(cat "$d/brief.md" 2>/dev/null)"
grep -Eq '^State: reopened [0-9]+$' <<<"$(state "$d")" || { echo "  restore: state is [$(state "$d")]"; fails=$((fails+1)); }
now="$(snap "$d")"
run sweep; check "sweep after restore" 0 "$rc"; same "the next sweep leaves it alone" "$now" "$(snap "$d")"
refused "a restored item with no new landing" "$I_AGAIN"
echo "second round" >"$d/round-two.md"
commit_file "$(( $(date +%s) + LATER_SECONDS ))" "src/$I_AGAIN.txt" "feat: item $I_AGAIN again" "Refs: #$I_AGAIN"
run landed "$I_AGAIN"; check "a new landing: cleaned again" 0 "$rc"; cleaned "cleaned again" "$d"
same "the state names the new landing" "$(g rev-parse HEAD | cut -c1-"$SHA_LENGTH")" "$(state "$d" | awk '{ print $3 }')"
run restore "$I_AGAIN"; check "restore after two cleanings" 0 "$rc"
same "two cleanings: every file is back" "./added.md ./brief.md ./cleanup.md ./item.md ./playtest.md ./proof/shot.png ./review-1.md ./round-two.md " "$(files "$d")"
same "two cleanings: the newest item.md" "Title: newer" "$(cat "$d/item.md")"

# restore on a folder that was never cleaned: a landed item is marked reopened, one that never landed is left alone
mkrepo ro
land "$I_OPEN" "$(days "$AGE_LANDING")"
d="$feat/$I_OPEN-open"; mk "$d" "$(days "$AGE_FILES")"; before="$(snap "$d")"
u="$feat/$I_UNLANDED-unlanded"; mk "$u" "$(days "$AGE_FILES")"
all="$(snap "$repo/private")"; count="$(held_count)"
run restore "$I_UNLANDED"; check "restore of an item that never landed" 0 "$rc"; same "never landed: silent" "" "$out$err"
same "never landed: nothing is written" "$all" "$(snap "$repo/private")"; same "never landed: nothing held" "$count" "$(held_count)"
run restore "$I_OPEN"; check "restore of a landed folder that was never cleaned" 0 "$rc"; same "never cleaned: silent" "" "$out$err"
grep -Eq '^State: reopened [0-9]+$' <<<"$(state "$d")" || { echo "  never cleaned: state is [$(state "$d")]"; fails=$((fails+1)); }
same "never cleaned: nothing is lost or changed" "$before" "$(snap "$d" | grep -v '^\./cleanup\.md ')"
now="$(snap "$d")"
run sweep; check "sweep after that restore" 0 "$rc"; same "never cleaned: the next sweep keeps the folder" "$now" "$(snap "$d")"

# restore after the record was retired from shipped/: only held entries are left
mkrepo rr
land "$I_RETIRED" "$(days "$AGE_OLD_LANDING")"; release "$(days "$AGE_OLD_RELEASE")"
d="$feat/$I_RETIRED-gone"; mk "$d" "$(days "$AGE_OLD_FILES")"; before="$(snap "$d")"
run sweep; check "retired: the sweep that archives" 0 "$rc"; exists "retired: first a record" "$shipped/$I_RETIRED-gone"
run sweep; check "retired: the sweep that retires" 0 "$rc"
absent "retired: nothing in shipped/" "$shipped/$I_RETIRED-gone"; absent "retired: nothing in features/" "$d"
run restore "$I_RETIRED"; check "restore of a retired record" 0 "$rc"; same "retired: silent" "" "$out$err"
same "retired: every file is back, as it was" "$before" "$(snap "$d" | grep -v '^\./cleanup\.md ')"
grep -Eq '^State: reopened [0-9]+$' <<<"$(state "$d")" || { echo "  retired: state is [$(state "$d")]"; fails=$((fails+1)); }
absent "retired: no record comes back" "$shipped/$I_RETIRED-gone"

# a spec in the folder with no `Recorded:` line goes all the way into the record, and keeps it there until recorded
mkrepo sp
land "$I_SPEC" "$(days "$AGE_OLD_LANDING")"; release "$(days "$AGE_OLD_RELEASE")"
d="$feat/$I_SPEC-spec"; mk "$d" "$(days "$AGE_OLD_FILES")"; echo spec >"$d/spec.md"
printf 'Spec: approved\nSpec: `private/features/%s/spec.md`\n' "${d##*/}" >"$d/planning-handoff.md"; stamp "$(days "$AGE_OLD_FILES")" "$d"
rec="$shipped/$I_SPEC-spec"
run landed "$I_SPEC"; check "spec: clean" 0 "$rc"
cleaned "spec: kept with no Recorded: line" "$d" "./cleanup.md ./item.md ./playtest.md ./spec.md "
out="$( cd "$repo" && "$src/kit/bin/landing/handoff-archive" --apply "$I_SPEC" 2>&1 )"; rc=$?; check "spec: handoff-archive on the cleaned folder" 0 "$rc"
absent "spec: the folder leaves features/" "$d"
same "spec: it is still in the record" spec "$(cat "$rec/spec.md" 2>/dev/null)"
whole="$(snap "$rec")"
run sweep; check "spec: sweep" 0 "$rc"; same "spec: the unrecorded record stays" "$whole" "$(snap "$rec")"
echo 'Recorded: 2026-11-01 (playtest)' >>"$rec/item.md"
run sweep; check "spec: sweep once recorded" 0 "$rc"; absent "spec: the recorded record is retired" "$rec"
same "spec: the record went to held" 1 "$(held_under "$rec")"

# ============================================================ released: 24 hours, and dev = prod ============================================
mkrepo y
land "$I_OK" "$(days "$AGE_LANDING")"; release "$(( NOW - HOUR ))"
mk "$feat/$I_OK-ok" "$(days "$AGE_FILES")"
run sweep; check "released under 24 hours ago" 0 "$rc"
cleaned "released under 24 hours ago: cleaned as landed, not moved" "$feat/$I_OK-ok"
absent "released under 24 hours ago: nothing in shipped/" "$shipped/$I_OK-ok"
mkrepo one '{}'; g checkout -q main
land "$I_OK" "$(days "$AGE_LANDING")"; land "$I_TWELVE" "$(( NOW - HOUR ))"
mk "$feat/$I_OK-ok" "$(days "$AGE_FILES")"; mk "$feat/$I_TWELVE-gate" "$(days "$AGE_FILES")"
fresh="$(snap "$feat/$I_TWELVE-gate")"
run sweep; check "dev and prod are both main" 0 "$rc"
exists "dev = prod: a landing is a release" "$shipped/$I_OK-ok"; absent "dev = prod: it leaves features/" "$feat/$I_OK-ok"
same "dev = prod: a landing under 24 hours stays" "$fresh" "$(snap "$feat/$I_TWELVE-gate")"

# ============================================================ private_dir from the adapter ==================================================
mkrepo p '{"private_dir": "handoffs", "environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}'
land "$I_OK" "$(days "$AGE_LANDING")"; land "$I_TWELVE" "$(days "$AGE_LANDING")"
mk "$repo/handoffs/features/$I_OK-ok" "$(days "$AGE_FILES")"; mk "$repo/private/features/$I_TWELVE-gate" "$(days "$AGE_FILES")"
stray="$(snap "$repo/private")"
run sweep; check "custom private_dir" 0 "$rc"; cleaned "custom private_dir" "$repo/handoffs/features/$I_OK-ok"
same "custom private_dir: private/ is not its folder" "$stray" "$(snap "$repo/private")"

# ============================================================ the machine setting (decision 8) ==============================================
mkrepo s
land "$I_OK" "$(days "$AGE_LANDING")"; d="$feat/$I_OK-ok"; mk "$d" "$(days "$AGE_FILES")"; whole="$(snap "$d")"
echo '{"clean_task_files": "none"}' >"$AGENT_KIT_SETTINGS"
run sweep; check "none" 0 "$rc"; same "none: silent" "" "$out$err"; same "none: the folder stays" "$whole" "$(snap "$d")"
for bad in 'not json' '{"clean_task_files": "yes"}'; do
  echo "$bad" >"$AGENT_KIT_SETTINGS"
  run sweep; check "settings [$bad]" 0 "$rc"; same "[$bad]: nothing on stdout" "" "$out"; same "[$bad]: one line on stderr" 1 "$(grep -c . <<<"$err")"
  same "[$bad]: the folder stays" "$whole" "$(snap "$d")"
done
echo '{"clean_task_files": "none"}' >"$AGENT_KIT_SETTINGS"
run landed "$I_OK"; check "none does not turn landed off" 0 "$rc"; cleaned "none: landed still cleans" "$d"
run restore "$I_OK"; check "none does not turn restore off" 0 "$rc"; exists "none: restore still restores" "$d/brief.md"
n=0
for good in '{}' '{"clean_task_files": "all"}'; do
  n=$((n + 1)); mkrepo "s$n"; land "$I_OK" "$(days "$AGE_LANDING")"; d="$feat/$I_OK-ok"; mk "$d" "$(days "$AGE_FILES")"
  echo "$good" >"$AGENT_KIT_SETTINGS"; run sweep; check "settings $good" 0 "$rc"; cleaned "settings $good: on" "$d"
done
rm -f "$AGENT_KIT_SETTINGS"

# ============================================================ what later steps do with a cleaned folder (A2) =================================
tracker='{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}, "tracker": {"writes": "ask", "moments": {"planning-started": null, "spec-approved": null, "build-started": null, "build-finished": null, "landed": null, "release-checked": null, "released": "echo done <N>", "sent-back": null}}}'
mkrepo e "$tracker"
readonly E_ITEM=5 E_SLICE=8 E_XL=20 E_CHILD_A=21 E_CHILD_B=22 E_AFTER=6
commit_file "$(days "$AGE_LANDING")" src/e5.txt "feat: item $E_ITEM" "Refs: #$E_ITEM, #$E_SLICE"
land "$E_CHILD_A" "$(days "$AGE_LANDING")"; land "$E_CHILD_B" "$(days "$AGE_LANDING")"
e5="$feat/$E_ITEM-search"; rich "$e5" "$(days "$AGE_FILES")"
printf 'Title: Search box\nSize: M\n' >"$e5/item.md"
printf 'Head: x\nSlices: #%s\n' "$E_SLICE" >"$e5/playtest-handoff.md"
printf 'Spec: approved\nSpec: `private/features/%s/spec.md`\n' "${e5##*/}" >"$e5/planning-handoff.md"
mkdir -p "$feat/$E_XL-big" "$feat/$E_AFTER-after"
printf 'Title: The big thing\nSize: XL\n' >"$feat/$E_XL-big/item.md"
printf 'Spec: approved\n\n## Build order\n\n- %s first\n- %s second\n' "$E_CHILD_A" "$E_CHILD_B" >"$feat/$E_XL-big/planning-handoff.md"
for c in "$E_CHILD_A" "$E_CHILD_B"; do
  mk "$feat/$c-child" "$(days "$AGE_FILES")"; printf 'Spec: approved\nParent: %s\n' "$E_XL" >"$feat/$c-child/planning-handoff.md"; stamp "$(days "$AGE_FILES")" "$feat/$c-child"
done
printf 'Title: After\nAfter: %s (same page)\n' "$E_ITEM" >"$feat/$E_AFTER-after/item.md"
after_steps() {
  ( cd "$repo" && "$src/kit/bin/landing/release-items" 2>&1; echo "release-items $?"
    "$src/kit/bin/stages/tracker-moment" released "$E_ITEM" "$E_CHILD_A" 2>&1; echo "tracker-moment $?"
    "$src/kit/bin/gates/playtest-verdict" --release "$e5/playtest.md" 2>&1; echo "playtest-verdict $?"
    "$src/kit/bin/gates/may-merge" "$E_AFTER" 2>&1; echo "may-merge $?" )
}
want="$(after_steps)"
contains "before: the XL parent is listed" "$E_XL The big thing" "$want"; contains "before: the slice is moved" "proposed: echo done $E_SLICE" "$want"
contains "before: the late row is proven" "playtest-verdict 0" "$want"
for n in "$E_ITEM" "$E_CHILD_A" "$E_CHILD_B"; do run landed "$n"; check "clean item $n" 0 "$rc"; done
absent "item $E_ITEM is cleaned" "$e5/S1/brief.md"
same "after the cleanup these say what they said before" "$want" "$(after_steps)"
out="$( cd "$repo" && "$src/kit/bin/landing/handoff-archive" --apply "$E_ITEM" 2>&1 )"; rc=$?; check "handoff-archive on a cleaned folder" 0 "$rc"
absent "handoff-archive: the folder leaves features/" "$e5"
for f in item.md playtest.md manual-check.md manual-check/4.png playtest-handoff.md spec.md unrecorded.md; do exists "handoff-archive keeps $f" "$shipped/$E_ITEM-search/$f"; done

# ============================================================ restore after the record was retired (R8) =====================================
mkrepo ln
land "$I_LINE" "$(days "$AGE_OLD_LANDING")"; release "$(days "$AGE_OLD_RELEASE")"
d="$feat/$I_LINE-line"; mk "$d" "$(days "$AGE_OLD_FILES")"; echo "- web: pass" >"$d/manual-check.md"; stamp "$(days "$AGE_OLD_FILES")" "$d"
run sweep; check "added line: the sweep that archives" 0 "$rc"
echo "- added after the release" >>"$shipped/$I_LINE-line/manual-check.md"
# The entry of the archive is made older, so that the two entries never share a second.
first="$(held_ids | while IFS= read -r id; do [ "$(cat "$AGENT_KIT_HELD/$id/$HELD_FROM_FILE")" != "$d" ] || echo "$id"; done)"
mv "$AGENT_KIT_HELD/$first" "$AGENT_KIT_HELD/$(days "$AGE_TWO")-${first#*-}"
run sweep; check "added line: the sweep that retires" 0 "$rc"; absent "added line: the record is retired" "$shipped/$I_LINE-line"
run restore "$I_LINE"; check "added line: restore" 0 "$rc"
same "the line added in shipped/ survives restore" "$(printf -- '- web: pass\n- added after the release')" "$(cat "$d/manual-check.md" 2>/dev/null)"

# the reopened mark is written before the record goes to held: a holding folder that takes nothing more leaves it there
mkrepo mf
land "$I_MARK_FIRST" "$(days "$AGE_OLD_LANDING")"; release "$(days "$AGE_OLD_RELEASE")"
d="$feat/$I_MARK_FIRST-mark"; mk "$d" "$(days "$AGE_OLD_FILES")"
run sweep; check "mark first: the sweep that archives" 0 "$rc"
chmod a-w "$AGENT_KIT_HELD"
run restore "$I_MARK_FIRST"; check "restore when the record cannot be held" 1 "$rc"
chmod u+w "$AGENT_KIT_HELD"
grep -Eq '^State: reopened [0-9]+$' <<<"$(state "$d")" || { echo "  mark first: state is [$(state "$d")]"; fails=$((fails+1)); }
exists "mark first: the record stays" "$shipped/$I_MARK_FIRST-mark/item.md"

exit "$fails"
