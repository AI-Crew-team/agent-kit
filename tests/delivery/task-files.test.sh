#!/usr/bin/env bash
# kit/bin/landing/task-files landed N | sweep [--dry-run]: what a landed task keeps, every rule of the sweep, and what landed refuses.
# Fixture repos, ids, files and dates are made up; every run has its own HOME, holding folder, settings and logs.
# reads: kit/bin/gates/may-merge kit/bin/gates/playtest-verdict kit/bin/landing/handoff-archive kit/bin/landing/release-items kit/bin/stages/held kit/bin/stages/tracker-moment
# shellcheck source=tests/setup/task-files.sh
source "$(dirname "$0")/../setup/task-files.sh"

# ============================================================ usage ==========================================================================
mkrepo u
run; check "no argument" "$EXIT_USAGE" "$rc"
run bogus; check "unknown command" "$EXIT_USAGE" "$rc"
run landed; check "landed without N" "$EXIT_USAGE" "$rc"
run restore; check "restore without N" "$EXIT_USAGE" "$rc"
run landed a/b; check "a bad id" "$EXIT_USAGE" "$rc"
run sweep --bogus; check "sweep, unknown option" "$EXIT_USAGE" "$rc"
run sweep; check "sweep with nothing to do" 0 "$rc"; same "and it prints nothing" "" "$out$err"

# ============================================================ landed: what stays (A1, decision 2 and 3) =====================================
mkrepo l
for n in "$I_RICH" "$I_PLAIN" "$I_TWELVE"; do land "$n" "$(days "$AGE_LANDING")"; done
rich "$feat/$I_RICH-rich" "$(days "$AGE_FILES")"
d="$feat/$I_PLAIN-plain"; rich "$d" "$(days "$AGE_FILES")"
printf 'Head: x\nSlices: none\n' >"$d/playtest-handoff.md"
printf 'Spec: approved\nSpec: `private/features/%s/spec.md`\n' "${d##*/}" >"$d/planning-handoff.md"
printf 'Recorded: 2026-12-20 (playtest)\n' >>"$d/item.md"; rm "$d/unrecorded.md"
printf '# Playtest\n\nVerdict: ready\n' >"$d/playtest.md"; stamp "$(days "$AGE_FILES")" "$d"
mk "$feat/$I_TWELVE-gate" "$(days "$AGE_FILES")"; mk "$feat/$I_HUNDRED-other" "$(days "$AGE_FILES")"
before="$(snap "$feat/$I_RICH-rich")"; other="$(snap "$feat/$I_HUNDRED-other")"

run landed "$I_RICH"; check "landed, a full folder" 0 "$rc"; same "landed prints nothing on stdout" "" "$out"
cleaned "landed, every kept file" "$feat/$I_RICH-rich" "./cleanup.md ./item.md ./manual-check.md ./manual-check/4.png ./planning-handoff.md ./playtest-handoff.md ./playtest.md ./spec.md ./unrecorded.md "
same "the state names the landing" "$(landing_sha "$I_RICH")" "$(state "$feat/$I_RICH-rich" | awk '{ print $3 }')"
same "one held entry for the folder" 1 "$(held_under "$feat/$I_RICH-rich")"
same "the entry is kept 30 days" "$HELD_KEEP_DAYS" "$(held_days "$feat/$I_RICH-rich")"
held="$(held_find "$feat/$I_RICH-rich")" || held=""
same "the whole folder is in held" "$before" "$(snap "$held")"

run landed "$I_PLAIN"; check "landed, nothing extra to keep" 0 "$rc"
cleaned "no slices, no parent, a recorded spec, no late row" "$feat/$I_PLAIN-plain" "./cleanup.md ./item.md ./manual-check.md ./playtest.md "

now="$(snap "$feat/$I_RICH-rich")"; count="$(held_count)"
run landed "$I_RICH"; check "landed a second time" 0 "$rc"; same "second time: nothing on stdout" "" "$out"
same "second time: nothing changes" "$now" "$(snap "$feat/$I_RICH-rich")"; same "second time: no new held entry" "$count" "$(held_count)"

