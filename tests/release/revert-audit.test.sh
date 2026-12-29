#!/usr/bin/env bash
# kit/bin/outcomes/revert-audit [--project DIR] [--dev REF] [--prod REF] [--list]: finds the revert commits git itself marks on the dev
# and production branches (a `This reverts commit <sha>` body line, or a subject starting `Revert `) and prints the ones the
# outcome log does not account for as `unattributed <short sha> <date> <subject>`, then `revert-audit: <n> unattributed`.
# A revert commit R is attributed when (a) an event of this project has revert_commit = R, or (b) R's `This reverts commit`
# sha is an event's commit, or (c) R's message has a `Reverts:` trailer and every id in it has a reverted event.
# Fixture repos and events are made up.
source "$(dirname "$0")/../lib/revert-lib.sh"
readonly SHA_ABBREV_MIN=7
readonly SHA_ABBREV_MAX=12
readonly ITEM_FIRST=5
readonly ITEM_SECOND=6
readonly ITEM_THIRD=7
readonly ITEM_AFTER_ONE=2
readonly COMMITS_BACK_TO_FIRST=2
readonly WANT_TWO=2
readonly WANT_THREE=3
readonly WORDS_ONE_PARENT=2
readonly EXIT_USAGE=2
need "$audit"

fresh() { mkdir -p "$(dirname "$log")"; : >"$log"; }
rawrev() {   # rawrev REPO SHA [DATE]: a plain `git revert` the kit knows nothing about; sets RV to its full sha
  local r="$1" c="$2" d="${3:-2026-03-10}" flags=(--no-edit)
  [ "$(git -C "$r" rev-list --parents -n 1 "$c" | wc -w | tr -d ' ')" -gt "$WORDS_ONE_PARENT" ] && flags+=(-m 1)
  at "$d" git -C "$r" revert "${flags[@]}" "$c" >/dev/null 2>&1
  RV="$(head_of "$r")"
}
addtrailer() {   # addtrailer REPO TRAILER [DATE]: the head commit's message gets TRAILER as a last paragraph; sets RV
  local r="$1"
  at "${3:-2026-03-10}" git -C "$r" commit -q --amend -m "$(git -C "$r" log -1 --format=%B)" -m "$2"
  RV="$(head_of "$r")"
}
last_line() { tail -n 1 <<<"$1"; }
unattr_lines() { grep -c '^unattributed ' <<<"$1" || true; }

# ======================================================== no reverts ====================================================================
fresh; a1="$tmp/a1"; mkrepo "$a1"; land "$a1" 1; land "$a1" "$ITEM_AFTER_ONE"
run "$a1" "$audit"; eq "no reverts: exit" 0 "$rc"
eq "no reverts: the whole output is the last line" "revert-audit: 0 unattributed" "$out"
runo "$a1" "$audit" --list; eq "--list with no reverts: exit" 0 "$rc"; eq "--list with no reverts: nothing" "" "$out"
run "$a1" "$audit" --help; eq "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/outcomes/revert-audit" "$out"

# ======================================================== a raw git revert is 1 unattributed =================================
fresh; a2="$tmp/a2"; mkrepo "$a2"; land "$a2" "$ITEM_FIRST" squash; land "$a2" "$ITEM_SECOND" squash; land "$a2" "$ITEM_THIRD"
rm -f "$log"                                      # no log at all
rawrev "$a2" "$(git -C "$a2" rev-parse HEAD~$COMMITS_BACK_TO_FIRST)" 2026-03-10   # reverts item 5's commit
run "$a2" "$audit"; eq "a raw git revert: exit stays 0" 0 "$rc"
matches "the unattributed line" '^unattributed [0-9a-f]{'"$SHA_ABBREV_MIN"','"$SHA_ABBREV_MAX"'} 2026-03-10 Revert "Item '"$ITEM_FIRST"'"$' "$out"
eq "one unattributed line" 1 "$(unattr_lines "$out")"
eq "the last line is the total" "revert-audit: 1 unattributed" "$(last_line "$out")"
sh_in="$(sed -n 's/^unattributed \([0-9a-f]*\) .*/\1/p' <<<"$out" | head -n 1)"
case "$RV" in "$sh_in"*) ;; *) echo "  the short sha '$sh_in' is not a prefix of the revert commit $RV"; fails=$((fails+1)) ;; esac
[ -n "$sh_in" ] || { echo "  no short sha printed for the revert commit"; fails=$((fails+1)); }
runo "$a2" "$audit" --list; eq "--list: exit" 0 "$rc"
eq "--list: month, full sha, subject; no summary line" "2026-03 $RV Revert \"Item 5\"" "$out"
run "$tmp" "$audit" --project "$a2"; eq "--project from outside the repo" 0 "$rc"
eq "--project: the same total" "revert-audit: 1 unattributed" "$(last_line "$out")"
run "$a2" "$audit" --dev develop --prod main; eq "--dev and --prod given" 0 "$rc"
eq "--dev and --prod: the same total" "revert-audit: 1 unattributed" "$(last_line "$out")"

