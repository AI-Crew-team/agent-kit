#!/usr/bin/env bash
# kit/bin/outcomes/later-fixes: how often a landed item needed a fix afterwards. A temp repository with dated commits and a temp
# stage log; every name is made up. Landed items are found through their `Refs:` trailer.
source "$(dirname "$0")/../lib/lib.sh"
readonly LF="$src/kit/bin/outcomes/later-fixes"
readonly SECONDS_PER_DAY=86400
readonly SECONDS_PER_HOUR=3600
readonly COMMIT_ARGS=3
readonly TWO_HOURS=7200
readonly THREE_HOURS=10800
readonly OLD_DAYS=60
readonly FIX_SOON_DAYS=58
readonly REFS_SOON_DAYS=57
readonly LATE_DAYS=30
readonly BASE_DAYS=70
readonly WANT_ITEM_ONE_FIXES=1
readonly WANT_SUMMARY="2 of 4"
readonly WANT_SUMMARY_DAYS_ONE="1 of 5"
readonly WANT_LINES=5
readonly DAYS_NARROW=1
readonly BAD_DAYS=abc
readonly EXIT_USAGE=2
readonly ITEM_FIXED=10
readonly ITEM_REFS=11
readonly ITEM_CLEAN=12
readonly ITEM_OPEN=13
readonly ITEM_LOCK=14
readonly ITEM_UNLANDED=99
readonly ITEM_GONE=20
readonly ITEM_NOREPO=21

tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
unset AGENT_KIT_STAGE_LOG AGENT_KIT_PROJECT
repo="$tmp/demo-repo"; mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
now="$(date +%s)"
commit() {   # commit AGE_SECONDS SUBJECT TRAILER FILE...: change the files, commit dated AGE_SECONDS ago ("" TRAILER: none)
  local age="$1" subj="$2" trailer="$3" f; shift "$COMMIT_ARGS"
  for f in "$@"; do mkdir -p "$(dirname "$repo/$f")"; echo "$subj $age" >>"$repo/$f"; git -C "$repo" add "$f"; done
  local msg="$subj"; [ -z "$trailer" ] || msg="$subj

$trailer"
  GIT_AUTHOR_DATE="@$((now - age)) +0000" GIT_COMMITTER_DATE="@$((now - age)) +0000" git -C "$repo" commit -q -m "$msg"
}
day() { echo $(($1 * SECONDS_PER_DAY)); }
commit "$(day $BASE_DAYS)" "chore: base" "" a.txt b.txt c.txt d.txt
commit "$(day $OLD_DAYS)" "feat: thing ten" "Refs: #$ITEM_FIXED" a.txt
commit "$(($(day $OLD_DAYS) - SECONDS_PER_HOUR))" "feat: thing eleven" "Refs: #$ITEM_REFS" c.txt
commit "$(($(day $OLD_DAYS) - TWO_HOURS))" "feat: thing twelve" "Refs: #$ITEM_CLEAN" d.txt
commit "$(($(day $OLD_DAYS) - THREE_HOURS))" "feat: thing fourteen" "Refs: #$ITEM_LOCK" a2.txt package-lock.json CHANGELOG.md
commit "$(day $FIX_SOON_DAYS)" "fix: b only" "" b.txt
commit "$(($(day $FIX_SOON_DAYS) - SECONDS_PER_HOUR))" "fix(parser): a" "" a.txt
commit "$(day $REFS_SOON_DAYS)" "chore: tweak" "Refs: #$ITEM_REFS" b.txt
commit "$(day $LATE_DAYS)" "fix: late a" "" a.txt
commit "$(day $LATE_DAYS)" "fix: lock only" "" package-lock.json
commit "$(day 1)" "feat: thing thirteen" "Refs: #$ITEM_OPEN" e.txt
commit "$TWO_HOURS" "fix: e" "" e.txt
first_fix="$(git -C "$repo" log --format=%h --grep='fix(parser): a' -n 1)"
refs_fix="$(git -C "$repo" log --format=%h --grep='chore: tweak' -n 1)"
e_fix="$(git -C "$repo" log --format=%h --grep='fix: e' -n 1)"