run landed "#$I_TWELVE"; check "landed #12" 0 "$rc"; cleaned "#$I_TWELVE" "$feat/$I_TWELVE-gate"
same "12 never touches 123-other" "$other" "$(snap "$feat/$I_HUNDRED-other")"

# landed has no 24 hour wait, no worktree check and no age check; it works from a linked worktree too
land "$I_NOW" "$(( NOW - MINUTE ))"
mk "$feat/$I_NOW-now" "$NOW"
g worktree add -q -b "feat/$I_NOW-now" "$tmp/wt-now"
DIR="$tmp/wt-now" run landed "$I_NOW"; check "landed just now, from its own worktree, with new files" 0 "$rc"
cleaned "no wait, no worktree check, no file age check" "$feat/$I_NOW-now"

# ============================================================ sweep: every rule (B1, B4, decisions 5 to 7) ===================================
mkrepo m
# released long ago
for n in "$I_OLD" "$I_OLD_NOTES" "$I_OLD_SPEC" "$I_OLD_RECORDED"; do land "$n" "$(days "$AGE_OLD_LANDING")"; done
release "$(days "$AGE_OLD_RELEASE")"
# released, but under 30 days ago
for n in "$I_ARCH" "$I_XL_CHILD" "$I_ARCH_BARE" "$I_YOUNG_RECORD"; do land "$n" "$(days "$AGE_MID_LANDING")"; done
release "$(days "$AGE_MID_RELEASE")"
# landed only
land "$I_NOVERDICT_OLD" "$(days "$AGE_NOVERDICT_LANDING")"
commit_file "$(days "$AGE_NOVERDICT_LANDING")" "docs/$I_MD_READY.md" "docs: plan $I_MD_READY" "Refs: #$I_MD_READY"
commit_file "$(days "$AGE_NOVERDICT_LANDING")" "docs/$I_MD.md" "docs: plan $I_MD" "Refs: #$I_MD"
for n in "$I_OK" "$I_REV_SHA" "$I_REV_TRAILER" "$I_REOPENED" "$I_TWO" "$I_LINK" "$I_TRACKED" "$I_WT" "$I_NEWER" "$I_KEPT_NEWER" \
  "$I_FRESH_FILE" "$I_YOUNG" "$I_NOT_READY" "$I_SIZE_XL" "$I_REMARKED" "$I_SPACE" ABC-12; do land "$n" "$(days "$AGE_LANDING")"; done
sha="$(g log --format=%H --grep="^feat: item $I_REV_SHA\$" -n 1)"
at "$(days "$AGE_UNDO")" g revert --no-edit "$sha" >/dev/null
commit_file "$(days "$AGE_UNDO")" "src/undo.txt" "fix: undo" "Reverts: #$I_REV_TRAILER"
land "$I_FRESH_LANDING" "$(( NOW - HOUR ))"

old="$(days "$AGE_OLD_FILES")"; mid="$(days "$AGE_MID_FILES")"; new="$(days "$AGE_FILES")"
record() {   # record DIR EPOCH: a record that already sits in shipped/
  mkdir -p "$1"; printf 'Title: %s\n' "${1##*/}" >"$1/item.md"; printf 'Verdict: ready\n' >"$1/playtest.md"; stamp "$2" "$1"
}
record "$shipped/$I_OLD-old" "$old"
record "$shipped/$I_OLD_NOTES-notes" "$old"; echo "a term missing from the glossary" >"$shipped/$I_OLD_NOTES-notes/unrecorded.md"
record "$shipped/$I_OLD_SPEC-spec" "$old"; echo spec >"$shipped/$I_OLD_SPEC-spec/spec.md"
printf 'Parent: %s\nSpec: `private/shipped/%s/spec.md`\n' "$I_PARENT" "$I_OLD_SPEC-spec" >"$shipped/$I_OLD_SPEC-spec/planning-handoff.md"
record "$shipped/$I_OLD_RECORDED-recorded" "$old"; echo spec >"$shipped/$I_OLD_RECORDED-recorded/spec.md"
echo 'Recorded: 2026-11-01 (playtest)' >>"$shipped/$I_OLD_RECORDED-recorded/item.md"
record "$shipped/$I_YOUNG_RECORD-young" "$mid"

