#!/usr/bin/env bash
# kit/bin/landing/sweep's branch pass: a short-lived branch is deleted, locally and on the remote, only on positive proof:
# this landing names it at its commit (--just-landed), or the code host says its request merged into dev, at that commit,
# after the repository's first cleanup. Everything else that looks merged is listed and stays unless a person says
# --old-branches. Each "stays" case has a control branch or a later run that must delete, so a pass that does nothing fails.
# The code host is a stub driver (tests/lib/branch-cleanup-lib.sh); origin is a local bare repository.
#
# Interface fixed here: the lines `deleted branch NAME (<full sha>); to bring it back: <command>`, the same for `deleted
# remote branch`, `would delete ...`, `kept branch NAME: REASON`; the files in <git common dir>/agent-kit/; the refs
# refs/agent-kit/deleted/<branch>/<sha>.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2 MAC_BASH_MAJOR=3 ONE_LINE=1 COUNT_TWO_BRANCHES="Cleaned: 1 worktree(s), 0 process(es), 2 branch(es)"
readonly COUNT_ONE_BRANCH="Cleaned: 0 worktree(s), 0 process(es), 1 branch(es)"
readonly ONE_BACK=1 BISECT_BACK=3 TAB=$'\t'
# shellcheck disable=SC2034  # read inside the eval strings of no_log
readonly NO_WRITE=400 NO_READ=200 BACK_TO_RW=600 NO_WRITE_DIR=500 BACK_TO_RWX=700
readonly DATE_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}'
readonly ITEM_REFS=7 ITEM_LATER=8 AWK_BROKEN=2
readonly SET_BAD=('{"remove_merged_branches": "yes"}' '{"remove_merged_branches": true}' 'not json')
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
source "$src/tests/lib/branch-cleanup-lib.sh"
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi

deleted() {   # deleted NAME SHA LABEL: gone, and said so with the full commit and the command that brings it back
  branch_gone "$1" "$3"; contains "$3: says so" "$SAY_DEL $1 ($2); $SAY_BACK git branch $1 $2" "$out"
}
stays() { branch_kept "$1" "$2"; lacks "$2: not said deleted" "$SAY_DEL $1 (" "$out"; }
one_line() { same "$1: one line on stderr" "$ONE_LINE" "$(grep -c . <<<"$2")"; }
listed() { contains "$3: listed" "$SAY_KEPT $1: $2" "$out"; }
ready() {   # ready NAME...: each merged into develop, pushed, and proven by the host
  local n
  for n in "$@"; do merged "$n"; done
  with_origin "$@"
  for n in "$@"; do host_says_merged "$n"; done
}
proven() { merged "$1"; host_says_merged "$1"; }
both_kept() {   # both_kept NAME LABEL: local and on origin
  branch_kept "$1" "$2"
  [ -n "$(remote_sha "$1")" ] || { echo "  $2: the remote branch $1 is gone"; fails=$((fails+1)); }
}
both_gone() { branch_gone "$1" "$2"; same "$2: the remote branch $1 too" "" "$(remote_sha "$1")"; }
remote_kept() { [ -n "$(remote_sha "$1")" ] || { echo "  $2: the remote branch $1 is gone"; fails=$((fails+1)); }; }
log_line() {   # log_line KIND NAME SHA [COPY]: writes one line, as the kit does
  mkdir -p "$(state_dir)"; printf '%s\t%s\t%s\t%s%s\n' "$ISO_NEW" "$1" "$2" "$3" "${4:+$TAB$4}" >>"$(log_file)"
}
logged() { grep -q "$TAB$1$TAB$2$TAB$3${4:+$TAB$4}\$" "$(log_file)" 2>/dev/null || { echo "  log: no line $*"; fails=$((fails+1)); }; }

# --- usage -------------------------------------------------------------------------------------------------------------
mkrepo u
check "--branches is a mode" 0 "$(run --branches >/dev/null 2>&1; echo $?)"
same "--branches with nothing to do says nothing" "" "$(run --branches)"
check "--old-branches alone" "$EXIT_USAGE" "$(run --old-branches >/dev/null 2>&1; echo $?)"
check "--old-branches with --merged-into" "$EXIT_USAGE" "$(run --merged-into develop --old-branches >/dev/null 2>&1; echo $?)"
check "--branches with --prod" "$EXIT_USAGE" "$(run --branches --prod main >/dev/null 2>&1; echo $?)"
check "--just-landed without a commit" "$EXIT_USAGE" "$(run --branches --just-landed feat/x >/dev/null 2>&1; echo $?)"
check "--just-landed outside the branch modes" "$EXIT_USAGE" "$(run --just-landed feat/x HEAD >/dev/null 2>&1; echo $?)"
check "--just-landed in the released mode with --prod" "$EXIT_USAGE" "$(run --prod main --just-landed feat/x HEAD >/dev/null 2>&1; echo $?)"
contains "--help names --just-landed" "--just-landed" "$(run --help)"
contains "--help names --branches" "--branches" "$(run --help)"
contains "--help names --old-branches" "--old-branches" "$(run --help)"
contains "--help prints the whole header, to its last line" "Adapter: agent-kit.json" "$(run --help)"

# --- --landed: the branch of a removed worktree, and merged branches with no worktree ---------------------------------------
hosted a; baseline "$BASELINE_ANCIENT"
g worktree add -q -b feat/inwt "$(wt inwt)" develop; echo x >"$(wt inwt)/x.txt"; git -C "$(wt inwt)" add -A; at "$T_NEW" git -C "$(wt inwt)" commit -q -m x; merge feat/inwt; host_says_merged feat/inwt
proven feat/loose
work feat/open
inwt="$(sha_of feat/inwt)"; loose="$(sha_of feat/loose)"
refs_before="$(snapshot_refs)"
out="$(run --landed --dry-run)"; check "dry run" 0 "$?"
contains "dry run: the worktree" "would remove worktree $(wt inwt) (feat/inwt)" "$out"
contains "dry run: its branch" "$SAY_WOULD feat/inwt (${inwt:0:$SHORT}" "$out"
contains "dry run: the loose branch" "$SAY_WOULD feat/loose (${loose:0:$SHORT}" "$out"
lacks "dry run: an unmerged branch is not listed" "feat/open" "$out"
lacks "dry run: nothing claimed done" "$SAY_DEL" "$out"
same "dry run changes no ref" "$refs_before" "$(snapshot_refs)"; exists "dry run keeps the worktree" "$(wt inwt)"
absent "dry run writes no log" "$(log_file)"
out="$(run --landed)"; check "--landed" 0 "$?"
deleted feat/inwt "$inwt" "the branch of a removed worktree"
deleted feat/loose "$loose" "a merged branch with no worktree"
stays feat/open "an unmerged branch"
branch_kept develop "the dev branch"; branch_kept main "main"
same "the last line counts branches" "$COUNT_TWO_BRANCHES" "$(tail -n 1 <<<"$out")"
# the log
log="$(cat "$(log_file)" 2>/dev/null)"
for pair in "feat/inwt $inwt" "feat/loose $loose"; do
  set -- $pair
  grep -Eq "${DATE_RE}[^$TAB]*${TAB}local$TAB$1$TAB$2\$" <<<"$log" || { echo "  log: no dated local line for $1 $2: $log"; fails=$((fails+1)); }
  same "a ref keeps the commit of $1" "$2" "$(g rev-parse --verify --quiet "refs/agent-kit/deleted/$1/$2")"
done
# the printed command brings it back, and it stays
back="$(sed -n "s/^$SAY_DEL feat\/loose .*; $SAY_BACK //p" <<<"$out")"
( cd "$repo" && eval "$back" ); same "the printed command brings it back" "$loose" "$(sha_of feat/loose)"
for mode in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD" "$OPT_BRANCHES $OPT_JUST feat/loose $loose"; do
  run $mode >/dev/null; branch_kept feat/loose "a restored branch, $mode"
done
# only branches went: the line is still printed
hosted only; baseline "$BASELINE_ANCIENT"; proven feat/solo
out="$(run --landed)"
same "only branches: the count line" "$COUNT_ONE_BRANCH" "$(tail -n 1 <<<"$out")"

# a name a shell would act on is printed quoted: pasting the line runs nothing
hosted quoting; baseline "$BASELINE_ANCIENT"; odd='feat/$(touch$IFS"pwned")'; work "$odd"; merge "$odd"; sha="$(sha_of "$odd")"
jq -nc --arg h "$sha" --arg t "$ISO_NEW" '{protected: false, open: false, merged: [{head: $h, base: "develop", merged_at: $t, url: "u"}]}' >"$HOST_DIR/${odd//\//%}.json"
out="$(run --branches)"; branch_gone "$odd" "an odd name"
back="$(sed -n "s/^$SAY_DEL .*; $SAY_BACK //p" <<<"$out")"
( cd "$repo" && eval "$back" ); same "an odd name: the printed command brings it back" "$sha" "$(sha_of "$odd")"
absent "an odd name: nothing in it ran" "$repo/pwned"

# --- --branches: the branch pass alone ------------------------------------------------------------------------------------------
hosted b1; baseline "$BASELINE_ANCIENT"
g worktree add -q -b feat/held "$(wt held)" develop; echo x >"$(wt held)/x.txt"; git -C "$(wt held)" add -A; at "$T_NEW" git -C "$(wt held)" commit -q -m x; merge feat/held; host_says_merged feat/held
proven feat/free; free="$(sha_of feat/free)"
out="$(run --branches)"; check "--branches" 0 "$?"
deleted feat/free "$free" "--branches"
stays feat/held "a branch its worktree holds"; exists "--branches removes no worktree" "$(wt held)"
# the released mode deletes no branch
hosted plainmode; baseline "$BASELINE_ANCIENT"; proven feat/x
g checkout -q main; g merge -q --no-ff -m Release develop; g checkout -q develop
out="$(run)"; check "plain sweep" 0 "$?"; stays feat/x "plain sweep"
run --branches >/dev/null; branch_gone feat/x "control: --branches takes it"

# --- what only git shows merged is listed, not deleted ----------------------------------------------------------------------
mkrepo gitonly; baseline "$BASELINE_ANCIENT"
merged feat/noff; work feat/ff; g merge -q --ff-only feat/ff; work feat/7-sq; squash feat/7-sq "$T_NEW" "#$ITEM_REFS"
before="$(snapshot_refs)"
for mode in --branches --landed; do
  out="$(run $mode)"; check "git only, $mode" 0 "$?"; same "git only, $mode: nothing is deleted" "$before" "$(snapshot_refs)"
