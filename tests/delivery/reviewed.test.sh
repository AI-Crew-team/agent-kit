#!/usr/bin/env bash
# kit-bin/gates/reviewed: the record of the commit the owner was shown, and what it covers. Throwaway repositories under
# mktemp; commit dates and record times are set here, so nothing depends on the clock.
#
# Brief, as read here:
#  - One JSON object per line in <git common dir>/agent-kit/reviewed/<branch>.jsonl, append-only.
#  - With a word time T the entry in force is the last with `at` <= T; with none, the first after T, but only when its head
#    was committed no later than T (whole seconds). Without T: the last entry.
#  - Covered: the reviewed head, or a chain of clean two-parent merges of the base on top of it.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/kit/hooks/reviewed-fixture.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
unset AGENT_KIT_PROJECT
readonly R="$src/kit/bin/gates/reviewed"
readonly DONE=0 REFUSED=1 USAGE=2 ITEM=7 SHORT=7 OTHER_ITEM=9 NO_SUCH_EXIT=129 TWO_HEADS=2
readonly BR=feat/7-x DEV=develop EARLY=2026-01-02T00:00:00Z YES_AT=2026-02-01T00:00:00Z
readonly UTC_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}([.][0-9]+)?Z$'
readonly LINK=https://example.invalid/o/r/pull/31 LINK_NUMBER=31 NEW_LINK=https://example.invalid/o/r/pull/32
bad() { echo "  $*"; fails=$((fails + 1)); }
eq() { [ "$2" = "$3" ] || bad "$1: expected '$2', got '$3'"; }

repo=""
g() { git -C "$repo" "$@"; }
at_date() { local d="$1"; shift; GIT_AUTHOR_DATE="$d" GIT_COMMITTER_DATE="$d" "$@"; }   # at_date DATE COMMAND...
commit() {   # commit FILE [DATE]: a commit on the branch checked out, FILE changed
  echo "$RANDOM$RANDOM" >>"$repo/$1"; g add -A; at_date "${2:-2026-01-01T00:00:00Z}" g commit -q -m "change $1"
}
# mk NAME: develop with one commit, BR on top with one more, checked out.
mk() { repo="$tmp/$1"; git init -q -b "$DEV" "$repo"; commit a; g checkout -q -b "$BR"; commit b; HEAD1="$(g rev-parse HEAD)"; }
rv() { out="$(cd "$repo" && "$R" "$@" 2>&1)"; rc=$?; }
file() { printf '%s/.git/agent-kit/reviewed/%s.jsonl' "$repo" "$1"; }
lines() { wc -l <"$(file "$BR")" 2>/dev/null | tr -d ' '; }
short() { printf '%s' "${1:0:SHORT}"; }
covered() { rv check --rev "$2" --branch "$BR" "${@:3}"; [ "$rc" = "$DONE" ] || bad "$1: want covered, got rc=$rc $out"; }
refused() {   # refused LABEL REV ARGS...: exit 1 and one line that names the reviewed commit and the commit asked for
  rv check --rev "$2" --branch "$BR" "${@:3}"
  [ "$rc" = "$REFUSED" ] || { bad "$1: want exit 1, got $rc $out"; return; }
  eq "$1: one line" 1 "$(grep -c . <<<"$out")"
}

[ -x "$R" ] || bad "there is no kit/bin/gates/reviewed"

# --- set ---------------------------------------------------------------------------------------------------------------
mk set
g remote add origin https://someone:s3cret@example.invalid/o/r.git
rv set
eq "set: exit" "$DONE" "$rc"
contains "set: says what was recorded" "reviewed: $BR at $(short "$HEAD1")" "$out"
if [ -f "$(file "$BR")" ]; then
  line="$(tail -n 1 "$(file "$BR")")"
  eq "set: head is the full sha" "$HEAD1" "$(jq -r .head <<<"$line")"
  eq "set: branch" "$BR" "$(jq -r .branch <<<"$line")"
  eq "set: the item of the branch name" "$ITEM" "$(jq -r .item <<<"$line")"
  eq "set: no link known" null "$(jq -r .cr <<<"$line")"
  lacks "set: no credentials in repo" s3cret "$line"
  contains "set: the repository" "example.invalid/o/r" "$(jq -r .repo <<<"$line")"
  jq -e --arg re "$UTC_RE" '.at | test($re)' <<<"$line" >/dev/null || bad "set: at is no UTC time: $line"
else
  bad "set: no record at $(file "$BR")"