mk "$feat/$I_ARCH-arch" "$mid"
mk "$feat/$I_ARCH_BARE-bare" "$mid" none
xl() {   # xl ID CHILD CHILD EPOCH: an XL parent with a build order of two
  local d="$feat/$1-xl"; mkdir -p "$d"
  printf 'Title: XL %s\nSize: XL\n' "$1" >"$d/item.md"
  printf 'Spec: approved\n\n## Build order\n\n- %s first\n- %s second\n' "$2" "$3" >"$d/planning-handoff.md"
  printf '%s done\n' "$I_XL_DONE" >"$d/status.md"
  stamp "$4" "$d"
}
xl "$I_XL" "$I_XL_CHILD" "$I_XL_DONE" "$mid"
xl "$I_XL_OPEN" "$I_XL_CHILD" "$I_NOT_LANDED" "$mid"

mk "$feat/$I_NOVERDICT_OLD-nv" "$(days "$AGE_NOVERDICT_FILES")" none
mk "$feat/$I_MD-md" "$(days "$AGE_NOVERDICT_FILES")" none
mk "$feat/$I_MD_READY-mdready" "$(days "$AGE_NOVERDICT_FILES")"
for n in "$I_OK-ok" "$I_NOT_LANDED-none" "$I_REV_SHA-revsha" "$I_REV_TRAILER-revtrailer" "$I_REOPENED-reopened" "$I_TWO-a" "$I_TWO-b" \
  "$I_TRACKED-tracked" "$I_WT-wt" "$I_NEWER-newer" "$I_KEPT_NEWER-keptnewer" "$I_FRESH_FILE-fresh" "$I_SIZE_XL-size" \
  "$I_REMARKED-remarked" "$I_SPACE-two words" ABC-12-key; do mk "$feat/$n" "$new"; done
d="$feat/$I_SIZE_XL-size"; printf 'Title: %s\nSize: XL\n' "${d##*/}" >"$d/item.md"; stamp "$new" "$d"
mk "$feat/$I_FRESH_LANDING-freshland" "$(days "$AGE_TWO")"
mk "$feat/$I_YOUNG-young" "$new" none
mk "$feat/$I_NOT_READY-notready" "$new" "not ready"
mark() { printf 'State: reopened %s\n' "$2" >"$1/cleanup.md"; stamp "$new" "$1"; }   # mark DIR EPOCH
mark "$feat/$I_REOPENED-reopened" "$(days 1)"
mark "$feat/$I_REMARKED-remarked" "$(days "$AGE_REOPENED_OLD")"
mk "$tmp/elsewhere" "$new"; ln -s "$tmp/elsewhere" "$feat/$I_LINK-link"
g add -f "private/features/$I_TRACKED-tracked/brief.md"; at "$(days 1)" g commit -q -m "a tracked task file"
g worktree add -q -b "feat/$I_WT-wt" "$tmp/wt-sweep"
stamp "$(days "$AGE_NEWER")" "$feat/$I_NEWER-newer/brief.md"
stamp "$(days "$AGE_NEWER")" "$feat/$I_KEPT_NEWER-keptnewer/item.md"
stamp "$(( NOW - HOUR ))" "$feat/$I_FRESH_FILE-fresh/item.md"
# the owner's own files
mkdir -p "$repo/private/tracker/1" "$feat/ideas"
echo note >"$repo/private/notes.md"; echo item >"$repo/private/tracker/1/item.md"; echo readme >"$feat/readme.txt"; echo x >"$feat/ideas/x.md"
stamp "$old" "$repo/private/notes.md"; stamp "$old" "$repo/private/tracker"; stamp "$old" "$feat/readme.txt"; stamp "$old" "$feat/ideas"
owners() { cksum "$repo/private/notes.md" "$repo/private/tracker/1/item.md" "$feat/readme.txt" "$feat/ideas/x.md" 2>&1; files "$repo/private/tracker"; files "$feat/ideas"; }
owned="$(owners)"