done
out="$(run --branches --dry-run)"
for n in feat/noff feat/ff feat/7-sq; do listed "$n" "$SAY_UNPROVEN" "git only: $n"; done
contains "git only: names the option" "--old-branches" "$out"; lacks "git only: would delete nothing" "$SAY_WOULD_ANY" "$out"
run --branches "$OPT_OLD" >/dev/null
for n in feat/noff feat/ff feat/7-sq; do branch_gone "$n" "git only: --old-branches, for a person"; done

# --- this landing, named by branch and commit ---------------------------------------------------------------------------------
# no baseline, no origin, no host: the claim alone is the proof
claims() { run --branches "$OPT_JUST" "$1" "$2"; }
for how in noff ff squash; do
  mkrepo "claim-$how"; work feat/x; work feat/control; sha="$(sha_of feat/x)"
  case "$how" in
    noff) merge feat/x ;;
    ff) g merge -q --ff-only feat/x ;;
    squash) squash feat/x ;;
  esac
  out="$(claims feat/x "$sha")"; check "claim $how" 0 "$?"
  deleted feat/x "$sha" "claim $how"; branch_kept feat/control "claim $how: another branch"
done
# the commit may be short, and the branch name has to match
mkrepo claim-names; work feat/x; merge feat/x; sha="$(sha_of feat/x)"; g branch feat/twin "$sha"
claims feat/other "$sha" >/dev/null; branch_kept feat/x "a claim of another name"
claims feat/twin "$sha" >/dev/null; branch_kept feat/twin "a branch with no work of its own"; branch_kept feat/x "a claim of another name, twin"
claims feat/x "${sha:0:$SHORT}" >/dev/null; branch_gone feat/x "a short commit names the same one"
# claims git cannot confirm delete nothing
mkrepo claim-bad; work feat/moved; merge feat/moved; first="$(sha_of feat/moved)"; again feat/moved
work feat/never; never="$(sha_of feat/never)"
g branch feat/new develop
before="$(snapshot_refs)"
for pair in "feat/moved $first" "feat/moved $(sha_of feat/moved)" "feat/never $never" "feat/never $(g rev-parse develop)" \
    "feat/new $(sha_of feat/new)" "feat/never not-a-commit" "feat/gone $first"; do
  set -- $pair
  out="$(claims "$1" "$2")"; check "bad claim $pair" 0 "$?"; same "bad claim $pair deletes nothing" "$before" "$(snapshot_refs)"
done
# a claim obeys every other guard
hosted claim-guards; ready feat/prot feat/openreq feat/held feat/x
answer feat/prot true false; answer feat/openreq false true; rm "$HOST_DIR/feat%held.json" "$HOST_DIR/feat%x.json"
g worktree add -q "$(wt held)" feat/held
for n in feat/prot feat/openreq feat/held develop main; do
  claims "$n" "$(sha_of "$n")" >/dev/null; both_kept "$n" "a claim and a guard: $n"
done
echo "$HOST_FAILED" >"$HOST_DIR/mode"; claims feat/x "$(sha_of feat/x)" >/dev/null 2>&1; both_kept feat/x "a claim and a host that cannot answer"
rm "$HOST_DIR/mode"; echo "$SET_NONE" >"$settings"; claims feat/x "$(sha_of feat/x)" >/dev/null; both_kept feat/x "a claim and the setting none"
rm "$settings"
claims feat/x "$(sha_of feat/x)" >/dev/null; branch_gone feat/x "control: the claim deletes"
remote_kept feat/x "a claim with no host proof leaves the remote"
# with the host's proof at the remote tip, the claim takes the remote too, whatever the baseline
hosted claim-remote; baseline "$(date +%s)"; ready feat/x; sha="$(sha_of feat/x)"
out="$(claims feat/x "$sha")"; both_gone feat/x "a claim with host proof"
contains "says the remote branch, the commit and the command" "$SAY_DEL_REMOTE feat/x ($sha); $SAY_BACK git push origin $sha:refs/heads/feat/x" "$out"
back="$(sed -n "s/^$SAY_DEL_REMOTE .*; $SAY_BACK //p" <<<"$out")"
( cd "$repo" && eval "$back" >/dev/null 2>&1 ); same "the printed command brings the remote branch back" "$sha" "$(remote_sha feat/x)"

# --- what looks merged at all: even --old-branches takes nothing else ----------------------------------------------------------
mkrepo p; baseline "$BASELINE_ANCIENT"
g branch feat/new develop                                              # new, at the dev tip
work feat/other; merge feat/other
g branch feat/fromold "develop~$ONE_BACK"                                        # new, at an older dev commit
g branch feat/brought "develop~$ONE_BACK"; g checkout -q feat/brought; g merge -q --ff-only develop; g checkout -q develop   # no work of its own
work feat/noreflog; merge feat/noreflog; g reflog expire --expire=now refs/heads/feat/noreflog
merged feat/control
out="$(run --branches "$OPT_OLD")"; check "proof" 0 "$?"
branch_gone feat/control "control"; branch_gone feat/other "control, another merge"
for n in feat/new feat/fromold feat/brought feat/noreflog; do stays "$n" "no work or no proof"; done

# a squash landing that carries the item's Refs trailer, and one that does not
mkrepo sq; baseline "$BASELINE_ANCIENT"
work feat/7-a "$T_OLD"; squash feat/7-a "$T_NEW" "#$ITEM_REFS"
work feat/noid "$T_OLD"; squash feat/noid "$T_NEW"
work feat/8-later "$T_OLD"; squash feat/8-later "$T_NEW" "#$ITEM_LATER"; again feat/8-later "$((T_NEW + FUTURE_SECONDS))"
a="$(sha_of feat/7-a)"
out="$(run --branches "$OPT_OLD")"; check "squash" 0 "$?"
deleted feat/7-a "$a" "a squash landing with Refs"
stays feat/noid "a squash git cannot prove, and no host"; stays feat/8-later "a commit after the squash"
same "a squash-merged tip has its ref" "$a" "$(g rev-parse --verify --quiet "refs/agent-kit/deleted/feat/7-a/$a")"
g reflog expire --expire=now --all; g gc -q --prune=now
check "the squash-merged tip survives gc" 0 "$(g cat-file -e "$a^{commit}" 2>/dev/null; echo $?)"

# a commit made after a merge commit
mkrepo late; baseline "$BASELINE_ANCIENT"
merged feat/late; again feat/late; merged feat/control
out="$(run --branches "$OPT_OLD")"; branch_gone feat/control "control"; stays feat/late "a commit after the merge"

# the host's proof: only the current commit, only into the dev branch
hosted hp; baseline "$BASELINE_ANCIENT"
for n in feat/ok feat/oldhead feat/otherbase feat/nothing; do work "$n" "$T_OLD"; squash "$n" "$T_NEW"; done
host_says_merged feat/ok
host_says_merged feat/oldhead; again feat/oldhead                      # merged at the earlier commit
host_says_merged feat/otherbase "" main
ok="$(sha_of feat/ok)"
out="$(run --branches)"; check "host proof" 0 "$?"
deleted feat/ok "$ok" "a squash the host proves"
stays feat/oldhead "a commit after the request merged"
stays feat/otherbase "merged into another branch than dev"
stays feat/nothing "no merged request"
run --branches "$OPT_OLD" >/dev/null
for n in feat/oldhead feat/otherbase feat/nothing; do branch_kept "$n" "--old-branches without proof"; done
out="$(run --branches --dry-run)"; listed feat/oldhead "it has commits its merged request does not hold" "a later commit"
# two merged requests of one name: the one at the current commit counts
hosted hp2; baseline "$BASELINE_ANCIENT"; work feat/twice "$T_OLD"; squash feat/twice; first="$(sha_of feat/twice)"; again feat/twice
jq -nc --arg a "$first" --arg b "$(sha_of feat/twice)" --arg t "$ISO_NEW" \
  '{protected: false, open: false, merged: [{head: $a, base: "develop", merged_at: $t, url: "u1"}, {head: $b, base: "develop", merged_at: $t, url: "u2"}]}' >"$HOST_DIR/feat%twice.json"
out="$(run --branches)"; branch_gone feat/twice "the second merged request proves the second tip"

# --- open and stacked requests, protected, long-lived (Done when 3) -----------------------------------------------------------
hosted o; baseline "$BASELINE_ANCIENT"
for n in feat/openreq feat/prot feat/control; do merged "$n"; done
host_says_merged feat/control
answer feat/openreq false true "$(sha_of feat/openreq)"   # open: the source or the target of an open request (a stacked one)
answer feat/prot true false "$(sha_of feat/prot)"
out="$(run --branches)"; check "open and protected" 0 "$?"
branch_gone feat/control "control"
stays feat/openreq "an open request"; stays feat/prot "a host-protected branch"
out="$(run --branches --dry-run)"
contains "dry run names the open request's branch" "$SAY_KEPT feat/openreq: " "$out"
contains "dry run names the protected branch" "$SAY_KEPT feat/prot: " "$out"
# the host's proof does not override an open request
work feat/sq "$T_OLD"; squash feat/sq; answer feat/sq false true "$(sha_of feat/sq)"
out="$(run --branches)"; stays feat/sq "merged by the host, with a request stacked on it"