fi
rv set; eq "set again: exit" "$DONE" "$rc"; eq "set again: the same head adds nothing" 1 "$(lines)"
rv set --cr "$LINK"; eq "set --cr on a recorded head: exit" "$DONE" "$rc"
rv show --branch "$BR"; contains "set --cr: fills in the missing link" "$LINK" "$out"
eq "set --cr: one head in the record" 1 "$(jq -r .head "$(file "$BR")" 2>/dev/null | sort -u | grep -c .)"
# The request was closed and opened again from the same commit.
had="$(lines)"
rv set --cr "$LINK"; rv set --cr "$LINK_NUMBER"; rv set; eq "set --cr: the known request adds nothing" "$had" "$(lines)"
rv check --rev "$HEAD1" --cr "$NEW_LINK"; eq "another request: not covered before it is recorded" "$REFUSED" "$rc"
rv set --cr "$NEW_LINK"; eq "set --cr of another request: exit" "$DONE" "$rc"
rv show --branch "$BR"; contains "set --cr of another request: the new link" "$NEW_LINK" "$out"
rv check --rev "$HEAD1" --cr "$NEW_LINK"; eq "another request: covered by its link" "$DONE" "$rc"
# The branch's request record may still hold the closed request: it does not put the old link back.
mkdir -p "$repo/.git/agent-kit/requests/${BR%/*}"; jq -nc --arg cr "$LINK" '{cr: $cr}' >"$repo/.git/agent-kit/requests/$BR.json"
rv set; rv show --branch "$BR"; contains "set without --cr: the new link stays" "$NEW_LINK" "$out"
rm "$repo/.git/agent-kit/requests/$BR.json"
commit b; HEAD2="$(g rev-parse HEAD)"
rv check --rev "$HEAD2" --cr "$NEW_LINK"; eq "another request: a later commit is not covered" "$REFUSED" "$rc"
rv set; eq "set of a new head: exit" "$DONE" "$rc"
eq "set of a new head: the old one stays" "$TWO_HEADS" "$(jq -r .head "$(file "$BR")" 2>/dev/null | sort -u | grep -c .)"
# The new request has its own base: a merge of the old one's base on top is new work in it, before and after the word.
mk rebased; g branch main "$DEV"
jq_line() { jq -nc --arg b "$BR" --arg h "$HEAD1" --arg c "$1" --arg base "$2" --arg at "$3" '{branch: $b, cr: $c, base: $base, head: $h, at: $at}'; }
mkdir -p "$(dirname "$(file "$BR")")"; jq_line "$LINK" "$DEV" "$EARLY" >"$(file "$BR")"
rv set --cr "$NEW_LINK" --base main
g checkout -q "$DEV"; commit c; g checkout -q "$BR"; at_date "$EARLY" g merge -q --no-ff -m base "$DEV"; MERGED="$(g rev-parse HEAD)"
rv check --rev "$MERGED" --cr "$LINK"; eq "the old request: its base merged on top" "$DONE" "$rc"
rv check --rev "$MERGED" --cr "$NEW_LINK"; eq "another request: the old base on top is not covered" "$REFUSED" "$rc"
rv check --rev "$MERGED" --cr "$NEW_LINK" --word "$YES_AT"; eq "another request recorded after the word: nor then" "$REFUSED" "$rc"
rv check --rev "$HEAD1" --cr "$NEW_LINK" --word "$YES_AT"; eq "another request recorded after the word: the commit itself" "$DONE" "$rc"
# A yes covers only a link that was on record before the question, for another request and for a missing link.
rv check --rev "$HEAD1" --cr "$NEW_LINK" --word "$YES_AT" --strict; eq "strict: a request linked after the yes" "$REFUSED" "$rc"
rv check --rev "$HEAD1" --cr "$LINK" --word "$YES_AT" --strict; eq "strict: the request linked before the yes" "$DONE" "$rc"
jq_line "$LINK" "$DEV" "$EARLY" | jq -c '.cr = null' >"$(file "$BR")"; rv set --cr "$NEW_LINK"
rv check --rev "$HEAD1" --cr "$NEW_LINK" --word "$YES_AT" --strict; eq "strict: a missing link filled in after the yes" "$REFUSED" "$rc"
rv check --rev "$HEAD1" --branch "$BR" --word "$YES_AT" --strict; eq "strict: the commit by its branch" "$DONE" "$rc"
# --branch, --rev, --item, --base
mk opts
g checkout -q "$DEV"
rv set --branch "$BR" --rev "$HEAD1" --item "$OTHER_ITEM" --cr "$LINK" --base "$DEV"
eq "set with every option: exit" "$DONE" "$rc"
line="$(tail -n 1 "$(file "$BR")" 2>/dev/null)"
eq "set: --rev" "$HEAD1" "$(jq -r .head <<<"$line")"
eq "set: --item" "$OTHER_ITEM" "$(jq -r .item <<<"$line")"
eq "set: --cr" "$LINK" "$(jq -r .cr <<<"$line")"
contains "set: --base" "$DEV" "$(jq -r .base <<<"$line")"
rv set --rev nothing-here; eq "set of no commit: exit 2" "$USAGE" "$rc"
rv set --bogus; eq "set with an unknown option: exit 2" "$USAGE" "$rc"
rv bogus; eq "an unknown command: exit 2" "$USAGE" "$rc"

