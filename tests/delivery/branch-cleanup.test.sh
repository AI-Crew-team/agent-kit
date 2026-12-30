#!/usr/bin/env bash
# kit/bin/landing/sweep's branch pass: a merged short-lived branch is deleted, locally and on the remote; every branch
# without proof of merge stays. Each "stays" case has a control branch in the same repository that must go, so a pass
# that does nothing fails. The code host is a stub driver (tests/lib/branch-cleanup-lib.sh); origin is a local bare
# repository.
#
# Interface fixed here (beyond the brief's words): the lines `deleted branch NAME (<short sha>...`, `deleted remote branch
# NAME (...`, `would delete ...`, `kept branch NAME: REASON`; the files in <git common dir>/agent-kit/; the refs
# refs/agent-kit/deleted/<branch>/<sha>.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2 MAC_BASH_MAJOR=3 ONE_LINE=1 COUNT_TWO_BRANCHES="Cleaned: 1 worktree(s), 0 process(es), 2 branch(es)"
readonly COUNT_ONE_BRANCH="Cleaned: 0 worktree(s), 0 process(es), 1 branch(es)"
readonly ONE_BACK=1 BISECT_BACK=3
readonly DATE_RE='^[0-9]{4}-[0-9]{2}-[0-9]{2}'
readonly ITEM_REFS=7 ITEM_LATER=8 ITEM_OLD=9 ITEM_AFTER=10
readonly SET_BAD=('{"remove_merged_branches": "yes"}' '{"remove_merged_branches": true}' 'not json')
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
source "$src/tests/lib/branch-cleanup-lib.sh"
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi

deleted() {   # deleted NAME SHA LABEL: gone, and said so
  branch_gone "$1" "$3"; contains "$3: says so" "$SAY_DEL $1 (${2:0:$SHORT}" "$out"
}
stays() { branch_kept "$1" "$2"; lacks "$2: not said deleted" "$SAY_DEL $1 (" "$out"; }
one_line() { same "$1: one line on stderr" "$ONE_LINE" "$(grep -c . <<<"$2")"; }

# --- usage -------------------------------------------------------------------------------------------------------------
mkrepo u
check "--branches is a mode" 0 "$(run --branches >/dev/null 2>&1; echo $?)"
same "--branches with nothing to do says nothing" "" "$(run --branches)"
check "--old-branches alone" "$EXIT_USAGE" "$(run --old-branches >/dev/null 2>&1; echo $?)"
check "--old-branches with --merged-into" "$EXIT_USAGE" "$(run --merged-into develop --old-branches >/dev/null 2>&1; echo $?)"
check "--branches with --prod" "$EXIT_USAGE" "$(run --branches --prod main >/dev/null 2>&1; echo $?)"
contains "--help names --branches" "--branches" "$(run --help)"
contains "--help names --old-branches" "--old-branches" "$(run --help)"

# --- --landed: the branch of a removed worktree, and merged branches with no worktree (Done when 1) ---------------------------
mkrepo a; baseline "$BASELINE_ANCIENT"
g worktree add -q -b feat/inwt "$(wt inwt)" develop; echo x >"$(wt inwt)/x.txt"; git -C "$(wt inwt)" add -A; at "$T_NEW" git -C "$(wt inwt)" commit -q -m x; merge feat/inwt
merged feat/loose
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
# the log (Done when 6)
log="$(cat "$(log_file)" 2>/dev/null)"
for pair in "feat/inwt $inwt" "feat/loose $loose"; do
  set -- $pair
  grep -Eq "${DATE_RE}[^$(printf '\t')]*$(printf '\t')local$(printf '\t')$1$(printf '\t')$2\$" <<<"$log" || { echo "  log: no dated local line for $1 $2: $log"; fails=$((fails+1)); }
  same "a ref keeps the commit of $1" "$2" "$(g rev-parse --verify --quiet "refs/agent-kit/deleted/$1/$2")"