log="$tmp/stages.jsonl"
row() { jq -nc --arg i "$1" --arg c "$2" '{agent_id: ("r" + $i + $c), item: (if $i == "" then null else $i end), cwd: $c}'; }
{
  for i in "#$ITEM_FIXED" "#$ITEM_REFS" "#$ITEM_CLEAN" "#$ITEM_OPEN" "#$ITEM_LOCK"; do row "$i" "$repo"; done
  row "#$ITEM_FIXED" "$repo"
  row "#$ITEM_UNLANDED" "$repo"
  row "#$ITEM_GONE" "$tmp/gone"
  row '' "$repo"
  row "#$ITEM_NOREPO" "$tmp"
} >"$log"
before="$(cat "$log")"

out="$("$LF" --log "$log" 2>&1)"; rc=$?; check "default run" 0 "$rc"
contains "item 10: a fix touching its files" "demo-repo  #$ITEM_FIXED  $WANT_ITEM_ONE_FIXES  $first_fix" "$out"
lacks "item 10: the fix past the window and the lockfile fix are not counted" "#$ITEM_FIXED  2" "$out"
contains "item 11: a Refs trailer counts" "demo-repo  #$ITEM_REFS  1  $refs_fix" "$out"
contains "item 12: no fix" "demo-repo  #$ITEM_CLEAN  0  -" "$out"
contains "item 13: window still open" "demo-repo  #$ITEM_OPEN  1  $e_fix  open" "$out"
contains "item 14: lockfile and CHANGELOG are not the item's files" "demo-repo  #$ITEM_LOCK  0  -" "$out"
lacks "an item that never landed is skipped" "#$ITEM_UNLANDED" "$out"
lacks "a cwd that is gone is skipped" "#$ITEM_GONE" "$out"
lacks "a cwd that is no repository is skipped" "#$ITEM_NOREPO" "$out"
check "one line per item" "$WANT_LINES" "$(grep -c . <<<"$out" | tr -d ' ')"
lacks "closed items are not open" "#$ITEM_FIXED  1  $first_fix  open" "$out"
[ "$before" = "$(cat "$log")" ] || { echo "  later-fixes changed the log"; fails=$((fails+1)); }

out="$("$LF" --log "$log" --summary 2>&1)"; rc=$?; check "summary" 0 "$rc"
check "summary: closed windows only" "$WANT_SUMMARY" "$out"
out="$("$LF" --log "$log" --summary --days "$DAYS_NARROW" 2>&1)"
check "summary with a one-day window counts only the fix inside the day" "$WANT_SUMMARY_DAYS_ONE" "$out"
out="$("$LF" --log "$tmp/none.jsonl" --summary 2>&1)"; rc=$?; check "no log" 0 "$rc"
check "no log prints nothing" "" "$out"
: >"$tmp/empty.jsonl"
out="$("$LF" --log "$tmp/empty.jsonl" 2>&1)"; rc=$?; check "empty log" 0 "$rc"
check "empty log prints nothing" "" "$out"