# every long-lived name stays, though each is merged with work of its own and the host agrees. `release` and `release/1.2`
# cannot both be refs, so there are two repositories.
readonly ENVS='{"environments": {"dev": {"branch": "integration"}, "test": {"branch": "qa"}, "prod": {"branch": "live"}}, "code_host": {"driver": "bash \"$HOST_STUB\""}}'
readonly DEVB=integration DEFAULTB=trunk
readonly LONG_A="main master develop dev release production prod staging qa live trunk"
readonly LONG_B="release/1.2"
long_lived() {   # long_lived REPO-NAME NAMES
  local n scratch="$tmp/scratch"
  export HOST_DIR="$tmp/$1.host"; mkdir -p "$HOST_DIR"; : >"$HOST_DIR/calls"; echo "$DEFAULTB" >"$HOST_DIR/default"
  repo="$tmp/$1"; git init -q -b seed "$repo"; g config user.email t@example.com; g config user.name t
  printf '%s\n' "$ENVS" >"$repo/agent-kit.json"; g add -A; at "$T_OLD" g commit -q -m C0; g branch "$DEVB"; g checkout -q "$DEVB"; g branch -q -D seed
  baseline "$BASELINE_ANCIENT"
  for n in $2 feat/control; do
    g worktree add -q -b "$n" "$scratch" "$DEVB"
    echo "$n" >"$scratch/${n//\//_}.txt"; git -C "$scratch" add -A; at "$T_NEW" git -C "$scratch" commit -q -m "$n"; g worktree remove "$scratch"
    merge "$n"; host_says_merged "$n" "" "$DEVB"
  done
  bare="$repo.git"; git init -q --bare -b "$DEVB" "$bare"; g remote add origin "$bare"; g push -q origin "$DEVB" $2 feat/control
  if g show-ref -q --verify "refs/heads/$DEFAULTB"; then
    git -C "$bare" symbolic-ref HEAD "refs/heads/$DEFAULTB"
  fi
  g checkout -q --detach "$DEVB"          # no name is kept merely by being checked out
  out="$(run "$OPT_BRANCHES" "$OPT_OLD")"; check "long-lived $1" 0 "$?"
  branch_gone feat/control "$1: control"; same "$1: control: the remote branch too" "" "$(remote_sha feat/control)"
  for n in $2 "$DEVB"; do
    branch_kept "$n" "long-lived"; [ -n "$(remote_sha "$n")" ] || { echo "  long-lived: the remote $n is gone"; fails=$((fails+1)); }
  done
}
long_lived ll "$LONG_A"
long_lived ll2 "$LONG_B"