# ======================================================== what counts as a revert commit ===================================================
fresh; a3="$tmp/a3"; mkrepo "$a3"; land "$a3" 1 squash; c1="$LANDED"
git -C "$a3" commit -q --allow-empty -m "Revert the plan"
git -C "$a3" commit -q --allow-empty -m 'Revert "something typed by hand"'
git -C "$a3" commit -q --allow-empty -m "Back out something" -m "This reverts commit $c1."
# these are not reverts: the match is case-sensitive, `Revert` needs a space or a quote after it, and `Reverts:` is not read
git -C "$a3" commit -q --allow-empty -m "Reverting the plan"
git -C "$a3" commit -q --allow-empty -m "revert lowercase"
git -C "$a3" commit -q --allow-empty -m "Reverts something later"
git -C "$a3" commit -q --allow-empty -m "Fix the thing" -m "Reverts: #5"
run "$a3" "$audit"; eq "markers: exit" 0 "$rc"
eq "markers: three revert commits" "$WANT_THREE" "$(unattr_lines "$out")"
contains "subject Revert, space" "Revert the plan" "$out"
contains "subject Revert, quote" 'Revert "something typed by hand"' "$out"
contains "body line This reverts commit" "Back out something" "$out"
lacks "Reverting is not a revert" "Reverting the plan" "$out"
lacks "lowercase is not a revert" "revert lowercase" "$out"
lacks "Reverts is not a revert" "Reverts something later" "$out"
lacks "a Reverts: trailer alone is not a revert" "Fix the thing" "$out"
eq "markers: the total" "revert-audit: $WANT_THREE unattributed" "$(last_line "$out")"

# ======================================================== (a): an event's revert_commit is R ===================================================
fresh; a4="$tmp/a4"; mkrepo "$a4"; land "$a4" "$ITEM_FIRST"; l5="$LANDED"; land "$a4" "$ITEM_SECOND"; l6="$LANDED"
rawrev "$a4" "$l5"; r5="$RV"
run "$a4" "$audit"; eq "(a) before any event" "revert-audit: 1 unattributed" "$(last_line "$out")"
seed /some/other/project "$ITEM_FIRST" reverted 2026-03-10 "$(sha40 1)" "{\"revert_commit\": \"$r5\"}"
run "$a4" "$audit"; eq "(a) another project's event does not count" "revert-audit: 1 unattributed" "$(last_line "$out")"
seed "$a4" "$ITEM_FIRST" reverted 2026-03-10 "$(sha40 1)" "{\"revert_commit\": \"$(sha40 "$ITEM_AFTER_ONE")\"}"
run "$a4" "$audit"; eq "(a) an event with another revert_commit does not count" "revert-audit: 1 unattributed" "$(last_line "$out")"
seed "$a4" "$ITEM_FIRST" reverted 2026-03-10 "$(sha40 1)" "{\"revert_commit\": \"$r5\"}"
run "$a4" "$audit"; eq "(a) this project's event with revert_commit = R" 0 "$rc"
eq "(a) attributed" "revert-audit: 0 unattributed" "$out"
runo "$a4" "$audit" --list; eq "(a) --list is empty" "" "$out"

# ======================================================== (b): R's `This reverts commit` sha is an event's commit =================================
fresh
seed "$a4" "$ITEM_SECOND" reverted 2026-03-10 "$l6"
run "$a4" "$audit"; eq "(b) an event for another commit does not count" "revert-audit: 1 unattributed" "$(last_line "$out")"
fresh; seed /some/other/project "$ITEM_FIRST" reverted 2026-03-10 "$l5"
run "$a4" "$audit"; eq "(b) another project's event does not count" "revert-audit: 1 unattributed" "$(last_line "$out")"
fresh; seed "$a4" "$ITEM_FIRST" reverted 2026-03-10 "$l5"
run "$a4" "$audit"; eq "(b) this project's event with commit = the reverted sha" "revert-audit: 0 unattributed" "$out"

