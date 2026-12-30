#!/usr/bin/env bash
# kit/bin/landing/task-files landed N | restore N | sweep [--dry-run]: the files of a landed task go to the holding folder,
# a released item moves to shipped/, an old record goes too, restore brings everything back, and in doubt a folder stays.
# Fixture repos, ids, files and dates are made up; every run has its own HOME, holding folder, settings and logs.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2 MAC_BASH_MAJOR=3
readonly DAY=86400 HOUR=3600 MINUTE=60
# Ages, in days before now. Landings and releases are committed oldest first.
readonly AGE_OLD_FILES=50 AGE_OLD_LANDING=45 AGE_OLD_RELEASE=40
readonly AGE_MID_FILES=35 AGE_MID_LANDING=30 AGE_MID_RELEASE=25
readonly AGE_NOVERDICT_FILES=22 AGE_NOVERDICT_LANDING=20
readonly AGE_REOPENED_OLD=10 AGE_FILES=8 AGE_LANDING=5 AGE_UNDO=4 AGE_NEWER=3 AGE_TWO=2
readonly HELD_KEEP_DAYS=30 SHA_LENGTH=12 LATER_SECONDS=120
readonly ALL_BUDGET=600 BIG_COUNT=200 BIG_FIRST=1000 BIG_MAX_SECONDS=20 BUDGET_ITEMS=3
# item ids
readonly I_OLD=30 I_OLD_NOTES=32 I_OLD_SPEC=33 I_OLD_RECORDED=34
readonly I_ARCH=40 I_XL_CHILD=41 I_ARCH_BARE=42 I_YOUNG_RECORD=43 I_XL_DONE=44 I_XL=20 I_XL_OPEN=21
readonly I_NOVERDICT_OLD=50 I_MD=51 I_MD_READY=52 I_SPACE=53
readonly I_OK=7 I_TWELVE=12 I_HUNDRED=123
readonly I_NOT_LANDED=70 I_REV_SHA=71 I_REV_TRAILER=72 I_REOPENED=73 I_TWO=74 I_LINK=75 I_TRACKED=76 I_WT=77 I_NEWER=78 I_KEPT_NEWER=79
readonly I_FRESH_FILE=80 I_FRESH_LANDING=81 I_YOUNG=82 I_NOT_READY=83 I_SIZE_XL=84 I_REMARKED=85
readonly I_KILL_A=1 I_KILL_B=2 I_KILL_C=3 I_KILL_D=4
readonly LATE_ROW=4
readonly I_PLAN_YOUNG=61 I_PLAN_OLD=62 I_UNREADY=63 I_DONE=64 I_BARE_OLD=65 I_BARE_TOUCHED=66 I_UNDO_BODY=67 I_UNDO_TRAILER=68
readonly I_LINE=86 I_MARK_FIRST=87 I_CHILD_OF=304 I_CHILD=304.1
readonly I_KILL_E=5 I_KILL_F=6 I_KILL_G=8
readonly I_RICH=90 I_PLAIN=91 I_AGAIN=92 I_NOW=93 I_NOTHING=99 I_PARENT=200 I_SLICE=201
readonly I_OPEN=94 I_UNLANDED=95 I_RETIRED=96 I_SPEC=97
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
export AGENT_KIT_HELD="$tmp/held" AGENT_KIT_SETTINGS="$tmp/settings.json"
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl" AGENT_KIT_OUTCOME_LOG="$tmp/state/outcomes.jsonl"
export AGENT_KIT_TASK_FILES_SECONDS="$ALL_BUDGET"
source "$src/tests/lib/held-lib.sh"
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi
tf="$src/kit/bin/landing/task-files"
[ -x "$tf" ] || { echo "  kit/bin/landing/task-files is missing or not executable"; fails=$((fails+1)); }
NOW="$(date +%s)"