# --- show and check by every selector ----------------------------------------------------------------------------------
for sel in "--branch $BR" "--item $OTHER_ITEM" "--cr $LINK"; do
  # shellcheck disable=SC2086
  rv show $sel; eq "show $sel: exit" "$DONE" "$rc"; contains "show $sel: the commit" "$(short "$HEAD1")" "$out"
  # shellcheck disable=SC2086
  rv check --rev "$HEAD1" $sel; eq "check $sel: the reviewed head is covered" "$DONE" "$rc"
done
rv show --branch feat/8-none; eq "show of nothing: exit 1" "$REFUSED" "$rc"
rv check --rev "$HEAD1" --branch feat/8-none; eq "check with no record: exit 1" "$REFUSED" "$rc"
contains "check with no record: says how to record it" "reviewed set" "$out"
eq "check with no record: one line" 1 "$(grep -c . <<<"$out")"

# --- a commit on top of the reviewed one -------------------------------------------------------------------------------
mk top; rv set; commit b; NEW="$(g rev-parse HEAD)"
refused "a new commit" "$NEW"
contains "a new commit: names the reviewed commit" "$(short "$HEAD1")" "$out"
contains "a new commit: names the commit the branch holds" "$(short "$NEW")" "$out"
covered "the reviewed head itself" "$HEAD1"

# --- forget ------------------------------------------------------------------------------------------------------------
rv forget --branch "$BR"; eq "forget: exit" "$DONE" "$rc"
rv check --rev "$HEAD1" --branch "$BR"; eq "forget: nothing is covered any more" "$REFUSED" "$rc"
rv show --branch "$BR"; eq "forget: show has nothing" "$REFUSED" "$rc"

# --- merges of the base on top keep the review -------------------------------------------------------------------------
# merged NAME: develop moved, and BR holds a clean merge of it on top of the reviewed head.
merged() { mk "$1"; rv set --base "$DEV"; g checkout -q "$DEV"; commit c; g checkout -q "$BR"; at_date 2026-01-02T00:00:00Z g merge -q --no-edit "$DEV"; TIP="$(g rev-parse HEAD)"; }
merged clean; covered "a clean merge of the base" "$TIP" --base "$DEV"
g checkout -q "$DEV"; commit c; g checkout -q "$BR"; at_date 2026-01-03T00:00:00Z g merge -q --no-edit "$DEV"
covered "two clean merges of the base" "$(g rev-parse HEAD)" --base "$DEV"
merged remote
g update-ref refs/remotes/origin/"$DEV" "$DEV"; g update-ref refs/heads/"$DEV" "$DEV~1"
covered "the base is only at its remote-tracking ref" "$TIP" --base "$DEV"
merged edited
echo extra >"$repo/extra"; g add -A; at_date 2026-01-02T00:00:00Z g commit -q --amend --no-edit
refused "a merge with an extra edit" "$(g rev-parse HEAD)" --base "$DEV"
mk hand; rv set --base "$DEV"; g checkout -q "$DEV"; echo dev >"$repo/b"; g add -A; g commit -q -m dev-b; g checkout -q "$BR"
g merge -q --no-edit "$DEV" >/dev/null 2>&1; echo resolved >"$repo/b"; g add -A; g commit -q --no-edit
refused "a hand-resolved merge" "$(g rev-parse HEAD)" --base "$DEV"
grep -qiE 'merge|resol|new work' <<<"$out" || bad "a hand-resolved merge: the reason does not say what is wrong: $out"
mk other; rv set --base "$DEV"; g branch side "$DEV"; g checkout -q side; commit s; g checkout -q "$BR"; g merge -q --no-edit side
refused "a merge of a branch that is not the base" "$(g rev-parse HEAD)" --base "$DEV"
merged after; commit b; refused "a commit on top of a clean merge" "$(g rev-parse HEAD)" --base "$DEV"
# A git that cannot recompute a merge does not cover one.
merged oldgit
real="$(command -v git)"; mkdir -p "$tmp/oldbin"
printf '#!/bin/sh\ncase " $* " in *" merge-tree "*"--write-tree"*) echo "unknown option" >&2; exit %s ;; esac\nexec "%s" "$@"\n' "$NO_SUCH_EXIT" "$real" >"$tmp/oldbin/git"; chmod +x "$tmp/oldbin/git"
PATH="$tmp/oldbin:$PATH" refused "a git without merge-tree --write-tree" "$TIP" --base "$DEV"
PATH="$tmp/oldbin:$PATH" covered "a git without merge-tree still covers the head itself" "$HEAD1" --base "$DEV"