# ======================================================== (c): a Reverts: trailer whose every id has a reverted event ============================
fresh; a5="$tmp/a5"; mkrepo "$a5"; land "$a5" "$ITEM_FIRST" squash; k5="$LANDED"; land "$a5" "$ITEM_SECOND" squash; land "$a5" "$ITEM_THIRD" squash; k7="$LANDED"
rawrev "$a5" "$k5"; addtrailer "$a5" "Reverts: #5, #6"
rawrev "$a5" "$k7"; addtrailer "$a5" "Reverts: #7"; t7="$RV"
run "$a5" "$audit"; eq "(c) trailers but no events" "revert-audit: $WANT_TWO unattributed" "$(last_line "$out")"
seed "$a5" "$ITEM_FIRST" reverted 2026-03-10 "$(sha40 "$ITEM_FIRST")"
run "$a5" "$audit"; eq "(c) one of two ids has an event, none for the other trailer" "revert-audit: $WANT_TWO unattributed" "$(last_line "$out")"
seed /some/other/project "$ITEM_SECOND" reverted 2026-03-10 "$(sha40 "$ITEM_SECOND")"
run "$a5" "$audit"; eq "(c) another project's event for 6 does not count" "revert-audit: $WANT_TWO unattributed" "$(last_line "$out")"
seed "$a5" "$ITEM_SECOND" reverted 2026-03-10 "$(sha40 "$ITEM_SECOND")"
run "$a5" "$audit"; eq "(c) every id of '#5, #6' has an event: that commit is attributed" "revert-audit: 1 unattributed" "$(last_line "$out")"
runo "$a5" "$audit" --list; eq "(c) only the commit with Reverts: #7 is left" "2026-03 $t7 $(git -C "$a5" log -1 --format=%s "$t7")" "$out"
seed "$a5" "$ITEM_THIRD" reverted 2026-03-10 "$(sha40 "$ITEM_THIRD")"
run "$a5" "$audit"; eq "(c) all ids have events" "revert-audit: 0 unattributed" "$out"

# ======================================================== a commit on both branches is reported once ===========================================
fresh; a6="$tmp/a6"; mkrepo "$a6"; land "$a6" 1 squash; l1="$LANDED"; land "$a6" "$ITEM_AFTER_ONE" squash
rawrev "$a6" "$l1" 2026-04-01; r1="$RV"
release "$a6"                                                # the revert is now on develop and on main
run "$a6" "$audit"; eq "on both branches: exit" 0 "$rc"
eq "on both branches: one line" 1 "$(unattr_lines "$out")"
eq "on both branches: total 1" "revert-audit: 1 unattributed" "$(last_line "$out")"
git -C "$a6" checkout -q main; rawrev "$a6" "$REL" 2026-05-02; hot="$RV"; git -C "$a6" checkout -q develop
run "$a6" "$audit"; eq "a revert only on the production branch" 0 "$rc"
eq "both reverts, each once" "revert-audit: $WANT_TWO unattributed" "$(last_line "$out")"
runo "$a6" "$audit" --list
eq "--list: each commit once, month first" "2026-04 $r1 $(git -C "$a6" log -1 --format=%s "$r1")
2026-05 $hot $(git -C "$a6" log -1 --format=%s "$hot")" "$(sort <<<"$out")"

# ======================================================== defaults read origin/<branch> when a remote exists =====================================
fresh; a7="$tmp/a7"; mkrepo "$a7"; land "$a7" 1 squash; l1="$LANDED"
git init -q --bare "$tmp/a7.origin"; git -C "$a7" remote add origin "$tmp/a7.origin"; git -C "$a7" push -q origin main develop
rawrev "$a7" "$l1" 2026-06-01                                # on the local develop, not pushed
run "$a7" "$audit"; eq "an unpushed revert is not on origin/develop" "revert-audit: 0 unattributed" "$out"
run "$a7" "$audit" --dev develop --prod main; eq "--dev develop reads the local branch" "revert-audit: 1 unattributed" "$(last_line "$out")"
git -C "$a7" push -q origin develop
run "$a7" "$audit"; eq "after the push, origin/develop has it" "revert-audit: 1 unattributed" "$(last_line "$out")"

# ======================================================== usage ======================================================================================
run "$a1" "$audit" --bogus; eq "unknown option" "$EXIT_USAGE" "$rc"
run "$a1" "$audit" --dev nosuchref; eq "--dev that is not a commit" "$EXIT_USAGE" "$rc"; contains "--dev: names the ref" nosuchref "$out"
run "$a1" "$audit" --prod nosuchref; eq "--prod that is not a commit" "$EXIT_USAGE" "$rc"; contains "--prod: names the ref" nosuchref "$out"
run "$a1" "$audit" --dev; eq "--dev without a value" "$EXIT_USAGE" "$rc"
run "$tmp" "$audit"; eq "outside a git worktree" "$EXIT_USAGE" "$rc"
nojq="$tmp/nojq"; nojq_bin "$nojq"
out="$( cd "$a1" && PATH="$nojq" "$audit" 2>&1 )"; rc=$?; eq "jq missing" "$EXIT_USAGE" "$rc"; contains "jq missing says jq" "jq" "$out"

exit "$fails"