done
g branch feat/loose "$loose"; same "the documented restore command brings it back" "$loose" "$(sha_of feat/loose)"
# only branches went: the line is still printed
mkrepo only; baseline "$BASELINE_ANCIENT"; merged feat/solo
out="$(run --landed)"
same "only branches: the count line" "$COUNT_ONE_BRANCH" "$(tail -n 1 <<<"$out")"

# --- --branches: the branch pass alone ------------------------------------------------------------------------------------------
mkrepo b1; baseline "$BASELINE_ANCIENT"
g worktree add -q -b feat/held "$(wt held)" develop; echo x >"$(wt held)/x.txt"; git -C "$(wt held)" add -A; at "$T_NEW" git -C "$(wt held)" commit -q -m x; merge feat/held
merged feat/free; free="$(sha_of feat/free)"
out="$(run --branches)"; check "--branches" 0 "$?"
deleted feat/free "$free" "--branches"
stays feat/held "a branch its worktree holds"; exists "--branches removes no worktree" "$(wt held)"
# the released mode deletes no branch
mkrepo plainmode; baseline "$BASELINE_ANCIENT"; merged feat/x
g checkout -q main; g merge -q --no-ff -m Release develop; g checkout -q develop
out="$(run)"; check "plain sweep" 0 "$?"; stays feat/x "plain sweep"
run --branches >/dev/null; branch_gone feat/x "control: --branches takes it"

# --- proof of merge (Done when 2) -------------------------------------------------------------------------------------------------
mkrepo p; baseline "$BASELINE_ANCIENT"
g branch feat/new develop                                              # new, at the dev tip
work feat/other; merge feat/other
g branch feat/fromold "develop~$ONE_BACK"                                        # new, at an older dev commit
g branch feat/brought "develop~$ONE_BACK"; g checkout -q feat/brought; g merge -q --ff-only develop; g checkout -q develop   # no work of its own
work feat/noreflog; merge feat/noreflog; g reflog expire --expire=now refs/heads/feat/noreflog
merged feat/control
out="$(run --branches)"; check "proof" 0 "$?"
branch_gone feat/control "control"; branch_gone feat/other "control, another merge"
for n in feat/new feat/fromold feat/brought feat/noreflog; do stays "$n" "no work or no proof"; done

# a squash landing that carries the item's Refs trailer, and one that does not
mkrepo sq; baseline "$BASELINE_ANCIENT"
work feat/7-a "$T_OLD"; squash feat/7-a "$T_NEW" "#$ITEM_REFS"
work feat/noid "$T_OLD"; squash feat/noid "$T_NEW"
work feat/8-later "$T_OLD"; squash feat/8-later "$T_NEW" "#$ITEM_LATER"; again feat/8-later "$((T_NEW + FUTURE_SECONDS))"
a="$(sha_of feat/7-a)"
out="$(run --branches)"; check "squash" 0 "$?"
deleted feat/7-a "$a" "a squash landing with Refs"
stays feat/noid "a squash git cannot prove, and no host"; stays feat/8-later "a commit after the squash"
same "a squash-merged tip has its ref" "$a" "$(g rev-parse --verify --quiet "refs/agent-kit/deleted/feat/7-a/$a")"
g reflog expire --expire=now --all; g gc -q --prune=now
check "the squash-merged tip survives gc" 0 "$(g cat-file -e "$a^{commit}" 2>/dev/null; echo $?)"

# a commit made after a merge commit
mkrepo late; baseline "$BASELINE_ANCIENT"
merged feat/late; again feat/late; merged feat/control
out="$(run --branches)"; branch_gone feat/control "control"; stays feat/late "a commit after the merge"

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
# two merged requests of one name: the one at the current commit counts
hosted hp2; baseline "$BASELINE_ANCIENT"; work feat/twice "$T_OLD"; squash feat/twice; first="$(sha_of feat/twice)"; again feat/twice
jq -nc --arg a "$first" --arg b "$(sha_of feat/twice)" --arg t "$ISO_NEW" \
  '{protected: false, open: false, merged: [{head: $a, base: "develop", merged_at: $t, url: "u1"}, {head: $b, base: "develop", merged_at: $t, url: "u2"}]}' >"$HOST_DIR/feat%twice.json"