# --- a branch checked out in a worktree that stays (Done when 3) ------------------------------------------------------------------
hosted wts; baseline "$BASELINE_ANCIENT"
item() { g worktree add -q -b "$1" "$(wt "${1#feat/}")" develop; echo "$1" >"$(wt "${1#feat/}")/f.txt"; git -C "$(wt "${1#feat/}")" add -A; at "$T_NEW" git -C "$(wt "${1#feat/}")" commit -q -m "$1"; merge "$1"; }
item feat/dirty; echo wip >"$(wt dirty)/wip.txt"
item feat/locked; g worktree lock "$(wt locked)"
item feat/here
item feat/rebasing
( cd "$(wt rebasing)" && GIT_SEQUENCE_EDITOR=: git rebase -q -i --exec false "HEAD~$ONE_BACK" >/dev/null 2>&1 )
same "fixture: the rebase left a detached HEAD" "" "$(git -C "$(wt rebasing)" symbolic-ref -q HEAD)"
# bisect needs commits to choose from
g worktree add -q -b feat/bisecting "$(wt bisecting)" develop
for n in one two three; do echo "$n" >"$(wt bisecting)/$n.txt"; git -C "$(wt bisecting)" add -A; at "$T_NEW" git -C "$(wt bisecting)" commit -q -m "$n"; done
merge feat/bisecting
( cd "$(wt bisecting)" && git bisect start >/dev/null 2>&1 && git bisect bad HEAD >/dev/null 2>&1 && git bisect good "HEAD~$BISECT_BACK" >/dev/null 2>&1 )
same "fixture: the bisect left a detached HEAD" "" "$(git -C "$(wt bisecting)" symbolic-ref -q HEAD)"
g worktree add -q -b feat/outside "$tmp/elsewhere/w" develop; echo o >"$tmp/elsewhere/w/o.txt"; git -C "$tmp/elsewhere/w" add -A; at "$T_NEW" git -C "$tmp/elsewhere/w" commit -q -m o; merge feat/outside
merged feat/mainfolder; g checkout -q feat/mainfolder
merged_from() { git -C "$repo" worktree add -q -b feat/control "$tmp/ctl" develop && echo c >"$tmp/ctl/c.txt" && git -C "$tmp/ctl" add -A && at "$T_NEW" git -C "$tmp/ctl" commit -q -m c && git -C "$repo" worktree remove "$tmp/ctl"; }
g checkout -q develop; merged_from; merge feat/control
for n in dirty locked here rebasing bisecting outside mainfolder control; do host_says_merged "feat/$n"; done
g checkout -q feat/mainfolder
out="$(DIR="$(wt here)" run --landed)"; check "worktrees that stay" 0 "$?"
branch_gone feat/control "control"
stays feat/dirty "a dirty worktree"; stays feat/locked "a locked worktree"; stays feat/here "the worktree it runs in"
stays feat/rebasing "a branch being rebased"; stays feat/bisecting "a branch being bisected"
stays feat/outside "a worktree outside the session folders"; stays feat/mainfolder "the main folder's branch"
out="$(DIR="$(wt here)" run --branches --old-branches)"
for n in dirty locked here rebasing bisecting outside mainfolder; do stays "feat/$n" "--old-branches does not force: $n"; done
out="$(DIR="$(wt here)" run --landed --dry-run)"
for n in dirty rebasing bisecting; do contains "dry run names $n" "$SAY_KEPT feat/$n: " "$out"; lacks "dry run: would not delete $n" "$SAY_WOULD feat/$n " "$out"; done

# --- the branch moved between the check and the delete ---------------------------------------------------------------------------
hosted mv; baseline "$BASELINE_ANCIENT"
proven feat/racing; proven feat/control
tree="$(g rev-parse 'feat/racing^{tree}')"; new="$(at "$T_NEW" g commit-tree "$tree" -p "$(sha_of feat/racing)" -m "work made during the run")"
printf '#!/bin/sh\n[ "$1" != feat/racing ] || git -C "%s" update-ref refs/heads/feat/racing "%s"\n' "$repo" "$new" >"$HOST_DIR/hook"; chmod +x "$HOST_DIR/hook"
out="$(run --branches)"; check "moved during the run" 0 "$?"
branch_gone feat/control "control"
branch_kept feat/racing "moved during the run"; same "it holds the new commit" "$new" "$(sha_of feat/racing)"

# --- the baseline: only the host's merge time counts, and only for what was merged after the first run --------------------------
hosted first
proven feat/old
g worktree add -q -b feat/oldwt "$(wt oldwt)" develop; echo x >"$(wt oldwt)/x.txt"; git -C "$(wt oldwt)" add -A; at "$T_NEW" git -C "$(wt oldwt)" commit -q -m x; merge feat/oldwt; host_says_merged feat/oldwt
work feat/gitonly; merge feat/gitonly
old="$(sha_of feat/old)"
out="$(run --landed --dry-run)"; check "no baseline, dry run" 0 "$?"
absent "a dry run records nothing" "$(since_file)"
listed feat/old "$SAY_OLD" "no baseline, dry run: old"
listed feat/gitonly "$SAY_UNPROVEN" "no baseline, dry run: git only"
contains "no baseline, dry run: names the option" "--old-branches" "$out"
lacks "no baseline, dry run: deletes nothing" "$SAY_WOULD feat/old " "$out"
out="$(run --branches --old-branches --dry-run)"
contains "--old-branches --dry-run lists them" "$SAY_WOULD feat/old (${old:0:$SHORT}" "$out"
branch_kept feat/old "--old-branches --dry-run"; absent "--old-branches --dry-run records nothing" "$(since_file)"
t0="$(date +%s)"
out="$(run --landed)"; check "the first run" 0 "$?"
t1="$(date +%s)"
since="$(cat "$(since_file)" 2>/dev/null)"
{ grep -Eqx '[0-9]+' <<<"$since" && [ "$since" -ge "$t0" ] && [ "$since" -le "$t1" ]; } || { echo "  the first run records when it started: got [$since], between $t0 and $t1"; fails=$((fails+1)); }
for n in feat/old feat/oldwt feat/gitonly; do stays "$n" "merged before the first run"; done
absent "the old worktree still goes" "$(wt oldwt)"
out="$(run --branches)"; stays feat/old "a second run"; same "the baseline is not moved" "$since" "$(cat "$(since_file)")"
work feat/later; merge feat/later; later="$(sha_of feat/later)"; host_says_merged feat/later "" develop "$ISO_FUTURE"
out="$(run --branches)"
deleted feat/later "$later" "merged after the first run"; stays feat/old "still old"
out="$(run --branches --old-branches)"; check "--old-branches" 0 "$?"
deleted feat/old "$old" "--old-branches"; branch_gone feat/oldwt "--old-branches"; branch_gone feat/gitonly "--old-branches"

# strictly after, by the host's word; a commit's own time says nothing
hosted since; baseline "$T_BASE"
for n in feat/before feat/exactly feat/after feat/notime; do work "$n" "$T_NEW"; merge "$n"; done
host_says_merged feat/before "" develop "$ISO_OLD"; host_says_merged feat/exactly "" develop "$ISO_BASE"
host_says_merged feat/after "" develop "$ISO_NEW"; host_says_merged feat/notime "" develop "$NO_TIME"
# two requests merged the same commit: the older one decides
work feat/twice; merge feat/twice
jq -nc --arg h "$(sha_of feat/twice)" --arg a "$ISO_OLD" --arg b "$ISO_NEW" \
  '{protected: false, open: false, merged: [{head: $h, base: "develop", merged_at: $a, url: "u1"}, {head: $h, base: "develop", merged_at: $b, url: "u2"}]}' >"$HOST_DIR/feat%twice.json"
with_origin feat/before feat/exactly feat/after feat/notime feat/twice
out="$(run --branches)"; check "baseline rules" 0 "$?"
both_gone feat/after "the host merged it after the baseline"
for n in feat/before feat/exactly feat/notime feat/twice; do both_kept "$n" "not merged after the baseline"; done
out="$(run --branches --dry-run)"; for n in feat/before feat/exactly feat/notime feat/twice; do listed "$n" "$SAY_OLD" "$n"; done
run --branches "$OPT_OLD" >/dev/null; both_gone feat/before "--old-branches takes it, remote too"

# --- the remote branch (Done when 5) ----------------------------------------------------------------------------------------------
hosted r; baseline "$BASELINE_ANCIENT"
for n in feat/both feat/moved feat/noproof feat/remoteonly feat/openreq feat/prot; do merged "$n"; done
with_origin feat/both feat/moved feat/noproof feat/remoteonly feat/openreq feat/prot
for n in feat/both feat/moved feat/remoteonly; do host_says_merged "$n"; done
answer feat/openreq false true "$(sha_of feat/openreq)"; answer feat/prot true false "$(sha_of feat/prot)"
git clone -q "$bare" "$tmp/r-other"; git -C "$tmp/r-other" config user.email t@example.com; git -C "$tmp/r-other" config user.name t
git -C "$tmp/r-other" checkout -q feat/moved; echo pushed >"$tmp/r-other/pushed.txt"; git -C "$tmp/r-other" add -A; git -C "$tmp/r-other" commit -q -m pushed; git -C "$tmp/r-other" push -q origin feat/moved
movedtip="$(remote_sha feat/moved)"; both="$(sha_of feat/both)"; g branch -q -D feat/remoteonly
out="$(run --branches --dry-run)"
contains "dry run: the remote branch" "$SAY_WOULD_REMOTE feat/both (${both:0:$SHORT}" "$out"
lacks "dry run: not a moved remote" "$SAY_WOULD_REMOTE feat/moved" "$out"
same "dry run leaves the remote" "$both" "$(remote_sha feat/both)"
out="$(run --branches)"; check "remote" 0 "$?"
branch_gone feat/both "remote"; same "the remote branch is gone" "" "$(remote_sha feat/both)"
contains "says the remote branch is gone" "$SAY_DEL_REMOTE feat/both (${both:0:$SHORT}" "$out"
logged remote feat/both "$both" copy
same "a remote tip that moved stays" "$movedtip" "$(remote_sha feat/moved)"
[ -n "$(remote_sha feat/noproof)" ] || { echo "  no host proof: the remote branch is gone"; fails=$((fails+1)); }
branch_kept feat/noproof "git proof alone deletes nothing"
run --branches "$OPT_OLD" >/dev/null; branch_gone feat/noproof "--old-branches takes the local one"
remote_kept feat/noproof "--old-branches without host proof leaves the remote"
[ -n "$(remote_sha feat/remoteonly)" ] || { echo "  no local branch: the remote one is not this run's to delete"; fails=$((fails+1)); }
for n in feat/openreq feat/prot; do [ -n "$(remote_sha "$n")" ] || { echo "  $n: the remote branch is gone"; fails=$((fails+1)); }; done

# the remote moves while the run looks: the tip is no longer the merged commit
hosted rl; baseline "$BASELINE_ANCIENT"; merged feat/racing; with_origin feat/racing; host_says_merged feat/racing
tree="$(g rev-parse 'feat/racing^{tree}')"; new="$(at "$T_NEW" g commit-tree "$tree" -p "$(sha_of feat/racing)" -m "pushed during the run")"
g push -q "$bare" "$new:refs/heads/holding"
printf '#!/bin/sh\ngit -C "%s" update-ref refs/heads/feat/racing "%s"\n' "$bare" "$new" >"$HOST_DIR/hook"; chmod +x "$HOST_DIR/hook"
out="$(run --branches)"; check "remote moved during the run" 0 "$?"
same "the remote keeps the pushed commit" "$new" "$(remote_sha feat/racing)"
branch_gone feat/racing "the local one had proof"

# the remote moves between the look and the push: the lease holds, and the log line is taken back
hosted lease; baseline "$BASELINE_ANCIENT"; ready feat/racing
tree="$(g rev-parse 'feat/racing^{tree}')"; new="$(at "$T_NEW" g commit-tree "$tree" -p "$(sha_of feat/racing)" -m "pushed during the push")"
g push -q "$bare" "$new:refs/heads/holding"; sha="$(sha_of feat/racing)"
printf '#!/bin/sh\nexec git -C "%s" update-ref refs/heads/feat/racing "%s"\n' "$bare" "$new" >"$repo/.git/hooks/pre-push"; chmod +x "$repo/.git/hooks/pre-push"
err="$(run_err --branches)"; check "the lease" 0 "$?"
same "the lease: the remote keeps the pushed commit" "$new" "$(remote_sha feat/racing)"
one_line "the lease" "$err"; logged failed-remote feat/racing "$sha" copy

# a refused or unreachable remote is one line, and nothing fails
hosted rr; baseline "$BASELINE_ANCIENT"; merged feat/x; with_origin feat/x; host_says_merged feat/x
git -C "$bare" config receive.denyDeletes true
err="$(run_err --branches)"; check "remote refuses" 0 "$?"
one_line "remote refuses" "$err"; contains "remote refuses: names the branch" "feat/x" "$err"
branch_gone feat/x "local deletion still happens"
[ -n "$(remote_sha feat/x)" ] || { echo "  refused deletion: the remote branch is gone"; fails=$((fails+1)); }
logged failed-remote feat/x "$(g rev-parse "refs/agent-kit/deleted/feat/x/$(remote_sha feat/x)")" copy
hosted off; baseline "$BASELINE_ANCIENT"; merged feat/x; with_origin feat/x; host_says_merged feat/x
g remote set-url origin "$tmp/no-such.git"
for mode in "--landed" "$OPT_BRANCHES $OPT_OLD" "$OPT_BRANCHES $OPT_JUST feat/x $(sha_of feat/x)"; do
  out="$(run $mode)"; check "offline $mode" 0 "$?"; both_kept feat/x "offline, $mode"
  lacks "offline $mode: nothing claimed" "$SAY_DEL" "$out"
done
contains "offline: says why" "default branch cannot be found out" "$(run --branches --dry-run)"
g remote set-url origin "$bare"; run --branches >/dev/null; both_gone feat/x "control: origin answers again"

# --- a host that cannot answer: every branch stays ------------------------------------------------------------------------------
for mode in "$HOST_FAILED" "$HOST_NO_COMMAND" garbage; do
  hosted "f$mode"; baseline "$BASELINE_ANCIENT"; proven feat/proven; echo "$mode" >"$HOST_DIR/mode"
  run --branches "$OPT_OLD" >/dev/null; branch_kept feat/proven "host $mode: --old-branches too"
  err="$(run_err --branches)"; check "host $mode" 0 "$?"
  branch_kept feat/proven "host $mode: even what git proves"; one_line "host $mode" "$err"
  out="$(run --branches --dry-run)"; contains "host $mode: dry run keeps it" "$SAY_KEPT feat/proven: " "$out"
  lacks "host $mode: nothing would go" "$SAY_WOULD_ANY" "$out"
  rm "$HOST_DIR/mode"; out="$(run --branches)"; branch_gone feat/proven "control: the host answers again"
done
hosted none; baseline "$BASELINE_ANCIENT"; merged feat/proven; work feat/sq "$T_OLD"; squash feat/sq; echo "$HOST_NONE" >"$HOST_DIR/mode"
err="$(run_err --branches)"; check "host without requests" 0 "$?"
branch_kept feat/proven "no requests on the host: git proof only lists"
same "exit 3 is silent" "" "$err"
out="$(run --branches --dry-run)"; listed feat/proven "$SAY_UNPROVEN" "no requests on the host"
run --branches "$OPT_OLD" >/dev/null; branch_gone feat/proven "--old-branches"; branch_kept feat/sq "...and only git proof"

# --- the list of merged requests: not whole, it deletes nothing ----------------------------------------------------------------
for mode in cut "$HOST_FAILED" "$HOST_NO_COMMAND" garbage; do
  hosted "list-$mode"; baseline "$BASELINE_ANCIENT"; ready feat/a feat/b; echo "$mode" >"$HOST_DIR/merged-mode"
  for how in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD" --landed; do
    out="$(run $how)"; check "list $mode, $how" 0 "$?"
    both_kept feat/a "list $mode, $how"; both_kept feat/b "list $mode, $how"
  done
  err="$(run_err --branches)"; one_line "list $mode" "$err"; contains "list $mode: says why" "did not answer" "$err"
  out="$(run --branches --dry-run)"; lacks "list $mode: nothing would go" "$SAY_WOULD_ANY" "$out"
  # right after a landing no list is needed: the landed branch alone is asked about
  : >"$HOST_DIR/calls"; run --branches "$OPT_JUST" feat/a "$(sha_of feat/a)" >/dev/null
  both_gone feat/a "list $mode: the landed branch"; both_kept feat/b "list $mode: another branch after a landing"
  lacks "after a landing: no list" "merged " "$(cat "$HOST_DIR/calls")"
  lacks "after a landing: no other branch is asked about" "branch feat/b" "$(cat "$HOST_DIR/calls")"
  rm "$HOST_DIR/merged-mode"; run --branches >/dev/null; both_gone feat/b "control: the list is whole again"
done
# a driver that says 3 for the list alone still has its protected and open answers heeded
hosted list-none; baseline "$BASELINE_ANCIENT"; ready feat/prot feat/openreq feat/control
answer feat/prot true false; answer feat/openreq false true; echo "$HOST_NONE" >"$HOST_DIR/merged-mode"
rm "$HOST_DIR/feat%control.json"
run --branches >/dev/null; both_kept feat/control "no list: nothing by the scan"
for n in feat/prot feat/openreq; do
  run --landed "$OPT_JUST" "$n" "$(sha_of "$n")" >/dev/null; both_kept "$n" "no list, a claim: $n"
done
run --branches "$OPT_OLD" >/dev/null
both_kept feat/prot "no list, --old-branches: protected"; both_kept feat/openreq "no list, --old-branches: an open request"
branch_gone feat/control "no list: --old-branches takes what git proves"

# only a branch the list names is asked about
hosted asked; baseline "$BASELINE_ANCIENT"; ready feat/listed; work feat/unlisted
run --branches >/dev/null; both_gone feat/listed "a listed branch"
contains "the listed branch is asked about" "branch feat/listed" "$(cat "$HOST_DIR/calls")"
lacks "an unlisted branch is not asked about" "branch feat/unlisted" "$(cat "$HOST_DIR/calls")"

# --- the machine setting (Done when 8) --------------------------------------------------------------------------------------------
hosted s; merged feat/x; with_origin feat/x; host_says_merged feat/x "" develop "$ISO_FUTURE"
g worktree add -q -b feat/wt "$(wt wt)" develop; echo x >"$(wt wt)/x.txt"; git -C "$(wt wt)" add -A; at "$T_NEW" git -C "$(wt wt)" commit -q -m x; merge feat/wt; host_says_merged feat/wt "" develop "$ISO_FUTURE"
echo "$SET_NONE" >"$settings"
out="$(run --landed)"; check "none" 0 "$?"
branch_kept feat/x none; branch_kept feat/wt "none: the removed worktree's branch"; absent "none: worktrees still go (another setting)" "$(wt wt)"
[ -n "$(remote_sha feat/x)" ] || { echo "  none: the remote branch is gone"; fails=$((fails+1)); }
absent "none records no baseline" "$(since_file)"; absent "none writes no log" "$(log_file)"
out="$(run --branches --dry-run)"; contains "none, dry run: kept, with the setting as the reason" "$SAY_KEPT feat/x: " "$out"
contains "none, dry run: names the setting" "$SETTING_KEY" "$out"; lacks "none, dry run: would delete nothing" "$SAY_WOULD_ANY" "$out"
baseline "$BASELINE_ANCIENT"; out="$(run --branches --old-branches)"; branch_kept feat/x "none beats --old-branches"
# a value that is neither: nothing goes, one line says so
for bad in "${SET_BAD[@]}"; do
  printf '%s' "$bad" >"$settings"; err="$(run_err --branches)"; check "settings $bad" 0 "$?"
  branch_kept feat/x "settings $bad"; [ -n "$err" ] || { echo "  settings $bad: nothing on stderr"; fails=$((fails+1)); }
done
# no key, "all": on, whatever the worktree setting says
echo "$SET_WORKTREES_NONE" >"$settings"
g worktree add -q -b feat/wt2 "$(wt wt2)" develop; echo y >"$(wt wt2)/y.txt"; git -C "$(wt wt2)" add -A; at "$T_NEW" git -C "$(wt wt2)" commit -q -m y; merge feat/wt2; host_says_merged feat/wt2 "" develop "$ISO_FUTURE"
out="$(run --landed)"; check "worktrees none, branches on" 0 "$?"
branch_gone feat/x "no key means on"; same "and its remote" "" "$(remote_sha feat/x)"; branch_gone feat/wt "no key: a loose branch"
exists "the worktree stays" "$(wt wt2)"; branch_kept feat/wt2 "the branch of a worktree that stays"
echo "$SET_ALL" >"$settings"; merged feat/y; host_says_merged feat/y "" develop "$ISO_FUTURE"; out="$(run --branches)"; branch_gone feat/y '"all"'
rm "$settings"

# --- --merged-into: /build's slice branches --------------------------------------------------------------------------------
slices() {   # slices NAME: integration branch integ with slice-a then slice-b merged into it, and one unmerged
  mkrepo "$1"; iw="$tmp/$1-integ"
  g worktree add -q -b integ "$iw" develop
  for n in slice-a slice-b slice-open; do
    g worktree add -q -b "feat/$n" "$(wt "$n")" integ; echo "$n" >"$(wt "$n")/$n.txt"; git -C "$(wt "$n")" add -A; at "$T_NEW" git -C "$(wt "$n")" commit -q -m "$n"
  done
  at "$T_NEW" git -C "$iw" merge -q --no-ff -m "Merge slice-a into integ" feat/slice-a
  at "$T_NEW" git -C "$iw" merge -q --no-ff -m "Merge slice-b into integ" feat/slice-b
}
into() { run --merged-into integ "$@"; }
slices mi; a="$(sha_of feat/slice-a)"; b="$(sha_of feat/slice-b)"
out="$(into --dry-run)"; listed feat/slice-a "merged, but $SAY_UNNAMED" "slices, no claim"; listed feat/slice-b "merged, but $SAY_UNNAMED" "slices, no claim"
out="$(into "$OPT_JUST" feat/slice-b "$b" --dry-run)"
contains "slices, dry run: the named one" "$SAY_WOULD feat/slice-b (${b:0:$SHORT}" "$out"
lacks "slices, dry run: not the other" "$SAY_WOULD feat/slice-a" "$out"
for claim in "feat/slice-a $a" "feat/slice-b $a" "feat/slice-open $(sha_of feat/slice-open)"; do
  set -- $claim
  into "$OPT_JUST" "$1" "$2" >/dev/null; for n in slice-a slice-b slice-open; do branch_kept "feat/$n" "claim not at the tip: $claim"; done
done
out="$(into "$OPT_JUST" feat/slice-b "$b")"; check "--merged-into" 0 "$?"
deleted feat/slice-b "$b" "the slice merged at the tip"
stays feat/slice-a "a slice merged earlier"; stays feat/slice-open "an unmerged slice"; stays integ "the integration branch"; branch_kept develop "the dev branch"
slices minone; echo "$SET_NONE" >"$settings"
into "$OPT_JUST" feat/slice-b "$(sha_of feat/slice-b)" >/dev/null; branch_kept feat/slice-b "slices with the setting none"
rm "$settings"; into "$OPT_JUST" feat/slice-b "$(sha_of feat/slice-b)" >/dev/null; branch_gone feat/slice-b "control: the setting removed"
# the dev branch merged into the integration branch is no slice, whatever sits at its tip
slices midev; g checkout -q develop; merged feat/landed; at "$T_NEW" git -C "$iw" merge -q --no-ff -m "Merge develop into integ" develop
g branch feat/atdev develop
into "$OPT_JUST" feat/atdev "$(sha_of feat/atdev)" >/dev/null; branch_kept feat/atdev "a new branch at the dev tip"

# --- in doubt nothing is deleted: the settings are missing, unreadable or name no dev branch ----------------------------------
# Committed copies with a dev branch exist in every case; only the file in use counts.
readonly BROKEN='not json {' NO_DEV='{"environments": {"prod": {"branch": "main"}}}'
readonly SAY_NO_SETTINGS="there is no agent-kit.json" SAY_UNREADABLE="cannot be read" SAY_NO_DEV="names no environments.dev.branch"
readonly SAY_NO_DEFAULT="default branch cannot be found out"
in_doubt() {   # in_doubt LABEL SAY FILE-CONTENT: an empty content removes the file
  hosted "doubt-$1"; baseline "$BASELINE_ANCIENT"; ready feat/x
  if [ -n "$3" ]; then printf '%s\n' "$3" >"$repo/agent-kit.json"; else rm "$repo/agent-kit.json"; fi
  local mode
  for mode in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD" "--landed" "--landed $OPT_OLD" "--merged-into develop" \
      "$OPT_BRANCHES $OPT_JUST feat/x $(sha_of feat/x)"; do
    out="$(run $mode)"; check "$1 $mode" 0 "$?"; both_kept feat/x "$1, $mode"
    lacks "$1 $mode: nothing claimed" "$SAY_DEL" "$out"
  done
  err="$(run_err --branches)"; one_line "$1" "$err"; contains "$1: says why" "$2" "$err"
  out="$(run --branches --dry-run)"; contains "$1: dry run keeps it" "$SAY_KEPT feat/x: " "$out"
  contains "$1: dry run says why" "$2" "$out"; lacks "$1: dry run would delete nothing" "$SAY_WOULD_ANY" "$out"
  absent "$1: no log" "$(log_file)"
  g checkout -q -- agent-kit.json; run --branches >/dev/null
  both_gone feat/x "$1: control, with the settings back"
}
in_doubt missing "$SAY_NO_SETTINGS" ""
in_doubt unreadable "$SAY_UNREADABLE" "$BROKEN"
in_doubt nodev "$SAY_NO_DEV" "$NO_DEV"

# with no cleanup yet, a run in doubt records no baseline; without an adapter it says nothing either
hosted fresh-nodev; ready feat/x; echo "$NO_DEV" >"$repo/agent-kit.json"
one_line "no baseline yet, no dev branch" "$(run_err --branches)"
absent "a run in doubt records no baseline" "$(since_file)"; both_kept feat/x "no baseline yet, no dev branch"
hosted fresh-missing; ready feat/x; rm "$repo/agent-kit.json"
same "no adapter and no cleanup yet: silent" "" "$(run --branches)"
absent "without an adapter no baseline is recorded" "$(since_file)"; both_kept feat/x "no adapter, no cleanup yet"
contains "no adapter, no cleanup yet: dry run says why" "$SAY_NO_SETTINGS" "$(run --branches --dry-run)"

# a copy committed on main that cannot be read
hosted brokenmain; baseline "$BASELINE_ANCIENT"; ready feat/x
g checkout -q main; echo "$BROKEN" >"$repo/agent-kit.json"; g commit -qam broken; g checkout -q develop
run --branches >/dev/null; both_kept feat/x "a broken copy on main"
contains "a broken copy on main: says why" "$SAY_UNREADABLE" "$(run --branches --dry-run)"

# a dev branch that only a copy committed on another branch names
readonly OTHER_DEV='{"environments": {"dev": {"branch": "integration"}}}'
hosted committed; baseline "$BASELINE_ANCIENT"; ready integration feat/control
g checkout -q -b side; echo "$OTHER_DEV" >"$repo/agent-kit.json"; g commit -qam side; g checkout -q develop
run --branches >/dev/null; both_gone feat/control "committed names: control"; both_kept integration "a dev branch a committed copy names"

# --- never deleted, whatever the settings say (the long-lived names, environments and the remote's default: above) -------------
readonly PLAN_ADAPTER='{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}, "planning": {"branch": "plans"}, "code_host": {"driver": "bash \"$HOST_STUB\""}}'
hosted never "$PLAN_ADAPTER"; baseline "$BASELINE_ANCIENT"; ready plans feat/checkedout feat/control
g worktree add -q "$(wt checkedout)" feat/checkedout
run --branches "$OPT_OLD" >/dev/null
both_gone feat/control "control"; both_kept plans "a fixed planning branch"; both_kept feat/checkedout "a checked-out branch"

# --merged-into leaves the fixed planning branch too, though the claim names it
mkrepo planslices "$PLAN_ADAPTER"; iw="$tmp/planslices-integ"
g worktree add -q -b integ "$iw" develop
for n in feat/slice plans; do
  g worktree add -q -b "$n" "$tmp/scratch" integ; echo "$n" >"$tmp/scratch/${n//\//_}.txt"; git -C "$tmp/scratch" add -A
  at "$T_NEW" git -C "$tmp/scratch" commit -q -m "$n"; g worktree remove "$tmp/scratch"
  at "$T_NEW" git -C "$iw" merge -q --no-ff -m "Merge $n into integ" "$n"
  export HOST_DIR="$tmp/planslices.host"; mkdir -p "$HOST_DIR"
  run --merged-into integ "$OPT_JUST" "$n" "$(sha_of "$n")" >/dev/null
done
branch_gone feat/slice "planning slices: control"; branch_kept plans "--merged-into: a fixed planning branch"

# the remote's default branch with no host to name it and no origin/HEAD; unreachable, nothing goes
mkrepo plaindefault; baseline "$BASELINE_ANCIENT"; merged trunk; merged feat/control
bare="$repo.git"; git init -q --bare -b trunk "$bare"; g remote add origin "$bare"; g push -q origin develop trunk feat/control
g remote set-url origin "$tmp/no-such.git"; run --branches "$OPT_OLD" >/dev/null
branch_kept feat/control "an unknown default branch"
contains "an unknown default branch: says why" "$SAY_NO_DEFAULT" "$(run --branches --dry-run)"
g remote set-url origin "$bare"
# origin answers, but its HEAD names no branch
git -C "$bare" symbolic-ref HEAD refs/heads/nothing-here; run --branches "$OPT_OLD" >/dev/null
branch_kept feat/control "a remote with no default branch"
git -C "$bare" symbolic-ref HEAD refs/heads/trunk; run --branches "$OPT_OLD" >/dev/null
branch_gone feat/control "plain default: control"; branch_kept trunk "the remote's default branch"

# a stored origin/HEAD is never believed: the remote's default changed
hosted stalehead; baseline "$BASELINE_ANCIENT"; ready trunk feat/control
g symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main; git -C "$bare" symbolic-ref HEAD refs/heads/trunk
for mode in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD" "$OPT_BRANCHES $OPT_JUST trunk $(sha_of trunk)"; do
  run $mode >/dev/null; both_kept trunk "the default branch as it is now, $mode"
done
both_gone feat/control "stale origin/HEAD: control"

# --- an alias (a symbolic ref) is never deleted, nor what it names --------------------------------------------------------------
for target in develop main; do
  hosted "alias-$target"; baseline "$BASELINE_ANCIENT"; ready feat/control
  git -C "$bare" symbolic-ref refs/heads/feat/alias "refs/heads/$target"
  g symbolic-ref refs/heads/feat/alias "refs/heads/$target"; host_says_merged feat/alias "$(sha_of "$target")"
  g checkout -q --detach develop
  for mode in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD" "$OPT_BRANCHES $OPT_JUST feat/alias $(sha_of "$target")"; do
    run $mode >/dev/null; both_kept "$target" "an alias of $target, $mode"; branch_kept feat/alias "the alias itself, $mode"
  done
  out="$(run --branches --dry-run)"; listed feat/alias "$SAY_ALIAS" "an alias of $target"
  both_gone feat/control "alias of $target: control"
  # only the remote name is an alias: the local branch is a real one, and goes without what the remote name points at
  g symbolic-ref -d refs/heads/feat/alias; g branch feat/alias "$target"
  run --branches >/dev/null; branch_gone feat/alias "a real local branch"
  [ -n "$(remote_sha "$target")" ] || { echo "  a remote alias of $target: $target is gone on origin"; fails=$((fails+1)); }
done


# --- a branch brought back stays -----------------------------------------------------------------------------------------------
hosted back; baseline "$BASELINE_ANCIENT"; ready feat/r; r="$(sha_of feat/r)"
run --branches >/dev/null; both_gone feat/r "brought back: deleted first"
g branch feat/r "$r"; g push -q origin "$r:refs/heads/feat/r"
for mode in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD"; do run $mode >/dev/null; both_kept feat/r "brought back, $mode"; done
out="$(run --branches --dry-run)"; contains "brought back: dry run keeps it" "$SAY_KEPT feat/r: " "$out"
contains "brought back: dry run says why" "$SAY_BROUGHT_BACK" "$out"
# a remote deletion with no local copy then: a branch brought back at that commit stays
hosted backr; baseline "$BASELINE_ANCIENT"; ready feat/g; log_line remote feat/g "$(sha_of feat/g)" no-copy
for mode in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD" "$OPT_BRANCHES $OPT_JUST feat/g $(sha_of feat/g)"; do
  run $mode >/dev/null; both_kept feat/g "no local copy at the remote deletion, $mode"
done
# with a local copy then, the leftover goes once
hosted backc; baseline "$BASELINE_ANCIENT"; ready feat/g; g="$(sha_of feat/g)"; log_line remote feat/g "$g" copy
run --branches >/dev/null; branch_gone feat/g "the leftover of a remote deletion"
remote_kept feat/g "a remote branch brought back"; logged local feat/g "$g"
g branch feat/g "$g"; run --branches "$OPT_OLD" >/dev/null; branch_kept feat/g "then brought back, it stays"
# the host removed the remote branch: the kit notes it, once, and the leftover goes once
hosted gone; baseline "$BASELINE_ANCIENT"; ready feat/h; h="$(sha_of feat/h)"; git -C "$bare" update-ref -d refs/heads/feat/h
run --branches >/dev/null; branch_gone feat/h "the host removed the remote branch"; logged remote feat/h "$h" copy
g branch feat/h "$h"; run --branches "$OPT_OLD" >/dev/null; branch_kept feat/h "brought back after the host removed it"

# --- without a deletion log nothing is deleted --------------------------------------------------------------------------------
no_log() {   # no_log NAME BREAK MEND: BREAK makes the log unusable, MEND undoes it
  hosted "log-$1"; baseline "$BASELINE_ANCIENT"; ready feat/x
  eval "$2"
  local mode
  for mode in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD" "--landed" "$OPT_BRANCHES $OPT_JUST feat/x $(sha_of feat/x)"; do
    out="$(run $mode)"; check "log $1 $mode" 0 "$?"; both_kept feat/x "log $1, $mode"
    lacks "log $1 $mode: nothing claimed" "$SAY_DEL" "$out"
  done
  err="$(run_err --branches)"; one_line "log $1" "$err"; contains "log $1: says why" "$SAY_LOG" "$err"
  out="$(run --branches --dry-run)"; listed feat/x "$SAY_LOG" "log $1"; lacks "log $1: would delete nothing" "$SAY_WOULD_ANY" "$out"
  eval "$3"
  run --branches >/dev/null; both_gone feat/x "log $1: control"
}
if [ "$(id -u)" -ne 0 ]; then   # a mode stops no one who is root
  no_log unreadable 'log_line local feat/other x; chmod "$NO_READ" "$(log_file)"' 'chmod "$BACK_TO_RW" "$(log_file)"'
  no_log unwritable 'log_line local feat/other x; chmod "$NO_WRITE" "$(log_file)"' 'chmod "$BACK_TO_RW" "$(log_file)"'
  no_log nofolder 'chmod "$NO_WRITE_DIR" "$(state_dir)"' 'chmod "$BACK_TO_RWX" "$(state_dir)"'
fi
no_log folder 'mkdir -p "$(log_file)"' 'rmdir "$(log_file)"'
# a lookup that cannot run frees nothing
hosted noawk; log_line local feat/other x
mkdir -p "$tmp/noawk"; printf '#!/bin/sh\nexit %s\n' "$AWK_BROKEN" >"$tmp/noawk/awk"; chmod +x "$tmp/noawk/awk"
blocked() { ( cd "$repo" && PATH="$1:$PATH" bash -c 'source "$1"; bc_blocked feat/x x local' _ "$src/kit/bin/landing/branch-cleanup.sh" ); echo $?; }
same "the log says nothing of this branch: free" "$ONE_LINE" "$(blocked "$tmp/nothing")"
same "the lookup fails: the branch stays" 0 "$(blocked "$tmp/noawk")"
# the line is in the log before the branch goes
hosted logfirst; baseline "$BASELINE_ANCIENT"; proven feat/x
cat >"$repo/.git/hooks/reference-transaction" <<HOOK
#!/bin/sh
[ "\$1" = prepared ] || exit 0
while read -r _ new ref; do
  [ "\$ref" != refs/heads/feat/x ] || awk -F'\t' '\$2 == "local" && \$3 == "feat/x" { n++ } END { print n + 0 }' "$(log_file)" >"$tmp/logged-first"
done
HOOK
chmod +x "$repo/.git/hooks/reference-transaction"
run --branches >/dev/null; branch_gone feat/x "log first"
same "the log line is written before the deletion" "$ONE_LINE" "$(cat "$tmp/logged-first" 2>/dev/null)"

# a delete that failed leaves no mark
hosted failed; baseline "$BASELINE_ANCIENT"; ready feat/f
: >"$repo/.git/refs/heads/feat/f.lock"; run --branches >/dev/null; both_kept feat/f "a delete that failed"
logged failed-local feat/f "$(sha_of feat/f)"
rm "$repo/.git/refs/heads/feat/f.lock"; run --branches >/dev/null; both_gone feat/f "the next run deletes it"

# --- fast-forwarded before the baseline, then a pull merge: the host's old merge time keeps it ----------------------------------
hosted stale; baseline "$T_BASE"; work feat/before "$T_OLD"; with_origin feat/before
behind="$(g rev-parse develop)"; g merge -q --ff-only feat/before; g push -q origin develop
g reset -q --hard "$behind"; at "$T_NEW" g commit -q --allow-empty -m local
at "$T_NEW" g merge -q --no-ff -m "Merge origin/develop" origin/develop; g push -q origin develop
host_says_merged feat/before "" develop "$ISO_OLD"
for mode in "$OPT_BRANCHES" --landed; do run $mode >/dev/null; both_kept feat/before "merged before the baseline, then pulled, $mode"; done
run --branches "$OPT_OLD" >/dev/null; both_gone feat/before "control: --old-branches"

mkrepo stalei; iw="$tmp/stalei-integ"
g worktree add -q -b integ "$iw" develop; g worktree add -q -b feat/slice "$tmp/scratch" integ
echo s >"$tmp/scratch/s.txt"; git -C "$tmp/scratch" add -A; at "$T_OLD" git -C "$tmp/scratch" commit -q -m slice; g worktree remove "$tmp/scratch"
g worktree add -q -b host-integ "$tmp/scratch" integ
at "$T_OLD" git -C "$tmp/scratch" merge -q --no-ff -m "Merge slice into integ" feat/slice; g worktree remove "$tmp/scratch"
at "$T_NEW" git -C "$iw" commit -q --allow-empty -m local
at "$T_NEW" git -C "$iw" merge -q --no-ff -m "Merge the host's integ" host-integ; g branch -q -D host-integ
run --merged-into integ "$OPT_JUST" feat/slice "$(sha_of feat/slice)" >/dev/null; branch_kept feat/slice "a slice that is not the merge at the tip"

# --- an answer that is empty, or holds two objects, is no answer: the branch stays ------------------------------------------
readonly SAY_BAD_BRANCH="unreadable answer for" SAY_BAD_INFO="unreadable answer to info"
readonly SECOND_PROTECTED='{"protected": true, "open": false, "merged": []}'
readonly TWO_DEFAULTS='{"default_branch": "feat/x"}
{"default_branch": "main"}'
answer_file() { echo "$HOST_DIR/${1//\//%}.json"; }
old_jq
check "the stand-in ends as jq 1.6 does" 0 "$(printf '' | "$tmp/jq16/jq" -e . >/dev/null 2>&1; echo $?)"
hosted empty-branch; baseline "$BASELINE_ANCIENT"; ready feat/x; sha="$(sha_of feat/x)"
cp "$(answer_file feat/x)" "$tmp/whole"; : >"$(answer_file feat/x)"
for how in "$OPT_BRANCHES $OPT_JUST feat/x $sha" "$OPT_BRANCHES $OPT_OLD"; do
  out="$(PATH="$tmp/jq16:$PATH" run $how)"; both_kept feat/x "an empty answer on jq 1.6, $how"
  contains "an empty answer on jq 1.6, $how: says why" "$SAY_BAD_BRANCH feat/x" "$out"
done
cp "$tmp/whole" "$(answer_file feat/x)"; run "$OPT_BRANCHES" >/dev/null; both_gone feat/x "control: a whole answer"
hosted two-branch; baseline "$BASELINE_ANCIENT"; ready feat/x; sha="$(sha_of feat/x)"
cp "$(answer_file feat/x)" "$tmp/whole"; echo "$SECOND_PROTECTED" >>"$(answer_file feat/x)"
for how in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_JUST feat/x $sha" "$OPT_BRANCHES $OPT_OLD"; do
  out="$(run $how)"; both_kept feat/x "two objects, $how"; contains "two objects, $how: says why" "$SAY_BAD_BRANCH feat/x" "$out"
done
cp "$tmp/whole" "$(answer_file feat/x)"; run "$OPT_BRANCHES" >/dev/null; both_gone feat/x "control: one object"
for content in "" "$TWO_DEFAULTS"; do
  hosted "info-${#content}"; baseline "$BASELINE_ANCIENT"; ready feat/x; printf '%s' "$content" >"$HOST_DIR/info"
  out="$(run "$OPT_BRANCHES" "$OPT_JUST" feat/x "$(sha_of feat/x)")"; both_kept feat/x "info [$content]"
  contains "info [$content]: says why" "$SAY_BAD_INFO" "$out"
  rm "$HOST_DIR/info"; run "$OPT_BRANCHES" >/dev/null; both_gone feat/x "control: info answers"
done

# --- a list, then "no requests here" for one branch of it: a failure of the host, so every branch stays ---------------------------
# exit 3 on `branch` says nothing about protection or open requests, so it must not read as "neither".
readonly SAY_NO_ANSWER="did not answer" SAY_NO_ANSWER_HOST="the code host did not answer" SAY_BROUGHT_BACK_WT="the kit deleted it at this commit before"
listless_branch() {   # listless_branch: `branch` ends with exit 3, `merged` still lists
  echo "$HOST_NONE" >"$HOST_DIR/mode"; : >"$HOST_DIR/merged-mode"
}
i=0
for how in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD" "--landed $OPT_OLD" "--landed $OPT_JUST feat/x"; do
  i=$((i + 1)); hosted "half$i"; baseline "$BASELINE_ANCIENT"; ready feat/x feat/y; listless_branch; before="$(snapshot_refs)"
  case "$how" in *"$OPT_JUST"*) args="$how $(sha_of feat/x)" ;; *) args="$how" ;; esac
  err="$(run_err $args)"; contains "exit 3 after a list, $how: says why" "$SAY_NO_ANSWER" "$err"
  same "exit 3 after a list, $how: nothing is deleted" "$before" "$(snapshot_refs)"
  for n in feat/x feat/y; do remote_kept "$n" "exit 3 after a list, $how"; done