# name of every folder a reason keeps
keeps=("$I_NOT_LANDED-none:not landed" "$I_REV_SHA-revsha:landing reverted by 'This reverts commit'" "$I_REV_TRAILER-revtrailer:landing reverted by a Reverts trailer"
  "$I_REOPENED-reopened:reopened after the landing" "$I_TWO-a:two folders for one id (a)" "$I_TWO-b:two folders for one id (b)" "$I_LINK-link:a symlinked folder"
  "$I_TRACKED-tracked:a tracked file in it" "$I_WT-wt:a linked worktree on the item's branch" "$I_NEWER-newer:a file that would go is newer than the landing"
  "$I_FRESH_FILE-fresh:the newest file is under 24 hours old" "$I_FRESH_LANDING-freshland:the landing is under 24 hours old"
  "$I_YOUNG-young:no verdict and under 14 days" "$I_NOT_READY-notready:verdict not ready and under 14 days" "$I_MD-md:no verdict and a landing of Markdown only"
  "$I_SIZE_XL-size:Size XL" "ideas:a folder with no id")

all="$(snap "$repo/private")"; count="$(held_count)"
run sweep --dry-run; check "dry run" 0 "$rc"; dry="$out"
same "dry run changes nothing" "$all" "$(snap "$repo/private")"; same "dry run holds nothing" "$count" "$(held_count)"
for k in "${keeps[@]}"; do kept "${k#*:}" "features/${k%%:*}"; done
for n in "$I_OK-ok" "$I_KEPT_NEWER-keptnewer" "$I_NOVERDICT_OLD-nv" "$I_MD_READY-mdready" "$I_REMARKED-remarked" "$I_SPACE-two words" ABC-12-key; do
  dry_line "dry run" "would clean" "features/$n"
done
dry_line "dry run, released" "would archive" "features/$I_ARCH-arch"
dry_line "dry run, released with no playtest.md" "would archive" "features/$I_ARCH_BARE-bare"
dry_line "dry run, an XL parent with every child released or done" "would archive" "features/$I_XL-xl"
kept "an XL parent with an open child" "features/$I_XL_OPEN-xl"
dry_line "dry run, an old record" "would retire" "shipped/$I_OLD-old"
dry_line "dry run, an old record with a recorded spec" "would retire" "shipped/$I_OLD_RECORDED-recorded"
kept "a record with unrecorded.md" "shipped/$I_OLD_NOTES-notes"
kept "a record with a spec that is not recorded" "shipped/$I_OLD_SPEC-spec"
kept "a record released under 30 days ago" "shipped/$I_YOUNG_RECORD-young"

kept_before=(); i=0
for k in "${keeps[@]}"; do kept_before[i]="$(snap "$feat/${k%%:*}")"; i=$((i + 1)); done
xl_open="$(snap "$feat/$I_XL_OPEN-xl")"
r_notes="$(snap "$shipped/$I_OLD_NOTES-notes")"; r_spec="$(snap "$shipped/$I_OLD_SPEC-spec")"; r_young="$(snap "$shipped/$I_YOUNG_RECORD-young")"
arch="$(snap "$feat/$I_ARCH-arch")"
run sweep; check "sweep" 0 "$rc"; same "a normal run prints nothing" "" "$out$err"
i=0
for k in "${keeps[@]}"; do same "sweep keeps: ${k#*:}" "${kept_before[i]}" "$(snap "$feat/${k%%:*}")"; i=$((i + 1)); done
exists "the symlink stays a link" "$feat/$I_LINK-link"; [ -L "$feat/$I_LINK-link" ] || { echo "  the symlink was replaced"; fails=$((fails+1)); }
same "the link's target is untouched" "./brief.md ./item.md ./playtest.md ./proof/shot.png ./review-1.md " "$(files "$tmp/elsewhere")"
for n in "$I_OK-ok" "$I_SPACE-two words" ABC-12-key "$I_REMARKED-remarked"; do cleaned "sweep cleans $n" "$feat/$n"; done
cleaned "sweep: a kept file newer than the landing does not stop it" "$feat/$I_KEPT_NEWER-keptnewer"
cleaned "sweep: no verdict, 14 days old" "$feat/$I_NOVERDICT_OLD-nv" "./cleanup.md ./item.md "
cleaned "sweep: a ready verdict and a Markdown landing" "$feat/$I_MD_READY-mdready"
same "a held entry for a swept folder is kept 30 days" "$HELD_KEEP_DAYS" "$(held_days "$feat/$I_OK-ok")"
held_has "the brief of a swept folder" "$feat/$I_OK-ok/brief.md" "brief of $I_OK-ok"
for n in "$I_ARCH-arch" "$I_ARCH_BARE-bare" "$I_XL-xl"; do
  absent "released: $n leaves features/" "$feat/$n"; exists "released: $n is in shipped/" "$shipped/$n"