out="$(run --branches)"; branch_gone feat/twice "the second merged request proves the second tip"

# --- open and stacked requests, protected, long-lived (Done when 3) -----------------------------------------------------------
hosted o; baseline "$BASELINE_ANCIENT"
for n in feat/openreq feat/prot feat/control; do merged "$n"; done
answer feat/openreq false true                  # open: the source or the target of an open request (a stacked one)
answer feat/prot true false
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
    git -C "$bare" symbolic-ref HEAD "refs/heads/$DEFAULTB"; g symbolic-ref refs/remotes/origin/HEAD "refs/remotes/origin/$DEFAULTB"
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
mkrepo wts; baseline "$BASELINE_ANCIENT"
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
g checkout -q develop; merged_from; merge feat/control; g checkout -q feat/mainfolder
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
merged feat/racing; merged feat/control; host_says_merged feat/racing
tree="$(g rev-parse 'feat/racing^{tree}')"; new="$(at "$T_NEW" g commit-tree "$tree" -p "$(sha_of feat/racing)" -m "work made during the run")"
printf '#!/bin/sh\n[ "$1" != feat/racing ] || git -C "%s" update-ref refs/heads/feat/racing "%s"\n' "$repo" "$new" >"$HOST_DIR/hook"; chmod +x "$HOST_DIR/hook"
out="$(run --branches)"; check "moved during the run" 0 "$?"
branch_gone feat/control "control"
branch_kept feat/racing "moved during the run"; same "it holds the new commit" "$new" "$(sha_of feat/racing)"

# --- the baseline: what was merged before the first run (Done when 4) -----------------------------------------------------------------
mkrepo first
work feat/old "$T_OLD"; merge feat/old "$T_OLD"
g worktree add -q -b feat/oldwt "$(wt oldwt)" develop; echo x >"$(wt oldwt)/x.txt"; git -C "$(wt oldwt)" add -A; at "$T_OLD" git -C "$(wt oldwt)" commit -q -m x; merge feat/oldwt "$T_OLD"
work feat/oldsq "$T_OLD"; squash feat/oldsq "$T_OLD" "#$ITEM_OLD"; g branch -m feat/oldsq feat/9-oldsq
old="$(sha_of feat/old)"
out="$(run --landed --dry-run)"; check "no baseline, dry run" 0 "$?"
absent "a dry run records nothing" "$(since_file)"
contains "no baseline, dry run: old" "$SAY_KEPT feat/old: $SAY_OLD" "$out"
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
for n in feat/old feat/oldwt feat/9-oldsq; do stays "$n" "merged before the first run"; done
absent "the old worktree still goes" "$(wt oldwt)"
out="$(run --branches)"; stays feat/old "a second run"; same "the baseline is not moved" "$since" "$(cat "$(since_file)")"
future="$(( $(date +%s) + FUTURE_SECONDS ))"
work feat/later "$future"; merge feat/later "$future"; later="$(sha_of feat/later)"
out="$(run --branches)"
deleted feat/later "$later" "merged after the first run"; stays feat/old "still old"
out="$(run --branches --old-branches)"; check "--old-branches" 0 "$?"
deleted feat/old "$old" "--old-branches"; branch_gone feat/oldwt "--old-branches"; branch_gone feat/9-oldsq "--old-branches"