done
# /build's slices take the list too
hosted half-slice; baseline "$BASELINE_ANCIENT"; g branch feat/9-int develop; g checkout -q feat/9-int
g worktree add -q -b feat/slice "$tmp/scratch" feat/9-int; echo s >"$tmp/scratch/s.txt"; git -C "$tmp/scratch" add -A
at "$T_NEW" git -C "$tmp/scratch" commit -q -m slice; g worktree remove "$tmp/scratch"; at "$T_NEW" g merge -q --no-ff -m "Merge slice" feat/slice
g checkout -q develop; slice="$(sha_of feat/slice)"; listless_branch
err="$(run_err --merged-into feat/9-int "$OPT_JUST" feat/slice "$slice")"; contains "exit 3 after a list, a slice: says why" "$SAY_NO_ANSWER" "$err"
branch_kept feat/slice "exit 3 after a list, a slice"
rm "$HOST_DIR/mode" "$HOST_DIR/merged-mode"; run --merged-into feat/9-int "$OPT_JUST" feat/slice "$slice" >/dev/null
branch_gone feat/slice "control: the slice goes once the host answers"
hosted half-dry; baseline "$BASELINE_ANCIENT"; ready feat/x feat/y; listless_branch
out="$(run "$OPT_BRANCHES" "$OPT_OLD" --dry-run)"; listed feat/x "the code host did not answer" "exit 3 after a list, dry run"
lacks "exit 3 after a list: would delete nothing" "$SAY_WOULD_ANY" "$out"
rm "$HOST_DIR/mode" "$HOST_DIR/merged-mode"; run "$OPT_BRANCHES" >/dev/null
for n in feat/x feat/y; do both_gone "$n" "control: the host answers again"; done
# no list was taken (right after a landing): exit 3 is a host without requests, and the claim deletes the local branch only
hosted half-claim; baseline "$BASELINE_ANCIENT"; ready feat/x; listless_branch
run "$OPT_BRANCHES" "$OPT_JUST" feat/x "$(sha_of feat/x)" >/dev/null
branch_gone feat/x "no list, exit 3: the claim deletes"; remote_kept feat/x "no list, exit 3: no host proof"