# --- --no-ff merges: the kit's own land style, a merge commit whose message carries `Refs:` ---------------------------
readonly ITEM_MERGED=5
readonly ITEM_FIXMERGE=6
readonly ITEM_MASTER=7
readonly WANT_MERGED_FIXES=2
readonly WANT_FIXMERGE_FIXES=1
readonly DAYS_LAND=60
readonly DAYS_F2=58
readonly DAYS_F3=57
readonly DAYS_F5=59
readonly DAYS_F6=55
readonly DAYS_F7=54
readonly DAYS_MASTER_FIX=58
readonly HOUR_BACK=3600
repo="$tmp/merge-repo"; mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
merge() {   # merge BRANCH AGE SUBJECT TRAILER: --no-ff merge of BRANCH into main, dated AGE seconds ago
  local msg="$3"; [ -z "$4" ] || msg="$3

$4"
  GIT_AUTHOR_DATE="@$((now - $2)) +0000" GIT_COMMITTER_DATE="@$((now - $2)) +0000" git -C "$repo" merge --no-ff -q -m "$msg" "$1"
}
branch_commit() {   # branch_commit BRANCH AGE SUBJECT FILE: a commit on a new branch off main
  git -C "$repo" checkout -q -b "$1" main; commit "$2" "$3" "" "$4"
}
back() { git -C "$repo" checkout -q main; }
commit "$(day $BASE_DAYS)" "chore: base" "" a.txt b.txt c.txt d.txt
branch_commit f1 "$(day $DAYS_LAND)" "feat: add a" a.txt; back
merge f1 "$(day $DAYS_LAND)" "Merge branch f1" "Refs: #$ITEM_MERGED"
branch_commit f2 "$(day $DAYS_F2)" "chore: touch b" b.txt; back
merge f2 "$(day $DAYS_F2)" "Merge branch f2" "Refs: #$ITEM_MERGED"
f2_merge="$(git -C "$repo" log -n 1 --format=%h)"
branch_commit f3 "$(day $DAYS_F3)" "fix: inner a" a.txt; commit "$(($(day $DAYS_F3) - HOUR_BACK))" "fix: inner a again" "" a.txt; back
merge f3 "$(day $DAYS_F3)" "Merge branch f3" "Refs: #$ITEM_MERGED"
branch_commit f5 "$(day $DAYS_F5)" "feat: c" c.txt; back
merge f5 "$(day $DAYS_F5)" "Merge branch f5" "Refs: #$ITEM_FIXMERGE"
branch_commit f6 "$(day $DAYS_F6)" "wip c" c.txt; back
merge f6 "$(day $DAYS_F6)" "fix: patch c" ""
f6_merge="$(git -C "$repo" log -n 1 --format=%h)"
branch_commit f7 "$(day $DAYS_F7)" "fix: c again" c.txt; back
merge f7 "$(day $DAYS_F7)" "Merge branch f7" ""
mlog="$tmp/merge.jsonl"
{ row "#$ITEM_MERGED" "$repo"; row "#$ITEM_FIXMERGE" "$repo"; } >"$mlog"
out="$("$LF" --log "$mlog" 2>&1)"; rc=$?; check "merge repo run" 0 "$rc"
contains "a second --no-ff merge naming the item counts once, its inner commits are not counted again" "merge-repo  #$ITEM_MERGED  $WANT_MERGED_FIXES  $f2_merge" "$out"
contains "a merge with a fix subject that touches the item's files counts; a plain merge of a fix does not" "merge-repo  #$ITEM_FIXMERGE  $WANT_FIXMERGE_FIXES  $f6_merge" "$out"

# --- no adapter: the checked-out branch, else the first local branch that holds the landing commit -----------------------
repo="$tmp/master-repo"; mkdir -p "$repo"
git -C "$repo" init -q -b master
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
commit "$(day $BASE_DAYS)" "chore: base" "" x.txt
git -C "$repo" branch side
commit "$(day $DAYS_LAND)" "feat: x" "Refs: #$ITEM_MASTER" x.txt
commit "$(day $DAYS_MASTER_FIX)" "fix: y" "" x.txt
mfix="$(git -C "$repo" log -n 1 --format=%h)"
sed_log="$tmp/branch.jsonl"
row "#$ITEM_MASTER" "$repo" >"$sed_log"
out="$("$LF" --log "$sed_log" 2>&1)"; rc=$?; check "master repo run" 0 "$rc"
contains "a repository on master with no adapter is read" "master-repo  #$ITEM_MASTER  1  $mfix" "$out"
git -C "$repo" checkout -q side
out="$("$LF" --log "$sed_log" 2>&1)"
contains "checked out on a branch that lacks the landing commit: the first local branch that holds it" "master-repo  #$ITEM_MASTER  1  $mfix" "$out"