# what counts as merged after the baseline. The history is in time order: a merge is dated by the earliest commit on develop
# that descends from the branch.
mkrepo since; baseline "$T_BASE"
work feat/ffold "$T_OLD"; g merge -q --ff-only feat/ffold
work feat/mergedbefore "$T_OLD"; merge feat/mergedbefore "$T_OLD"
work feat/exactly "$T_OLD"; merge feat/exactly "$T_BASE"
work feat/mergedafter "$T_OLD"; merge feat/mergedafter "$T_NEW"
work feat/10-squashafter "$T_OLD"; squash feat/10-squashafter "$T_NEW" "#$ITEM_AFTER"
work feat/ffnew "$T_NEW"; g merge -q --ff-only feat/ffnew
out="$(run --branches)"; check "baseline rules" 0 "$?"
branch_gone feat/mergedafter "the dev line took it after the baseline"
branch_gone feat/10-squashafter "squashed after the baseline"
branch_gone feat/ffnew "its head is newer than the baseline"
stays feat/exactly "merged at the baseline, not strictly after"
stays feat/mergedbefore "merged before the baseline"
stays feat/ffold "a fast-forward whose time cannot be known"

# the host's merged time
hosted ht; baseline "$T_BASE"
for n in feat/hostnew feat/hostold; do work "$n" "$T_OLD"; squash "$n" "$T_OLD"; done
host_says_merged feat/hostnew "" develop "$ISO_NEW"; host_says_merged feat/hostold "" develop "$ISO_OLD"
out="$(run --branches)"
branch_gone feat/hostnew "the host merged it after the baseline"; stays feat/hostold "the host merged it before"
out="$(run --branches --old-branches)"; branch_gone feat/hostold "--old-branches takes it"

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
grep -q "$(printf '\t')remote$(printf '\t')feat/both$(printf '\t')$both\$" "$(log_file)" 2>/dev/null || { echo "  log: no remote line"; fails=$((fails+1)); }
same "a remote tip that moved stays" "$movedtip" "$(remote_sha feat/moved)"
[ -n "$(remote_sha feat/noproof)" ] || { echo "  no host proof: the remote branch is gone"; fails=$((fails+1)); }
branch_gone feat/noproof "git proof still deletes the local one"
[ -n "$(remote_sha feat/remoteonly)" ] || { echo "  no local branch: the remote one is not this run's to delete"; fails=$((fails+1)); }
for n in feat/openreq feat/prot; do [ -n "$(remote_sha "$n")" ] || { echo "  $n: the remote branch is gone"; fails=$((fails+1)); }; done

# the remote moves while the run looks: the lease holds
hosted rl; baseline "$BASELINE_ANCIENT"; merged feat/racing; with_origin feat/racing; host_says_merged feat/racing
tree="$(g rev-parse 'feat/racing^{tree}')"; new="$(at "$T_NEW" g commit-tree "$tree" -p "$(sha_of feat/racing)" -m "pushed during the run")"
g push -q "$bare" "$new:refs/heads/holding"
printf '#!/bin/sh\ngit -C "%s" update-ref refs/heads/feat/racing "%s"\n' "$bare" "$new" >"$HOST_DIR/hook"; chmod +x "$HOST_DIR/hook"
out="$(run --branches)"; check "remote moved during the run" 0 "$?"
same "the remote keeps the pushed commit" "$new" "$(remote_sha feat/racing)"
branch_gone feat/racing "the local one had proof"

# a refused or unreachable remote is one line, and nothing fails
hosted rr; baseline "$BASELINE_ANCIENT"; merged feat/x; with_origin feat/x; host_says_merged feat/x
git -C "$bare" config receive.denyDeletes true
err="$(run_err --branches)"; check "remote refuses" 0 "$?"
one_line "remote refuses" "$err"; contains "remote refuses: names the branch" "feat/x" "$err"
branch_gone feat/x "local deletion still happens"
[ -n "$(remote_sha feat/x)" ] || { echo "  refused deletion: the remote branch is gone"; fails=$((fails+1)); }
lacks "a refused deletion is not claimed" "$SAY_DEL_REMOTE" "$(cat "$(log_file)" 2>/dev/null)"
hosted off; baseline "$BASELINE_ANCIENT"; merged feat/x; with_origin feat/x; host_says_merged feat/x
g remote set-url origin "$tmp/no-such.git"
out="$(run --landed)"; check "offline" 0 "$?"; branch_gone feat/x "offline: the local one"
lacks "offline: no remote claim" "$SAY_DEL_REMOTE" "$out"
[ -n "$(remote_sha feat/x)" ] || { echo "  offline: the remote branch is gone"; fails=$((fails+1)); }