# --- origin pushes elsewhere: the host and the tip are read from one repository, a deletion would go to another -------------------
readonly SAY_PUSH="origin does not push to the repository it fetches from"
hosted pushurl; baseline "$BASELINE_ANCIENT"; ready feat/x; sha="$(sha_of feat/x)"
fork="$repo.fork.git"; git init -q --bare -b main "$fork"; g push -q "$fork" main develop feat/x; g config remote.origin.pushurl "$fork"
fork_has() { git -C "$fork" rev-parse --verify --quiet "refs/heads/$1" 2>/dev/null; }
out="$(run "$OPT_BRANCHES" --dry-run)"; listed_remote="kept remote branch feat/x: $SAY_PUSH"
contains "push elsewhere, dry run: says why" "$listed_remote" "$out"
lacks "push elsewhere, dry run: no remote deletion promised" "$SAY_WOULD_REMOTE" "$out"
out="$(run "$OPT_BRANCHES")"; check "push elsewhere" 0 "$?"
deleted feat/x "$sha" "push elsewhere: the local branch still goes, on the host's proof"
contains "push elsewhere: says why the remote one stays" "$SAY_PUSH; the remote branch feat/x stays" "$out"
remote_kept feat/x "push elsewhere"; same "push elsewhere: the other repository keeps its branch" "$sha" "$(fork_has feat/x)"