done
exists "released: the record keeps item.md" "$shipped/$I_ARCH-arch/item.md"; exists "released: and playtest.md" "$shipped/$I_ARCH-arch/playtest.md"
absent "released: the brief does not go to shipped/" "$shipped/$I_ARCH-arch/brief.md"
held_has "released: the brief is held" "$feat/$I_ARCH-arch/brief.md" "brief of $I_ARCH-arch"
for n in "$I_OLD-old" "$I_OLD_RECORDED-recorded"; do
  absent "an old record goes: $n" "$shipped/$n"; same "...into held: $n" 1 "$(held_under "$shipped/$n")"; same "...for 30 days: $n" "$HELD_KEEP_DAYS" "$(held_days "$shipped/$n")"
done
same "a record with unrecorded.md stays" "$r_notes" "$(snap "$shipped/$I_OLD_NOTES-notes")"
same "a record with an unrecorded spec stays" "$r_spec" "$(snap "$shipped/$I_OLD_SPEC-spec")"
same "a record released under 30 days ago stays" "$r_young" "$(snap "$shipped/$I_YOUNG_RECORD-young")"
same "an XL parent with an open child stays" "$xl_open" "$(snap "$feat/$I_XL_OPEN-xl")"
same "files outside task folders are never touched" "$owned" "$(owners)"
run sweep; check "a second sweep" 0 "$rc"; same "and it says nothing" "" "$out$err"
same "files outside task folders stay after it" "$owned" "$(owners)"

# restore after the release (A3): every file is back under features/, and the record is gone from shipped/
run restore "$I_ARCH"; check "restore a released item" 0 "$rc"; same "restore prints nothing" "" "$out$err"
absent "restore: the record leaves shipped/" "$shipped/$I_ARCH-arch"
back="$(snap "$feat/$I_ARCH-arch")"
while IFS= read -r line; do
  grep -qxF -- "$line" <<<"$back" || { echo "  restore after release: ${line%% *} is not back as it was"; fails=$((fails+1)); }
done <<<"$arch"
grep -Eq '^State: reopened [0-9]+$' <<<"$(state "$feat/$I_ARCH-arch")" || { echo "  restore after release: state is [$(state "$feat/$I_ARCH-arch")]"; fails=$((fails+1)); }
run sweep --dry-run; dry="$out"; kept "a restored released item" "features/$I_ARCH-arch"

# ============================================================ refusals of landed (A1) ========================================================
refused "an item that has not landed" "$I_NOT_LANDED"
refused "a landing reverted by 'This reverts commit'" "$I_REV_SHA"
refused "a landing reverted by a Reverts trailer" "$I_REV_TRAILER"
refused "a reopened item" "$I_REOPENED"
refused "Size XL" "$I_SIZE_XL"
refused "two folders for one id" "$I_TWO"
refused "a symlinked folder" "$I_LINK"
refused "a folder with a tracked file" "$I_TRACKED"

exit "$fails"