# --- after a release: the squash commits are on the second-parent side of the release merge on the production branch,
# the remote dev branch is gone and the local branches are stale; an item squashed before trailers has no landing ------
readonly ITEM_REL=31
readonly ITEM_REL_CLEAN=32
readonly ITEM_OLD=33
readonly WINDOW_DAYS=30
readonly DAYS_REL_LAND=60
readonly DAYS_REL_FIX_ONE=58
readonly DAYS_RELEASE_ONE=56
readonly DAYS_REL_FIX_TWO=45
readonly DAYS_REL_CLEAN=44
readonly DAYS_RELEASE_TWO=43
readonly WANT_REL_FIXES=2
readonly WANT_REL_SUMMARY="1 of 2"
readonly WANT_OLD_LINE="landed before Refs trailers"
repo="$tmp/rel-repo"; mkdir -p "$repo"
git -C "$repo" init -q -b develop
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
printf '{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}\n' >"$repo/agent-kit.json"
commit "$(day $BASE_DAYS)" "chore: base" "" a.txt b.txt agent-kit.json
base="$(git -C "$repo" rev-parse HEAD)"
git -C "$repo" branch main
commit "$(day $DAYS_REL_LAND)" "feat: thing thirty-one" "Refs: #$ITEM_REL" a.txt
commit "$(day $DAYS_REL_FIX_ONE)" "fix: a first" "" a.txt
rel_fix_one="$(git -C "$repo" log -n 1 --format=%h)"
git -C "$repo" checkout -q main
GIT_AUTHOR_DATE="@$((now - $(day $DAYS_RELEASE_ONE))) +0000" GIT_COMMITTER_DATE="@$((now - $(day $DAYS_RELEASE_ONE))) +0000" \
  git -C "$repo" merge -q --no-ff -m "chore(release): one" develop
git -C "$repo" checkout -q develop
commit "$(day $DAYS_REL_FIX_TWO)" "fix: a second" "" a.txt
commit "$(day $DAYS_REL_CLEAN)" "feat: thing thirty-two" "Refs: #$ITEM_REL_CLEAN" b.txt b2.txt
git -C "$repo" checkout -q main
GIT_AUTHOR_DATE="@$((now - $(day $DAYS_RELEASE_TWO))) +0000" GIT_COMMITTER_DATE="@$((now - $(day $DAYS_RELEASE_TWO))) +0000" \
  git -C "$repo" merge -q --no-ff -m "chore(release): two" develop
git -C "$repo" update-ref refs/remotes/origin/main main
git -C "$repo" checkout -q develop
git -C "$repo" update-ref refs/heads/develop "$base"; git -C "$repo" update-ref refs/heads/main "$base"
rel_log="$tmp/rel.jsonl"
{ row "#$ITEM_REL" "$repo"; row "#$ITEM_REL_CLEAN" "$repo"; row "#$ITEM_OLD" "$repo"; row "#$ITEM_UNLANDED" "$repo"; } >"$rel_log"
repo_path="$(git -C "$repo" rev-parse --show-toplevel)"
jq -nc --arg p "$repo_path" --arg c "$base" --arg i "$ITEM_OLD" '{project: $p, item: $i, event: "landed", commit: $c}' >"$tmp/outcomes.jsonl"
out="$(AGENT_KIT_OUTCOME_LOG="$tmp/outcomes.jsonl" "$LF" --days "$WINDOW_DAYS" --log "$rel_log" 2>&1)"; rc=$?
check "released items: run" 0 "$rc"
contains "a released item gets a line, with the fix from the first release and the one from the second" "rel-repo  #$ITEM_REL  $WANT_REL_FIXES  $rel_fix_one" "$out"
contains "a released item with no later fix" "rel-repo  #$ITEM_REL_CLEAN  0  -" "$out"
contains "an item landed before Refs trailers says so" "rel-repo  #$ITEM_OLD  $WANT_OLD_LINE" "$out"
lacks "an item with no landing event and no trailer is skipped" "#$ITEM_UNLANDED" "$out"
out="$(AGENT_KIT_OUTCOME_LOG="$tmp/outcomes.jsonl" "$LF" --days "$WINDOW_DAYS" --log "$rel_log" --summary 2>&1)"
check "the summary counts the released items, not the old one" "$WANT_REL_SUMMARY" "$out"