# --- the worktree of a squash merge: only the code host knows it is merged -----------------------------------------------------------
readonly SAY_AFTER="it has commits its merged request does not hold" SAY_PROTECTED="protected on the code host"
readonly SAY_OPEN="a change request into or from it is open" SAY_NO_WORK="it has no work of its own"
readonly SLEEP_SECONDS=4245
holder=""
stop_holder() { [ -z "$holder" ] || { kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null; holder=""; }; }
trap 'stop_holder; rm -rf "$tmp"' EXIT
# squashed NAME: branch feat/0-NAME with a worktree and one commit, landed on develop as one squash commit with no trailer.
squashed() {
  g worktree add -q -b "feat/0-$1" "$(wt "$1")" develop; echo "$1" >"$(wt "$1")/$1.txt"; git -C "$(wt "$1")" add -A
  at "$T_NEW" git -C "$(wt "$1")" commit -q -m "work $1"; squash "feat/0-$1" "$T_NEW"
}
proven_wt() { squashed "$1"; host_says_merged "feat/0-$1"; }
wt_stays() { exists "$2: the worktree" "$(wt "$1")"; branch_kept "feat/0-$1" "$2"; lacks "$2: not removed" "removed worktree $(wt "$1") " "$out"; }
wt_gone() { absent "$2: the worktree" "$(wt "$1")"; branch_gone "feat/0-$1" "$2"; contains "$2: says so" "removed worktree $(wt "$1") (feat/0-$1)" "$out"; }
wt_named() { contains "$3: the dry run says why" "kept $(wt "$1"): $2" "$out"; }

# it goes, with its branch and the branch on origin, in one run; with a driver that has `guards` and one that has not
for guards in ok ""; do
  hosted "wtsq$guards"; [ -z "$guards" ] || echo "$guards" >"$HOST_DIR/guards"; baseline "$BASELINE_ANCIENT"
  proven_wt one; proven_wt two; with_origin feat/0-one feat/0-two
  out="$(run --landed --dry-run)"; check "squash [$guards], dry run" 0 "$?"
  contains "squash [$guards], dry run: the worktree" "would remove worktree $(wt one) (feat/0-one)" "$out"
  contains "squash [$guards], dry run: its branch" "$SAY_WOULD feat/0-one (" "$out"
  exists "squash [$guards], dry run keeps it" "$(wt one)"
  : >"$HOST_DIR/calls"; out="$(run --landed)"; check "squash [$guards]" 0 "$?"
  for n in one two; do wt_gone "$n" "squash [$guards] $n"; same "squash [$guards] $n: on origin too" "" "$(remote_sha "feat/0-$n")"; done
  same "squash [$guards]: one list" 1 "$(grep -c '^merged ' "$HOST_DIR/calls")"
  if [ -n "$guards" ]; then same "guards: asked once" 1 "$(grep -c '^guards' "$HOST_DIR/calls")"; same "guards: no branch is asked about" 0 "$(grep -c '^branch ' "$HOST_DIR/calls")"
  else same "no guards: each branch is asked about once" 1 "$(grep -c '^branch feat/0-one$' "$HOST_DIR/calls")"; fi