# --- a host that cannot answer: every branch stays ------------------------------------------------------------------------------
for mode in "$HOST_FAILED" "$HOST_NO_COMMAND" garbage; do
  hosted "f$mode"; baseline "$BASELINE_ANCIENT"; merged feat/proven; echo "$mode" >"$HOST_DIR/mode"
  err="$(run_err --branches)"; check "host $mode" 0 "$?"
  branch_kept feat/proven "host $mode: even what git proves"; one_line "host $mode" "$err"
  out="$(run --branches --dry-run)"; contains "host $mode: dry run keeps it" "$SAY_KEPT feat/proven: " "$out"
  lacks "host $mode: nothing would go" "$SAY_WOULD_ANY" "$out"
  rm "$HOST_DIR/mode"; out="$(run --branches)"; branch_gone feat/proven "control: the host answers again"
done
hosted none; baseline "$BASELINE_ANCIENT"; merged feat/proven; work feat/sq "$T_OLD"; squash feat/sq; echo "$HOST_NONE" >"$HOST_DIR/mode"
err="$(run_err --branches)"; check "host without requests" 0 "$?"
branch_gone feat/proven "no requests on the host: git proof decides"; branch_kept feat/sq "...and only git proof"
same "exit 3 is silent" "" "$err"

# --- the machine setting (Done when 8) --------------------------------------------------------------------------------------------
hosted s; merged feat/x; with_origin feat/x; host_says_merged feat/x
g worktree add -q -b feat/wt "$(wt wt)" develop; echo x >"$(wt wt)/x.txt"; git -C "$(wt wt)" add -A; at "$T_NEW" git -C "$(wt wt)" commit -q -m x; merge feat/wt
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
g worktree add -q -b feat/wt2 "$(wt wt2)" develop; echo y >"$(wt wt2)/y.txt"; git -C "$(wt wt2)" add -A; at "$T_NEW" git -C "$(wt wt2)" commit -q -m y; merge feat/wt2
out="$(run --landed)"; check "worktrees none, branches on" 0 "$?"
branch_gone feat/x "no key means on"; same "and its remote" "" "$(remote_sha feat/x)"; branch_gone feat/wt "no key: a loose branch"
exists "the worktree stays" "$(wt wt2)"; branch_kept feat/wt2 "the branch of a worktree that stays"
echo "$SET_ALL" >"$settings"; merged feat/y; out="$(run --branches)"; branch_gone feat/y '"all"'
rm "$settings"

# --- --merged-into: /build's slice branches (Done when 9) ------------------------------------------------------------------------------
slices() {   # slices NAME: integration branch integ with a slice merged into it, one whose worktree is gone, and one unmerged
  mkrepo "$1"; iw="$tmp/$1-integ"
  g worktree add -q -b integ "$iw" develop
  for n in slice-a slice-b slice-open; do
    g worktree add -q -b "feat/$n" "$(wt "$n")" integ; echo "$n" >"$(wt "$n")/$n.txt"; git -C "$(wt "$n")" add -A; at "$T_NEW" git -C "$(wt "$n")" commit -q -m "$n"
  done
  at "$T_NEW" git -C "$iw" merge -q --no-ff -m "Merge slice-a into integ" feat/slice-a
  at "$T_NEW" git -C "$iw" merge -q --no-ff -m "Merge slice-b into integ" feat/slice-b
  g worktree remove "$(wt slice-b)"
}
slices mi; baseline "$T_BASE"; a="$(sha_of feat/slice-a)"; b="$(sha_of feat/slice-b)"
out="$(run --merged-into integ --dry-run)"
contains "slices, dry run: a" "$SAY_WOULD feat/slice-a (${a:0:$SHORT}" "$out"
contains "slices, dry run: b" "$SAY_WOULD feat/slice-b (${b:0:$SHORT}" "$out"
branch_kept feat/slice-a "slices, dry run"
out="$(run --merged-into integ)"; check "--merged-into" 0 "$?"
deleted feat/slice-a "$a" "a merged slice"; deleted feat/slice-b "$b" "a merged slice with no worktree"
stays feat/slice-open "an unmerged slice"; stays integ "the integration branch"; branch_kept develop "the dev branch"
slices miold; baseline "$((T_NEW + FUTURE_SECONDS))"
out="$(run --merged-into integ)"; stays feat/slice-a "a slice merged before the baseline"; stays feat/slice-b "a slice merged before the baseline"
baseline "$T_BASE"; out="$(run --merged-into integ)"; branch_gone feat/slice-a "control: an older baseline"
slices minone; baseline "$T_BASE"; echo "$SET_NONE" >"$settings"
out="$(run --merged-into integ)"; stays feat/slice-a "slices with the setting none"; stays feat/slice-b "slices with the setting none"
rm "$settings"; out="$(run --merged-into integ)"; branch_gone feat/slice-a "control: the setting removed"