# A squashed release: the landing commit has the trailer, but no branch here holds it. A commit that is gone, or has no trailer,
# keeps the old words.
readonly ITEM_SQUASHED=34
readonly ITEM_GONE_COMMIT=35
readonly WANT_UNKNOWN_BRANCH="landing not on a known branch"
readonly GONE_SHA=0123456789abcdef0123456789abcdef01234567
orphan="$(git -C "$repo" commit-tree -p "$base" -m $'feat: squashed landing\n\nRefs: #'"$ITEM_SQUASHED" "$base^{tree}")"
sq_log="$tmp/squashed.jsonl"; { row "#$ITEM_SQUASHED" "$repo"; row "#$ITEM_GONE_COMMIT" "$repo"; row "#$ITEM_OLD" "$repo"; } >"$sq_log"
{ jq -nc --arg p "$repo_path" --arg c "$orphan" --arg i "$ITEM_SQUASHED" '{project: $p, item: $i, event: "landed", commit: $c}'
  jq -nc --arg p "$repo_path" --arg c "$GONE_SHA" --arg i "$ITEM_GONE_COMMIT" '{project: $p, item: $i, event: "landed", commit: $c}'
  jq -nc --arg p "$repo_path" --arg c "$base" --arg i "$ITEM_OLD" '{project: $p, item: $i, event: "landed", commit: $c}'; } >"$tmp/outcomes2.jsonl"
out="$(AGENT_KIT_OUTCOME_LOG="$tmp/outcomes2.jsonl" "$LF" --days "$WINDOW_DAYS" --log "$sq_log" 2>&1)"; rc=$?
check "squashed release: run" 0 "$rc"
contains "a landing commit with the trailer that no known branch holds" "rel-repo  #$ITEM_SQUASHED  $WANT_UNKNOWN_BRANCH" "$out"
contains "a landing commit that is gone keeps the old words" "rel-repo  #$ITEM_GONE_COMMIT  $WANT_OLD_LINE" "$out"
contains "a landing commit without the trailer keeps the old words" "rel-repo  #$ITEM_OLD  $WANT_OLD_LINE" "$out"

# --- no later commits: the checked-out HEAD is never scored -------------------------------------------------------------
readonly ITEM_HEAD_IS_LANDING=40
readonly ITEM_HEAD_OLDER=41
readonly DAYS_HEAD_OLD_FIX=65
readonly DAYS_HEAD_LAND=60
repo="$tmp/head-repo"; mkdir -p "$repo"
git -C "$repo" init -q -b develop
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
printf '{"environments": {"dev": {"branch": "develop"}}}\n' >"$repo/agent-kit.json"
commit "$(day $BASE_DAYS)" "chore: base" "" z.txt agent-kit.json
commit "$(day $DAYS_HEAD_OLD_FIX)" "fix: older than the landing" "" z.txt
old_fix="$(git -C "$repo" rev-parse HEAD)"
commit "$(day $DAYS_HEAD_LAND)" "feat: thing forty-one" "Refs: #$ITEM_HEAD_OLDER" z.txt
older_log="$tmp/older.jsonl"; row "#$ITEM_HEAD_OLDER" "$repo" >"$older_log"
git -C "$repo" checkout -q --detach "$old_fix"
out="$("$LF" --log "$older_log" 2>&1)"; rc=$?; check "HEAD is a fix older than the landing: run" 0 "$rc"
contains "HEAD is a fix older than the landing: not scored" "head-repo  #$ITEM_HEAD_OLDER  0  -" "$out"

# The landing is the checked-out HEAD itself.
repo="$tmp/tip-repo"; mkdir -p "$repo"
git -C "$repo" init -q -b develop
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
printf '{"environments": {"dev": {"branch": "develop"}}}\n' >"$repo/agent-kit.json"
commit "$(day $BASE_DAYS)" "chore: base" "" z.txt agent-kit.json
commit "$(day $DAYS_HEAD_LAND)" "feat: thing forty" "Refs: #$ITEM_HEAD_IS_LANDING" z.txt
tip_log="$tmp/tip.jsonl"; row "#$ITEM_HEAD_IS_LANDING" "$repo" >"$tip_log"
out="$("$LF" --log "$tip_log" 2>&1)"; rc=$?; check "HEAD is the landing: run" 0 "$rc"
contains "HEAD is the landing: no later fix, HEAD is not scored" "tip-repo  #$ITEM_HEAD_IS_LANDING  0  -" "$out"