done

# what must stay
for guards in ok ""; do
  hosted "wtsqstay$guards"; [ -z "$guards" ] || echo "$guards" >"$HOST_DIR/guards"; baseline "$BASELINE_ANCIENT"
  for n in after other closed prot open dirty untracked locked inuse parent control; do squashed "$n"; done
  for n in after dirty untracked locked inuse parent control; do host_says_merged "feat/0-$n"; done
  echo late >"$(wt after)/late.txt"; git -C "$(wt after)" add -A; at "$T_NEW" git -C "$(wt after)" commit -q -m late
  host_says_merged feat/0-other "" main
  answer feat/0-prot true false "$(sha_of feat/0-prot)"; answer feat/0-open false true "$(sha_of feat/0-open)"
  echo wip >>"$(wt dirty)/dirty.txt"; echo new >"$(wt untracked)/new.txt"; g worktree lock "$(wt locked)"
  g worktree add -q -b feat/0-inner "$(wt parent)/inner" develop
  printf 'inner/\n' >>"$repo/.git/info/exclude"
  ( cd "$(wt inuse)" && exec sleep "$SLEEP_SECONDS" ) & holder=$!
  until [ "$(ps -o comm= -p "$holder" | sed 's|.*/||')" = sleep ]; do :; done
  out="$(run --landed --dry-run)"
  wt_named after "$SAY_AFTER" "a commit after the merge"; wt_named prot "$SAY_PROTECTED" protected; wt_named open "$SAY_OPEN" "an open request"
  wt_named dirty "uncommitted files" dirty; wt_named untracked "uncommitted files" untracked; wt_named locked locked locked
  wt_named inuse "in use by process $holder" "in use"; wt_named parent "another worktree is inside it" "an inner worktree"
  for n in after prot open dirty untracked locked inuse parent other closed; do lacks "dry run would not remove $n" "would remove worktree $(wt "$n") " "$out"; done
  out="$(run --landed)"; check "what stays [$guards]" 0 "$?"
  for n in after other closed prot open dirty untracked locked inuse parent; do wt_stays "$n" "stays [$guards] $n"; done
  lacks "a normal run prints no kept line" "kept " "$out"
  wt_gone control "control [$guards]"
  stop_holder
done

# a host that gives no answer, whole or half: every worktree stays, and goes once the host answers
for broken in "merged-mode $HOST_FAILED" "merged-mode cut" "merged-mode garbage" "merged-mode $HOST_NO_COMMAND" "mode $HOST_FAILED" "mode garbage" "mode $HOST_NONE"; do
  set -- $broken; hosted "wtsqbroken-$1-$2"; baseline "$BASELINE_ANCIENT"; proven_wt x; echo "$2" >"$HOST_DIR/$1"
  # `branch` alone says "no requests here": the list is still given
  [ "$broken" != "mode $HOST_NONE" ] || : >"$HOST_DIR/merged-mode"
  for how in "" "$OPT_OLD"; do out="$(run --landed $how)"; check "no answer [$broken] $how" 0 "$?"; wt_stays x "no answer [$broken] $how"; done
  out="$(run --landed --dry-run)"; lacks "no answer [$broken]: nothing would go" "would remove worktree" "$out"
  wt_named x "$SAY_NO_ANSWER_HOST" "no answer [$broken]"
  rm -f "$HOST_DIR/$1" "$HOST_DIR/merged-mode"; out="$(run --landed)"; wt_gone x "control: the host answers [$broken]"
done
# `guards` that fails or cannot be read falls back to `branch NAME`, and its word still counts
for broken in "$HOST_FAILED" garbage; do
  hosted "wtsqguards-$broken"; baseline "$BASELINE_ANCIENT"; proven_wt x; proven_wt p; answer feat/0-p true false "$(sha_of feat/0-p)"
  echo "$broken" >"$HOST_DIR/guards"; out="$(run --landed)"; wt_gone x "guards [$broken]: fallback"; wt_stays p "guards [$broken]: protected"
done

# a session that starts to use the worktree while the host is asked, which may take a rate limit's wait: it stays
for guards in ok ""; do
  hosted "wtsqlate$guards"; [ -z "$guards" ] || echo "$guards" >"$HOST_DIR/guards"; baseline "$BASELINE_ANCIENT"; proven_wt x
  printf '#!/bin/sh\n[ -f "%s" ] && exit 0\ncd "%s" || exit 0\nsleep %s >/dev/null 2>&1 </dev/null &\necho $! >"%s"\n' \
    "$HOST_DIR/late" "$(wt x)" "$SLEEP_SECONDS" "$HOST_DIR/late" >"$HOST_DIR/hook"; chmod +x "$HOST_DIR/hook"
  out="$(run --landed)"; wt_stays x "used during the host call [$guards]"
  holder="$(cat "$HOST_DIR/late")"; stop_holder
  out="$(run --landed)"; wt_gone x "control: no longer used [$guards]"
done

# a merge from before the first cleanup: only --old-branches takes the worktree
hosted wtsqold; baseline "$T_BASE"; squashed o; answer feat/0-o false false "$(sha_of feat/0-o)" develop "$ISO_OLD"
out="$(run --landed --dry-run)"; wt_named o "$SAY_OLD" "an old merge"; lacks "an old merge would stay" "would remove worktree" "$out"
out="$(run --landed)"; wt_stays o "an old merge"
out="$(run --landed "$OPT_OLD")"; wt_gone o "an old merge, --old-branches"

# a new branch at a commit of dev that a request of the same name ended at: it has no work of its own
hosted wtsqnew; baseline "$BASELINE_ANCIENT"; g worktree add -q -b feat/0-again "$(wt again)" develop; host_says_merged feat/0-again
out="$(run --landed --dry-run)"; wt_named again "$SAY_NO_WORK" "a new worktree"
out="$(run --landed)"; wt_stays again "a new worktree at the merged commit"

# a worktree made again under the name, at the merged commit itself: new, so it stays, after a squash and after a merge commit
hosted wtsqagain; baseline "$BASELINE_ANCIENT"; proven_wt s
squashed m; g checkout -q develop; g merge -q --no-ff --no-edit feat/0-m; host_says_merged feat/0-m
for n in s m; do
  at_head="$(sha_of "feat/0-$n")"; g worktree remove "$(wt "$n")"; g branch -q -D "feat/0-$n"; g worktree add -q -b "feat/0-$n" "$(wt "$n")" "$at_head"
done
out="$(run --landed --dry-run)"; wt_named s "$SAY_NO_WORK" "made again after a squash"; wt_named m "$SAY_NO_WORK" "made again after a merge commit"
out="$(run --landed "$OPT_OLD")"; wt_stays s "made again after a squash"; wt_stays m "made again after a merge commit"

# a long-lived branch, a worktree outside the session folders, a detached HEAD, a branch the kit deleted and you brought back
hosted wtsqguard; baseline "$BASELINE_ANCIENT"
g worktree add -q -b release/2 "$(wt rel)" develop; echo r >"$(wt rel)/r.txt"; git -C "$(wt rel)" add -A; at "$T_NEW" git -C "$(wt rel)" commit -q -m r; host_says_merged release/2
g worktree add -q -b feat/0-out "$tmp/wtsqguard-out" develop; echo o >"$tmp/wtsqguard-out/o.txt"; git -C "$tmp/wtsqguard-out" add -A; at "$T_NEW" git -C "$tmp/wtsqguard-out" commit -q -m o; host_says_merged feat/0-out
proven_wt det; git -C "$(wt det)" checkout -q --detach
proven_wt back; log_line local feat/0-back "$(sha_of feat/0-back)"
out="$(run --landed --dry-run)"
contains "outside the session folders: named" "kept $tmp/wtsqguard-out:" "$out"; wt_named back "$SAY_BROUGHT_BACK_WT" "brought back"
out="$(run --landed "$OPT_OLD")"
exists "a release branch's worktree" "$(wt rel)"; exists "outside the session folders" "$tmp/wtsqguard-out"
exists "a detached HEAD" "$(wt det)"; exists "a branch brought back" "$(wt back)"

# the settings: "none" for worktrees lists it, "none" for branches keeps only the branch
hosted wtsqnone; baseline "$BASELINE_ANCIENT"; proven_wt x; echo "$SET_WORKTREES_NONE" >"$settings"
out="$(run --landed)"; contains "worktrees none: listed" "finished worktree $(wt x) (feat/0-x)" "$out"; exists "worktrees none" "$(wt x)"; branch_kept feat/0-x "worktrees none"
echo "$SET_NONE" >"$settings"; out="$(run --landed)"; absent "branches none: the worktree goes" "$(wt x)"; branch_kept feat/0-x "branches none"
rm "$settings"
# a run with "none" for branches is not their first cleanup: what merged meanwhile stays when the setting goes
hosted wtsqfirst; echo "$SET_NONE" >"$settings"; squashed x; answer feat/0-x false false "$(sha_of feat/0-x)" develop "$ISO_FUTURE"
out="$(run --landed)"; absent "branches none, no cleanup yet: the worktree goes" "$(wt x)"
absent "branches none: their first cleanup is not recorded" "$(since_file)"
rm "$settings"
# with no dev branch in the adapter the host's word removes nothing
readonly ADAPTER_NO_DEV='{"environments": {"prod": {"branch": "main"}}, "code_host": {"driver": "bash \"$HOST_STUB\""}}'
hosted wtsqnodev "$ADAPTER_NO_DEV"; g checkout -q develop
g worktree add -q -b feat/0-x "$(wt x)" develop; echo x >"$(wt x)/x.txt"; git -C "$(wt x)" add -A; at "$T_NEW" git -C "$(wt x)" commit -q -m x; host_says_merged feat/0-x
out="$(run --landed)"; exists "no dev branch: the worktree stays" "$(wt x)"

exit "$fails"