# --- in doubt nothing is deleted: the settings are missing, unreadable or name no dev branch ----------------------------------
# Committed copies with a dev branch exist in every case; only the file in use counts.
readonly BROKEN='not json {' NO_DEV='{"environments": {"prod": {"branch": "main"}}}'
readonly SAY_NO_SETTINGS="there is no agent-kit.json" SAY_UNREADABLE="cannot be read" SAY_NO_DEV="names no environments.dev.branch"
readonly SAY_BROUGHT_BACK="brought back" SAY_NO_DEFAULT="default branch cannot be found out"
both_kept() {   # both_kept NAME LABEL: local and on origin
  branch_kept "$1" "$2"
  [ -n "$(remote_sha "$1")" ] || { echo "  $2: the remote branch $1 is gone"; fails=$((fails+1)); }
}
both_gone() { branch_gone "$1" "$2"; same "$2: the remote branch $1 too" "" "$(remote_sha "$1")"; }
ready() {   # ready NAME...: each merged into develop, pushed, and proven by the host
  local n
  for n in "$@"; do merged "$n"; done
  with_origin main "$@"
  for n in "$@"; do host_says_merged "$n"; done
}
in_doubt() {   # in_doubt LABEL SAY FILE-CONTENT: an empty content removes the file
  hosted "doubt-$1"; baseline "$BASELINE_ANCIENT"; ready feat/x
  if [ -n "$3" ]; then printf '%s\n' "$3" >"$repo/agent-kit.json"; else rm "$repo/agent-kit.json"; fi
  local mode
  for mode in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD" "--landed" "--landed $OPT_OLD" "--merged-into develop"; do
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

# --merged-into leaves the fixed planning branch too
mkrepo planslices "$PLAN_ADAPTER"; baseline "$BASELINE_ANCIENT"; iw="$tmp/planslices-integ"
g worktree add -q -b integ "$iw" develop
for n in plans feat/slice; do
  g worktree add -q -b "$n" "$tmp/scratch" integ; echo "$n" >"$tmp/scratch/${n//\//_}.txt"; git -C "$tmp/scratch" add -A
  at "$T_NEW" git -C "$tmp/scratch" commit -q -m "$n"; g worktree remove "$tmp/scratch"
  at "$T_NEW" git -C "$iw" merge -q --no-ff -m "Merge $n into integ" "$n"
done
export HOST_DIR="$tmp/planslices.host"; mkdir -p "$HOST_DIR"
run --merged-into integ >/dev/null; branch_gone feat/slice "planning slices: control"; branch_kept plans "--merged-into: a fixed planning branch"

# the remote's default branch with no host to name it and no origin/HEAD; unreachable, nothing goes
mkrepo plaindefault; baseline "$BASELINE_ANCIENT"; merged trunk; merged feat/control
bare="$repo.git"; git init -q --bare -b trunk "$bare"; g remote add origin "$bare"; g push -q origin develop trunk feat/control
g remote set-url origin "$tmp/no-such.git"; run --branches >/dev/null
branch_kept feat/control "an unknown default branch"
contains "an unknown default branch: says why" "$SAY_NO_DEFAULT" "$(run --branches --dry-run)"
g remote set-url origin "$bare"; run --branches >/dev/null
branch_gone feat/control "plain default: control"; branch_kept trunk "the remote's default branch"

# --- a branch brought back stays -----------------------------------------------------------------------------------------------
hosted back; baseline "$BASELINE_ANCIENT"; ready feat/r; r="$(sha_of feat/r)"
run --branches >/dev/null; both_gone feat/r "brought back: deleted first"
g branch feat/r "$r"; g push -q origin "$r:refs/heads/feat/r"
for mode in "$OPT_BRANCHES" "$OPT_BRANCHES $OPT_OLD"; do run $mode >/dev/null; both_kept feat/r "brought back, $mode"; done
out="$(run --branches --dry-run)"; contains "brought back: dry run keeps it" "$SAY_KEPT feat/r: " "$out"
contains "brought back: dry run says why" "$SAY_BROUGHT_BACK" "$out"
# only a local deletion keeps the local branch; a logged remote deletion keeps the remote one
hosted backr; baseline "$BASELINE_ANCIENT"; ready feat/g; mkdir -p "$(state_dir)"
printf '%s\tremote\tfeat/g\t%s\n' "$ISO_NEW" "$(sha_of feat/g)" >"$(log_file)"
run --branches >/dev/null; branch_gone feat/g "a remote deletion does not keep the local branch"
[ -n "$(remote_sha feat/g)" ] || { echo "  a remote branch brought back is gone"; fails=$((fails+1)); }
# a delete that failed leaves no mark
hosted failed; baseline "$BASELINE_ANCIENT"; ready feat/f
: >"$repo/.git/refs/heads/feat/f.lock"; run --branches >/dev/null; both_kept feat/f "a delete that failed"
rm "$repo/.git/refs/heads/feat/f.lock"; run --branches >/dev/null; both_gone feat/f "the next run deletes it"

# --- a merge keeps its date after a pull into a stale branch ---------------------------------------------------------------------
mkrepo stale; baseline "$T_BASE"; work feat/before "$T_OLD"; with_origin main feat/before
behind="$(g rev-parse develop)"; merge feat/before "$T_OLD"; g push -q origin develop
g reset -q --hard "$behind"; at "$T_NEW" g commit -q --allow-empty -m local
at "$T_NEW" g merge -q --no-ff -m "Merge origin/develop" origin/develop; g push -q origin develop
run --branches >/dev/null; both_kept feat/before "merged before the baseline, then pulled"
run --branches "$OPT_OLD" >/dev/null; branch_gone feat/before "control: --old-branches"

mkrepo stalei; baseline "$T_BASE"; iw="$tmp/stalei-integ"
g worktree add -q -b integ "$iw" develop; g worktree add -q -b feat/slice "$tmp/scratch" integ
echo s >"$tmp/scratch/s.txt"; git -C "$tmp/scratch" add -A; at "$T_OLD" git -C "$tmp/scratch" commit -q -m slice; g worktree remove "$tmp/scratch"
g worktree add -q -b host-integ "$tmp/scratch" integ
at "$T_OLD" git -C "$tmp/scratch" merge -q --no-ff -m "Merge slice into integ" feat/slice; g worktree remove "$tmp/scratch"
at "$T_NEW" git -C "$iw" commit -q --allow-empty -m local
at "$T_NEW" git -C "$iw" merge -q --no-ff -m "Merge the host's integ" host-integ; g branch -q -D host-integ
run --merged-into integ >/dev/null; branch_kept feat/slice "a slice merged before the baseline, then pulled"
baseline "$BASELINE_ANCIENT"; run --merged-into integ >/dev/null; branch_gone feat/slice "control: an older baseline"

exit "$fails"