repo="" feat="" shipped=""
g() { git -C "$repo" "$@"; }
days() { echo $(( NOW - $1 * DAY )); }   # days N: the epoch N days ago
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
exists() { [ -e "$2" ] || [ -L "$2" ] || { echo "  $1: $2 is gone"; fails=$((fails+1)); }; }
absent() { { [ ! -e "$2" ] && [ ! -L "$2" ]; } || { echo "  $1: $2 is still there"; fails=$((fails+1)); }; }
# run [ARGS...]: task-files in $repo (or $DIR); sets out (stdout), err (stderr), rc.
run() { ( cd "${DIR:-$repo}" && "$tf" "$@" ) >"$tmp/out" 2>"$tmp/err"; rc=$?; out="$(cat "$tmp/out")"; err="$(cat "$tmp/err")"; }
files() { ( cd "$1" 2>/dev/null && find . \( -type f -o -type l \) | LC_ALL=C sort | tr '\n' ' ' ) || echo absent; }
# snap DIR: every file below DIR with a checksum of its content.
snap() { ( [ -n "$1" ] && cd "$1" 2>/dev/null && find . \( -type f -o -type l \) | LC_ALL=C sort | while IFS= read -r f; do printf '%s %s\n' "$f" "$(cksum <"$f" 2>/dev/null)"; done ) || echo absent; }
state() { head -n 1 "$1/cleanup.md" 2>/dev/null; }
stamp() {   # stamp EPOCH PATH: every file and folder at or below PATH gets that time
  find "$2" -exec perl -e 'my $t = shift; utime $t, $t, @ARGV' "$1" {} +
}
ident() { git -C "$1" config user.email t@example.com; git -C "$1" config user.name t; git -C "$1" config commit.gpgsign false; }
# mkrepo NAME [ADAPTER-JSON]: develop and main with the adapter committed, private/ ignored, checked out on develop.
mkrepo() {
  local json="${2:-}" t; t="$(days "$AGE_OLD_FILES")"
  [ -n "$json" ] || json='{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}'
  repo="$tmp/$1"; feat="$repo/private/features"; shipped="$repo/private/shipped"
  git init -q -b main "$repo"; ident "$repo"
  printf 'private/\nhandoffs/\n' >"$repo/.gitignore"; printf '%s\n' "$json" >"$repo/agent-kit.json"
  g add -A; at "$t" g commit -q -m first; g checkout -q -b develop
  mkdir -p "$feat"
}
at() { local t="$1"; shift; GIT_AUTHOR_DATE="@$t +0000" GIT_COMMITTER_DATE="@$t +0000" "$@"; }
commit_file() {   # commit_file EPOCH PATH MESSAGE [TRAILER]
  mkdir -p "$(dirname "$repo/$2")"; echo "$2 $1" >>"$repo/$2"; g add -- "$2"
  if [ -n "${4:-}" ]; then at "$1" g commit -q -m "$3" -m "$4"; else at "$1" g commit -q -m "$3"; fi
}
land() { commit_file "$2" "src/$1.txt" "feat: item $1" "Refs: #$1"; }     # land ID EPOCH: a squash landing on the dev branch
release() { g checkout -q main; at "$1" g merge -q --no-ff -m Release develop; g checkout -q develop; }   # release EPOCH
landing_sha() { g log --all --format=%H --grep="^feat: item $1\$" -n 1 | cut -c1-"$SHA_LENGTH"; }
# mk DIR EPOCH [VERDICT]: a task folder with the usual files, all of that time. VERDICT `none` leaves playtest.md out.
mk() {
  local d="$1" verdict="${3:-ready}"
  mkdir -p "$d/proof"
  printf 'Title: %s\nSize: S\n' "${d##*/}" >"$d/item.md"
  [ "$verdict" = none ] || printf '# Playtest\n\nVerdict: %s\n' "$verdict" >"$d/playtest.md"
  echo "brief of ${d##*/}" >"$d/brief.md"; echo review >"$d/review-1.md"; echo shot >"$d/proof/shot.png"
  stamp "$2" "$d"
}
cleaned() {   # cleaned LABEL DIR: only the kept files of a usual folder, and the state file
  local want="./cleanup.md ./item.md ./playtest.md "
  [ -n "${3:-}" ] && want="$3"
  same "$1: what stays" "$want" "$(files "$2")"
  grep -Eq "^State: landed [0-9a-f]{$SHA_LENGTH} [0-9]+\$" <<<"$(state "$2")" || { echo "  $1: state line is [$(state "$2")]"; fails=$((fails+1)); }
}
dry_line() {   # dry_line LABEL VERB REL: the dry run in $dry has `VERB <path ending in REL>`, and one line for that folder
  local n; n="$(grep -cE "^(would clean|would archive|would retire|kept) (.*/)?$3/?(: .*)?\$" <<<"$dry")"
  [ "$n" = 1 ] || { echo "  $1: $n dry-run lines for $3, want 1"; fails=$((fails+1)); }
  grep -qE "^$2 (.*/)?$3/?(: .+)?\$" <<<"$dry" || { echo "  $1: no '$2' line for $3"; fails=$((fails+1)); }
}
kept() { dry_line "$1" kept "$2"; }
rich() {   # rich DIR EPOCH: every file that decision 2 can keep, next to files that always go
  local d="$1" sha; sha="$(printf '%040d' 1)"
  mkdir -p "$d/S1" "$d/proof" "$d/manual-check"
  printf 'Title: Rich item\nSize: M\n' >"$d/item.md"
  printf '# Playtest\n\n## Proof\n\n- %s | pass | run | %s | proof/1.png | seen\n- %s | late | release | the desktop build\n- %s | pass | look | %s | manual-check/4.png | seen\n\nHead: %s\nVerdict: ready\n' 1 "$sha" "$LATE_ROW" "$LATE_ROW" "$sha" "$sha" >"$d/playtest.md"
  printf '# Manual check\n- web: pass\n' >"$d/manual-check.md"
  printf 'Head: x\nSlices: #%s\n' "$I_SLICE" >"$d/playtest-handoff.md"
  printf 'Spec: approved\nParent: %s\nSpec: `private/features/%s/spec.md`\n' "$I_PARENT" "${d##*/}" >"$d/planning-handoff.md"
  echo "a decision with no ADR" >"$d/unrecorded.md"
  echo spec >"$d/spec.md"; echo brief >"$d/S1/brief.md"; echo review >"$d/S1/review-1.md"; echo status >"$d/status.md"
  echo one >"$d/proof/1.png"; echo four >"$d/manual-check/4.png"
  stamp "$2" "$d"
}
held_days() {   # held_days ORIGINAL: the .keep-days of the entry that came from exactly ORIGINAL
  local e
  for e in "$AGENT_KIT_HELD"/*/; do
    [ -f "${e}$HELD_FROM_FILE" ] && [ "$(cat "${e}$HELD_FROM_FILE")" = "$1" ] && { cat "${e}.keep-days" 2>/dev/null; return 0; }
  done
}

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
refused() {   # refused LABEL ID: exit 1, one line on stderr, nothing changed
  local all count; all="$(snap "$repo/private")"; count="$(held_count)"
  run landed "$2"; check "landed refuses $1" 1 "$rc"; same "$1: nothing on stdout" "" "$out"
  same "$1: one line on stderr" 1 "$(grep -c . <<<"$err")"
  same "$1: nothing changed" "$all" "$(snap "$repo/private")"; same "$1: nothing held" "$count" "$(held_count)"
}
refused "an item that has not landed" "$I_NOT_LANDED"
refused "a landing reverted by 'This reverts commit'" "$I_REV_SHA"
refused "a landing reverted by a Reverts trailer" "$I_REV_TRAILER"
refused "a reopened item" "$I_REOPENED"
refused "Size XL" "$I_SIZE_XL"
refused "two folders for one id" "$I_TWO"
refused "a symlinked folder" "$I_LINK"
refused "a folder with a tracked file" "$I_TRACKED"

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
runs=1; prev=0   # a slow computer cleans few folders in one run, but never none
while [ "$(done_count)" -lt "$BIG_COUNT" ] && [ "$(done_count)" -gt "$prev" ] && [ "$runs" -lt "$BIG_COUNT" ]; do
  prev="$(done_count)"; run sweep; runs=$((runs + 1))
done
same "repeated runs clean them all" "$BIG_COUNT" "$(done_count)"
export AGENT_KIT_TASK_FILES_SECONDS="$ALL_BUDGET"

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