# --- which entry is in force for the owner's word ----------------------------------------------------------------------
readonly T1=2026-02-01T10:00:00.000Z WORD=2026-02-02T10:00:00.000Z T3=2026-02-03T10:00:00.000Z
# two NAME: two reviewed heads, recorded at T1 and T3.
two() { mk "$1"; rv_record "$repo" "$BR" "$HEAD1" "$ITEM" "" "$T1"; commit b 2026-02-02T12:00:00Z; HEAD2="$(g rev-parse HEAD)"; rv_record "$repo" "$BR" "$HEAD2" "$ITEM" "" "$T3"; }
two word
covered "the entry before the word" "$HEAD1" --word "$WORD"
refused "a commit recorded after the word" "$HEAD2" --word "$WORD"
covered "a later word" "$HEAD2" --word 2026-02-04T10:00:00.000Z
covered "without a word time, the last entry" "$HEAD2"
refused "without a word time, not an earlier one" "$HEAD1"
# Recorded after the word: it counts only when the commit was there before the word.
mk late; rv_record "$repo" "$BR" "$HEAD1" "$ITEM" "" "$T3"
covered "recorded after the word, committed before it" "$HEAD1" --word "$WORD"
mk same; commit b 2026-02-02T10:00:00Z; H="$(g rev-parse HEAD)"; rv_record "$repo" "$BR" "$H" "$ITEM" "" "$T3"
covered "committed in the second of the word" "$H" --word 2026-02-02T10:00:00.500Z
mk newer; commit b 2026-02-02T10:00:01Z; H="$(g rev-parse HEAD)"; rv_record "$repo" "$BR" "$H" "$ITEM" "" "$T3"
refused "committed after the word and then recorded" "$H" --word "$WORD"
contains "committed after the word: names it" "$(short "$H")" "$out"
covered "the same record under a newer word" "$H" --word 2026-02-04T10:00:00.000Z

# --- the dev branch is no base of its own: only its recorded head is covered ---------------------------------------------
printf '{"environments": {"dev": {"branch": "%s"}}}\n' "$DEV" >"$tmp/dev-project.json"
export AGENT_KIT_PROJECT="$tmp/dev-project.json"
mk ownbase; g branch main "$DEV"; g checkout -q "$DEV"; rv set; DEV_HEAD="$(g rev-parse HEAD)"
covered_dev() { rv check --rev "$2" --branch "$DEV" "${@:3}"; [ "$rc" = "$DONE" ] || bad "$1: want covered, got rc=$rc $out"; }
covered_dev "the recorded head of the dev branch" "$DEV_HEAD"
at_date 2026-01-02T00:00:00Z g merge -q --no-ff --no-edit "$BR"; M="$(g rev-parse HEAD)"
rv check --rev "$M" --branch "$DEV"
[ "$rc" = "$REFUSED" ] || bad "a feature merged into the dev branch after the review: want refused, got rc=$rc $out"
g checkout -q main; commit hot; g checkout -q "$DEV"; g reset -q --hard "$DEV_HEAD"; at_date 2026-01-03T00:00:00Z g merge -q --no-ff --no-edit main
covered_dev "a clean merge of an explicit other base" "$(g rev-parse HEAD)" --base main
unset AGENT_KIT_PROJECT

# --- nothing at or before the word: the first later entry whose commit is no newer than the word -------------------------
# A commit made after the word is recorded and refused; the branch goes back to an older commit, which is then recorded.
mk back; commit b 2026-02-02T12:00:00Z; N="$(g rev-parse HEAD)"; rv_record "$repo" "$BR" "$N" "$ITEM" "" "$T3"
refused "the newer commit" "$N" --word "$WORD"
g reset -q --hard "$HEAD1"
rv check --rev "$HEAD1" --branch "$BR" --word "$WORD"
[ "$rc" = "$REFUSED" ] || bad "the older commit, not recorded yet: want refused, got rc=$rc $out"
contains "the older commit: the advice says the word still holds" "still holds" "$out"
rv set; eq "the older commit: recording it" "$DONE" "$rc"
covered "after following that advice, under the same word" "$HEAD1" --word "$WORD"
refused "the newer commit stays refused" "$N" --word "$WORD"

[ "$fails" = 0 ] && echo "reviewed: all tests pass"
exit "$fails"