# A stale local dev branch holds the landing; origin/<dev> holds a fix after it: the fix is counted.
readonly ITEM_STALE=42
readonly DAYS_STALE_FIX=58
repo="$tmp/stale-repo"; mkdir -p "$repo"
git -C "$repo" init -q -b develop
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
printf '{"environments": {"dev": {"branch": "develop"}}}\n' >"$repo/agent-kit.json"
commit "$(day $BASE_DAYS)" "chore: base" "" z.txt agent-kit.json
commit "$(day $DAYS_HEAD_LAND)" "feat: thing forty-two" "Refs: #$ITEM_STALE" z.txt
commit "$(day $DAYS_STALE_FIX)" "fix: z on the remote" "" z.txt
remote_fix="$(git -C "$repo" log -n 1 --format=%h)"
git -C "$repo" update-ref refs/remotes/origin/develop HEAD; git -C "$repo" reset -q --hard HEAD~1
stale_log="$tmp/stale.jsonl"; row "#$ITEM_STALE" "$repo" >"$stale_log"
out="$("$LF" --log "$stale_log" 2>&1)"; rc=$?; check "stale local dev: run" 0 "$rc"
contains "a fix only on origin/<dev> is counted" "stale-repo  #$ITEM_STALE  1  $remote_fix" "$out"

# --- a landing behind a merge commit: the squash commit is the second parent of the host's merge ------------------------------------
# The landing is found, the landing's own merge is not counted as a fix (its subject looks like one), and a later fix landed the same
# way counts once.
readonly ITEM_BEHIND_MERGE=50
readonly ITEM_FIX_BEHIND_MERGE=51
readonly DAYS_MG_LAND=60
readonly DAYS_MG_FIX=58
repo="$tmp/mg-repo"; mkdir -p "$repo"
git -C "$repo" init -q -b main
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
commit "$(day $BASE_DAYS)" "chore: base" "" g.txt
git -C "$repo" checkout -q -b mg1 main; commit "$(day $DAYS_MG_LAND)" "feat: thing fifty (#$ITEM_BEHIND_MERGE)" "Refs: #$ITEM_BEHIND_MERGE" g.txt; back
merge mg1 "$(day $DAYS_MG_LAND)" "fix: merge of the landing" ""
git -C "$repo" checkout -q -b mg2 main; commit "$(day $DAYS_MG_FIX)" "fix: g after the landing (#$ITEM_FIX_BEHIND_MERGE)" "Refs: #$ITEM_FIX_BEHIND_MERGE" g.txt; back
merge mg2 "$(day $DAYS_MG_FIX)" "Merge branch 'mg2' into 'main'" ""
mg_fix="$(git -C "$repo" log -n 1 --format=%h mg2)"
mg_log="$tmp/mg.jsonl"; row "#$ITEM_BEHIND_MERGE" "$repo" >"$mg_log"
out="$("$LF" --log "$mg_log" 2>&1)"; rc=$?; check "landing behind a merge commit: run" 0 "$rc"
contains "found, the landing's own merge is no fix and the later fix counts once" "mg-repo  #$ITEM_BEHIND_MERGE  1  $mg_fix" "$out"

"$LF" --days "$BAD_DAYS" --log "$log" >/dev/null 2>&1; rc=$?; check "--days not a number" "$EXIT_USAGE" "$rc"
"$LF" --bogus >/dev/null 2>&1; rc=$?; check "unknown argument" "$EXIT_USAGE" "$rc"
"$LF" --log >/dev/null 2>&1; rc=$?; check "--log needs a file" "$EXIT_USAGE" "$rc"
exit "$fails"
