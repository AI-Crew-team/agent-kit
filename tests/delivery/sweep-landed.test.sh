#!/usr/bin/env bash
# kit/bin/landing/sweep --landed: removes the worktrees whose branch is merged into the dev branch, whoever made them, and
# keeps every worktree that is new, unmerged, dirty, in use, locked, long-lived, or holds ignored files that exist nowhere else.
# Fixture repos are made up; the one process is `sleep 4243`, started here and stopped here by PID.
source "$(dirname "$0")/../lib/lib.sh"
readonly HASH='#' EXIT_USAGE=2 SLEEP_SECONDS=4243 MAC_BASH_MAJOR=3
readonly DEV_BACK=3 AFTER_DATE=2
readonly T_BRANCH=1700000100 T_LANDING=1700000200
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
holder=""
stop_holder() { [ -z "$holder" ] || { kill "$holder" 2>/dev/null; wait "$holder" 2>/dev/null; holder=""; }; }
trap 'stop_holder; rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME/.config/agent-kit"
unset AGENT_KIT_SETTINGS
# What a removal could lose is held (kit/bin/stages/held), in a made-up folder here, never in the owner's.
export AGENT_KIT_HELD="$tmp/held"
source "$src/tests/lib/held-lib.sh"
settings="$HOME/.config/agent-kit/settings.json"
readonly SET_ALL='{"remove_finished_worktrees": "all"}'
echo "$SET_ALL" >"$settings"   # removal is on without it too; the section "the machine setting" has those cases
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
sw="$src/kit/bin/landing/sweep"
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi

repo=""
g() { git -C "$repo" "$@"; }
run() { ( cd "${DIR:-$repo}" && "$sw" "$@" 2>&1 ); }
rcof() { ( cd "${DIR:-$repo}" && "$sw" "$@" >/dev/null 2>&1 ); echo $?; }
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
exists() { [ -e "$2" ] || { echo "  $1: $2 is gone"; fails=$((fails+1)); }; }
absent() { [ ! -e "$2" ] || { echo "  $1: $2 is still there"; fails=$((fails+1)); }; }
# Worktrees sit in `<main folder>.worktrees/`, one of the folders where sessions make them: only those are swept.
wt() { echo "$repo.worktrees/$1"; }
branches() { g for-each-ref --format='%(refname:short) %(objectname)' refs/heads; }
ident() { git -C "$1" config user.email t@example.com; git -C "$1" config user.name t; git -C "$1" config commit.gpgsign false; }
# mkrepo NAME [noadapter]: main folder on develop (on main without an adapter); private/, .env, *.log and node_modules/ are ignored.
mkrepo() {
  repo="$tmp/$1"; git init -q -b main "$repo"; ident "$repo"
  printf 'private/\n.env\n*.log\nnode_modules/\n.derived/\n.export/\n.astro/\n.wrangler/\n.vercel/\n.expo/\n' >"$repo/.gitignore"; echo base >"$repo/base.txt"
  [ "${2:-}" = noadapter ] || printf '{"environments": {"dev": {"branch": "develop"}, "prod": {"branch": "main"}}}\n' >"$repo/agent-kit.json"
  g add -A; g commit -q -m C0
  [ "${2:-}" = noadapter ] || g checkout -q -b develop
}
# cut NAME [REF]: branch feat/NAME with a worktree and no commit of its own. work NAME [FILE]: one commit in it.
cut() { g worktree add -q -b "feat/$1" "$(wt "$1")" "${2:-HEAD}"; }
work() { local w; w="$(wt "$1")"; echo "$1" >"$w/${2:-$1}.txt"; git -C "$w" add -A; git -C "$w" commit -q -m "work on ${2:-$1}"; }
item() { cut "$1"; work "$1"; }
merge() { g merge -q --no-ff -m "Merge branch 'feat/$1'" "feat/$1"; }   # as the host writes it: no Refs trailer
gone() { contains "$1 is removed" "removed worktree $(wt "$1") (feat/$1)" "$out"; absent "worktree $1" "$(wt "$1")"; }
stays() { exists "$2" "$(wt "$1")"; lacks "$2" "removed worktree $(wt "$1") " "$out"; }

# --- usage ---------------------------------------------------------------------------------------------------------------------
mkrepo u
check "--landed with nothing to do" 0 "$(rcof --landed)"; same "and it prints nothing" "" "$(run --landed)"
check "--landed with --prod" "$EXIT_USAGE" "$(rcof --landed --prod main)"
check "--landed with --merged-into" "$EXIT_USAGE" "$(rcof --merged-into develop --landed)"
contains "--help names --landed" "--landed" "$(run --help)"
lacks "--help stops before the code" "set -uo" "$(run --help)"

# --- what goes and what stays -----------------------------------------------------------------------------------------------------
mkrepo a
cut early                                               # cut before anything landed, no commit of its own
for n in merged dirty untracked locked here ffland; do item "$n"; done
cut stacked feat/merged                                 # cut from a branch that lands later, no commit of its own
for n in merged dirty untracked locked here; do merge "$n"; done
git -C "$(wt ffland)" rebase -q develop; g merge -q --ff-only feat/ffland
item unmerged
item more; merge more; work more later                  # a commit after its merge
cut tip                                                 # cut from the dev tip
cut moved develop~$DEV_BACK; git -C "$(wt moved)" merge -q --ff-only develop     # no commit of its own, brought up to date
cut rebased develop~$DEV_BACK; git -C "$(wt rebased)" rebase -q develop
g worktree add -q --detach "$(wt detached)" feat/merged
g worktree add -q "$(wt prod)" main; git -C "$(wt prod)" merge -q --no-ff -m Release develop; g merge -q --no-ff -m "Merge main back" main
echo changed >"$(wt dirty)/base.txt"; echo new >"$(wt untracked)/new.txt"
g config status.showUntrackedFiles no                   # a setting that hides untracked files must not hide them here
g worktree lock "$(wt locked)"
before="$(branches)"

out="$(DIR="$(wt here)" run --landed --dry-run)"; rc=$?; check "--dry-run" 0 "$rc"
contains "dry run names the merged worktree" "would remove worktree $(wt merged) (feat/merged)" "$out"
lacks "dry run removes nothing" "removed worktree" "$out"; exists "dry run keeps it" "$(wt merged)"
absent "dry run writes no record" "$repo/.git/agent-kit/sweep-named.tsv"
# a dry run names what stays, with its reason, every time it runs
for pass in first second; do
  contains "dry run ($pass): changes" "kept $(wt dirty): uncommitted files" "$out"
  contains "dry run ($pass): untracked" "kept $(wt untracked): uncommitted files" "$out"
  contains "dry run ($pass): locked" "kept $(wt locked): locked" "$out"
  out="$(DIR="$(wt here)" run --landed --dry-run)"
done
absent "the second dry run writes no record either" "$repo/.git/agent-kit/sweep-named.tsv"

out="$(DIR="$(wt here)" run --landed)"; rc=$?; check "--landed" 0 "$rc"
gone merged; gone ffland
stays early "cut early, no commit of its own"; stays tip "cut from the dev tip"; stays moved "fast-forwarded, no commit of its own"
stays rebased "rebased, no commit of its own"; stays stacked "cut from another branch, no commit of its own"
stays unmerged "an unmerged branch"; stays more "a commit after the merge"; stays detached "a detached HEAD"
stays prod "the production branch"; stays here "the worktree it runs in"; stays locked "a locked worktree"
stays dirty "uncommitted changes"; stays untracked "untracked files"; exists "the untracked file" "$(wt untracked)/new.txt"
exists "the main folder" "$repo/.git"
lacks "a normal run prints no kept line" "kept " "$out"
absent "a normal run writes no sweep-named.tsv" "$repo/.git/agent-kit/sweep-named.tsv"
for n in early tip moved rebased stacked unmerged more here prod; do lacks "$n is not named" "$(wt $n)" "$out"; done
same "the last line counts" "Cleaned: 2 worktree(s), 0 process(es)" "$(tail -n 1 <<<"$out")"
same "a first run keeps the branches merged before it" "$before" "$(branches)"

out="$(run --landed)"; check "second run, from the main folder" 0 "$?"
gone here; lacks "a kept worktree is not named" "kept " "$out"

# the main folder on a merged branch is never removed
item other; g checkout -q -b feat/mainfolder; echo m >"$repo/m.txt"; g add m.txt; g commit -q -m m
g branch -f develop feat/mainfolder
out="$(DIR="$(wt other)" run --landed)"; check "main folder on a merged branch" 0 "$?"
lacks "the main folder is not listed" "$repo " "$out"; exists "the main folder" "$repo/.git"

# --- a branch taken from the host by name, with no local commit --------------------------------------------------------------------
mkrepo h; git init -q --bare "$tmp/h-origin.git"; g remote add origin "$tmp/h-origin.git"
item review; g push -q origin feat/review develop; g worktree remove "$(wt review)"; g branch -q -D feat/review
g fetch -q origin; g worktree add -q "$(wt review)" feat/review
cut named; g push -q -u origin feat/named                # new, pushed with no commit: still new
g merge -q --no-ff -m "Merge branch 'feat/review'" feat/review
out="$(run --landed)"; check "a branch taken from the host" 0 "$?"
gone review; stays named "a new branch that was pushed"

# a branch made on the host with no commit: from main after main came back into dev, and from a feature branch that landed
g checkout -q main; echo hot >"$repo/hot.txt"; g add -A; g commit -q -m hotfix; g checkout -q develop; g merge -q --no-ff -m "Merge main back" main
g push -q origin main:refs/heads/feat/hostnew feat/review:refs/heads/feat/hoststacked; g fetch -q origin
g worktree add -q "$(wt hostnew)" feat/hostnew; g worktree add -q "$(wt hoststacked)" feat/hoststacked
# work that landed, then the branch was brought up to main: the next piece of work may start there
item reused; merge reused; g checkout -q main; g merge -q --no-ff -m Release develop; g checkout -q develop
git -C "$(wt reused)" merge -q --ff-only main; g merge -q --no-ff -m "Merge main back" main
# GitHub's merge subject names the owner before the branch
item ghub; g push -q origin feat/ghub; g worktree remove "$(wt ghub)"; g branch -q -D feat/ghub; g fetch -q origin; g worktree add -q "$(wt ghub)" feat/ghub
g merge -q --no-ff -m "Merge pull request ${HASH}12 from someone/feat/ghub" feat/ghub
out="$(run --landed)"; check "new branches from the host" 0 "$?"
gone ghub
stays hostnew "cut from main on the host"; stays hoststacked "cut from a landed branch on the host"; stays reused "brought up to main after its landing"

# --- the host merged it: origin is ahead, the local dev branch and the checkout do not move ---------------------------------------------
mkrepo o; git init -q --bare "$tmp/o-origin.git"; g remote add origin "$tmp/o-origin.git"
item hosted; g push -q origin develop feat/hosted
git clone -q -b develop "$tmp/o-origin.git" "$tmp/o-host"; ident "$tmp/o-host"
git -C "$tmp/o-host" merge -q --no-ff -m "Merge branch 'feat/hosted' into 'develop'" origin/feat/hosted; git -C "$tmp/o-host" push -q origin develop
echo "owner edit" >>"$repo/base.txt"
before="$(branches)"; status="$(g status --porcelain)"
out="$(run --landed)"; check "merged on the host" 0 "$?"
gone hosted
same "local branches do not move" "$before" "$(branches)"; same "the owner's edits stay" "$status" "$(g status --porcelain)"
same "the main folder stays on develop" develop "$(g symbolic-ref --short HEAD)"; absent "no FETCH_HEAD is written" "$repo/.git/FETCH_HEAD"

# an origin that does not answer: a warning, and the refs at hand still count
item offline; merge offline; g remote set-url origin "$tmp/no-such.git"
out="$(run --landed)"; check "origin does not answer" 0 "$?"
contains "it says so" "could not fetch develop" "$out"; gone offline

# --- a worktree in use ---------------------------------------------------------------------------------------------------------------
mkrepo p; item busy; merge busy; mkdir "$(wt busy)/node_modules"
( cd "$(wt busy)/node_modules" && exec sleep "$SLEEP_SECONDS" ) & holder=$!
until [ "$(ps -o comm= -p "$holder" | sed 's|.*/||')" = sleep ]; do :; done
out="$(run --landed)"; check "a process works in it" 0 "$?"
stays busy "a worktree a process uses"; lacks "a normal run is silent about it" "kept " "$out"
out="$(run --landed --dry-run)"; contains "a dry run names the PID" "kept $(wt busy): in use by process $holder" "$out"
stop_holder
# a path lsof prints in another form, in a UTF-8 locale
accented="$repo.worktrees/café"
g worktree add -q -b feat/accent "$accented"; echo a >"$accented/a.txt"; git -C "$accented" add -A; git -C "$accented" commit -q -m a; g merge -q --no-ff -m m feat/accent
out="$(LC_ALL=en_US.UTF-8 run --landed --dry-run)"
lacks "an accented path is not judged free" "would remove worktree $accented" "$out"; contains "it says so" "kept $accented: cannot tell whether a process uses it" "$out"
mkdir -p "$tmp/blind"; printf '#!/bin/sh\nexit 1\n' >"$tmp/blind/lsof"; chmod +x "$tmp/blind/lsof"
out="$(PATH="$tmp/blind:$PATH" run --landed)"; check "lsof shows nothing" 0 "$?"
stays busy "no answer from lsof keeps it"; lacks "a normal run is silent about it" "kept " "$out"
out="$(PATH="$tmp/blind:$PATH" run --landed --dry-run)"; contains "and a dry run says so" "kept $(wt busy): cannot tell whether a process uses it" "$out"
out="$(run --landed)"; gone busy
# a commit made while the checks run: the branch is no longer the merged one
item racing; merge racing; mkdir -p "$tmp/racer"
printf '#!/bin/sh\nPATH="%s"\n[ -e "%s/late.txt" ] || { cd "%s" && echo late >late.txt && git add late.txt && git commit -q -m late; } >/dev/null 2>&1\nexec "%s" "$@"\n' \
  "$PATH" "$(wt racing)" "$(wt racing)" "$(command -v lsof || echo /usr/sbin/lsof)" >"$tmp/racer/lsof"; chmod +x "$tmp/racer/lsof"
out="$(PATH="$tmp/racer:$PATH" run --landed)"; stays racing "a commit made during the run"

# --- ignored files ---------------------------------------------------------------------------------------------------------------------
mkrepo i
for n in output copy secret notes link; do item "$n"; merge "$n"; done
mkdir -p "$(wt output)/node_modules/p" "$(wt notes)/private/deep" "$(wt copy)/private" "$repo/private"
echo x >"$(wt output)/node_modules/p/i.js"; echo x >"$(wt output)/run.log"
echo KEY=1 >"$repo/.env"; echo KEY=1 >"$(wt copy)/.env"; echo n >"$repo/private/n.md"; echo n >"$(wt copy)/private/n.md"
echo KEY=other >"$(wt secret)/.env"
echo only-here >"$(wt notes)/private/deep/a.md"
ln -s "$repo/.env" "$(wt link)/.env"
out="$(run --landed)"; check "ignored files" 0 "$?"
gone output; gone copy; gone link
lacks "ignored files: a normal run prints no kept line" "kept " "$out"
for n in output copy link; do same "build output, equal copies and links are held nowhere ($n)" 0 "$(held_under "$(wt "$n")")"; done
# an ignored file that is only there does not keep the worktree: it is held, with its path
gone secret; held_has "a .env that differs from the main folder's is held" "$(wt secret)/.env" KEY=other
gone notes; held_has "a private note that is only here is held" "$(wt notes)/private/deep/a.md" only-here
lacks "nothing is said about held files" "private/deep/a.md" "$out"
exists "the main folder's .env" "$repo/.env"
# the main folder's file is a link to the worktree's: the file is the only copy, so it is held or stays, never lost
item origin-env; merge origin-env; rm "$repo/.env"; echo only >"$(wt origin-env)/.env"; ln -s "$(wt origin-env)/.env" "$repo/.env"
# ignored folders in ignored folders
item nested; merge nested; mkdir -p "$(wt nested)/private/a/b"; echo one >"$(wt nested)/private/a/b/one.md"; echo two >"$(wt nested)/private/a/b/.env"
# build output of the newer tools is not held
item newout; merge newout
for d in .derived .export .astro .vercel .expo; do mkdir -p "$(wt newout)/$d/x"; echo gen >"$(wt newout)/$d/x/f"; done
# edits git was told not to look at
for f in assume-unchanged skip-worktree; do item "$f"; merge "$f"; git -C "$(wt "$f")" update-index "--$f" base.txt; echo mine >"$(wt "$f")/base.txt"; done
# another worktree under an ignored build folder
item parent; merge parent; g worktree add -q -b feat/inner "$(wt parent)/node_modules/inner"; echo w >"$(wt parent)/node_modules/inner/w.txt"
out="$(run --landed)"; check "layouts that hide files" 0 "$?"
lacks "layouts: a normal run prints no kept line" "kept " "$out"
if [ -e "$(wt origin-env)" ]; then [ "$(cat "$(wt origin-env)/.env")" = only ] || { echo "  the main folder's link target changed"; fails=$((fails+1)); }
else held_has "the only copy of a linked .env is held" "$(wt origin-env)/.env" only; fi
gone nested; held_has "a nested ignored file is held" "$(wt nested)/private/a/b/one.md" one; held_has "a nested .env is held" "$(wt nested)/private/a/b/.env" two
gone newout; same "build output of .derived, .export, .astro, .vercel and .expo is held nowhere" 0 "$(held_under "$(wt newout)")"
stays assume-unchanged "an assume-unchanged edit"; stays skip-worktree "a skip-worktree edit"
stays parent "another worktree is inside"; exists "the inner worktree's file" "$(wt parent)/node_modules/inner/w.txt"
out="$(run --landed --dry-run)"
for pass in first second; do
  contains "dry run ($pass): hidden edits" "kept $(wt assume-unchanged): files whose changes git was told to skip" "$out"
  contains "dry run ($pass): the other hidden edit" "kept $(wt skip-worktree): files whose changes git was told to skip" "$out"
  contains "dry run ($pass): inner worktree" "kept $(wt parent): another worktree is inside it" "$out"
  out="$(run --landed --dry-run)"
done

# --- squash landings: only through the item's Refs trailer ----------------------------------------------------------------------------------
at() { GIT_AUTHOR_DATE="$1 +0000" GIT_COMMITTER_DATE="$1 +0000" git "${@:AFTER_DATE}"; }
mkrepo s
for n in 7-a noid 8-later; do cut "$n"; echo "$n" >"$(wt "$n")/$n.txt"; git -C "$(wt "$n")" add -A; at "$T_BRANCH" -C "$(wt "$n")" commit -q -m "$n"; done
cut 7-b feat/7-a                                        # the same item's next branch, no commit of its own
for n in 7-a noid 8-later; do g merge -q --squash "feat/$n"; at "$T_LANDING" -C "$repo" commit -q -m "feat: $n" -m "Refs: ${HASH}${n%%-*}"; done
work 8-later again
g worktree add -q -b feat/7-empty "$(wt 7-empty)" develop~"$DEV_BACK"; at "$T_BRANCH" -C "$(wt 7-empty)" commit -q --allow-empty -m "start 7"
out="$(run --landed)"; check "squash landings" 0 "$?"
gone 7-a; stays 7-b "the item's next branch, no commit of its own"
stays 7-empty "the item's branch with only an empty commit"
stays noid "a squash with no item id in the branch name"; stays 8-later "a commit after the squash"

# --- no adapter: the dev branch is main --------------------------------------------------------------------------------------------------------
mkrepo n noadapter; item plain; merge plain; item open
out="$(run --landed)"; check "no adapter" 0 "$?"; gone plain; stays open "unmerged"

# --- a merge that only --landed sees: the other modes stay as they were -------------------------------------------------------------------------
mkrepo x; item quiet; merge quiet
same "sweep without options still says nothing" "" "$(run)"; same "--merged-into develop too" "" "$(run --merged-into develop)"
exists "both keep it" "$(wt quiet)"

# --- the machine setting: removal is on unless it says "none" ------------------------------------------------------------------------------------
mkrepo m; for n in done1 done2 dirty; do item "$n"; merge "$n"; done; item open; echo x >"$(wt dirty)/x.txt"
listed() {   # listed LABEL: every finished worktree is there and named, and how to remove it
  for n in done1 done2; do exists "$1: keeps $n" "$(wt "$n")"; contains "$1: lists $n" "finished worktree $(wt "$n") (feat/$n)" "$out"; done
  lacks "$1: removes nothing" "removed worktree" "$out"; lacks "$1: counts nothing as cleaned" "Cleaned:" "$out"
  lacks "$1: an unmerged worktree is not listed" "$(wt open)" "$out"; lacks "$1: a dirty one is not listed as finished" "finished worktree $(wt dirty)" "$out"
  same "$1: one line says how to remove them" 1 "$(grep -c 'git worktree remove' <<<"$out")"
  contains "$1: names the setting" 'remove_finished_worktrees' "$out"; contains "$1: names the file" "$settings" "$out"
}
removed_all() { gone done1; gone done2; stays dirty "$1: a dirty one"; stays open "$1: an unmerged one"; lacks "$1: no complaint" "sweep:" "$out"; }
rebuild_n=0
rebuild() { rebuild_n=$((rebuild_n + 1)); mkrepo "m$rebuild_n"; for n in done1 done2 dirty; do item "$n"; merge "$n"; done; item open; echo x >"$(wt dirty)/x.txt"; }
# no file, an empty object, another key, "all": they go
rm "$settings"
out="$(run --landed --dry-run)"; check "no settings file, dry run" 0 "$?"
contains "no settings file, dry run: would remove done1" "would remove worktree $(wt done1) (feat/done1)" "$out"; exists "no settings file, dry run: keeps it" "$(wt done1)"
lacks "no settings file, dry run: lists nothing as finished" "finished worktree" "$out"
out="$(run --landed)"; check "no settings file" 0 "$?"; removed_all "no settings file"
for s in '{}' '{"other": "none"}' "$SET_ALL"; do
  rebuild; echo "$s" >"$settings"; out="$(run --landed)"; check "$s" 0 "$?"; removed_all "$s"
done
# "none": listed on every run, dry run too
rebuild; echo '{"remove_finished_worktrees": "none"}' >"$settings"
out="$(run --landed)"; check "none" 0 "$?"; listed "none"; lacks "none: no complaint" "sweep:" "$out"
out="$(run --landed)"; listed "none, a second run"
out="$(run --landed --dry-run)"; listed "none, a dry run"; lacks "none, a dry run promises no removal" "would remove" "$out"
# an unreadable file or another value: listed, with one line on stderr
for s in '{"remove_finished_worktrees": "yes"}' '{"remove_finished_worktrees": true}' '{"remove_finished_worktrees": null}'; do
  echo "$s" >"$settings"; out="$(run --landed)"; check "$s" 0 "$?"; listed "$s"; contains "$s: says so" "sweep: $settings: remove_finished_worktrees is " "$out"
  err="$( cd "$repo" && "$sw" --landed 2>&1 >/dev/null )"; contains "$s: on stderr" "sweep: $settings" "$err"
done
for s in 'not json' '' '["all"]'; do
  printf '%s' "$s" >"$settings"; out="$(run --landed)"; check "settings [$s]" 0 "$?"; listed "settings [$s]"; contains "settings [$s]: says so" "sweep: cannot read $settings" "$out"
  err="$( cd "$repo" && "$sw" --landed 2>&1 >/dev/null )"; contains "settings [$s]: on stderr" "sweep: cannot read $settings" "$err"
done
rm "$settings"; mkdir "$settings"; out="$(run --landed)"; listed "a folder in its place"; contains "a folder in its place: says so" "sweep: cannot read $settings" "$out"; rmdir "$settings"
out="$(run --merged-into develop)"; lacks "the other modes do not read it" "remove_finished_worktrees" "$out"
echo "$SET_ALL" >"$tmp/other.json"
out="$(AGENT_KIT_SETTINGS="$tmp/other.json" run --landed)"; check "AGENT_KIT_SETTINGS" 0 "$?"; gone done1; gone done2
same "nothing finished is left: nothing is printed" "" "$(run --landed)"

# --- only folders where sessions make worktrees are swept: below .worktrees/ or .claude/worktrees/ in the main folder, below <main folder>.worktrees/,
#     below a .t3/worktrees/ folder in the home, each by real path. Anywhere else stays, whatever its state; only --dry-run names it. ----------------------
echo "$SET_ALL" >"$settings"
mkrepo f
sess=("$repo/.worktrees/a" "$repo/.claude/worktrees/b" "$repo.worktrees/c" "$HOME/.t3/worktrees/proj/d" "$HOME/.t3/worktrees/direct")
mkdir -p "$tmp/linked-away" "$repo/.worktrees"; ln -s "$tmp/linked-away" "$repo/.worktrees/lnk"
elsewhere=("$tmp/f-next" "$tmp/mine/e" "$tmp/my.worktrees/f" "$repo/.worktrees-old/g" "$repo/.claude/worktrees-old/h" "$repo.worktrees-old/i" "$HOME/.t3/worktrees-old/j" "$repo/.worktrees/lnk/k" "$tmp/other.worktrees/l")
for w in "${sess[@]}" "${elsewhere[@]}"; do
  g worktree add -q -b "feat/${w##*/}" "$w"; echo x >"$w/${w##*/}.txt"; git -C "$w" add -A; git -C "$w" commit -q -m "work ${w##*/}"; g merge -q --no-ff -m "Merge branch 'feat/${w##*/}'" "feat/${w##*/}"
done
at_listed() { g worktree list --porcelain | sed -n 's/^worktree //p' | grep -E "/$1\$" | tail -n 1; }   # where git lists the worktree named $1
outlisted=(); for w in "${elsewhere[@]}"; do outlisted+=("$(at_listed "${w##*/}")"); done   # git lists a worktree by its real path
out="$(run --landed --dry-run)"; check "folders: --dry-run" 0 "$?"
for w in "${sess[@]}"; do contains "folders, dry run: would remove $w" "would remove worktree $w (feat/${w##*/})" "$out"; done
for lp in "${outlisted[@]}"; do
  contains "folders, dry run: names $lp" "kept $lp:" "$out"; lacks "folders, dry run: would not remove $lp" "would remove worktree $lp" "$out"
done
out="$(run --landed)"; check "folders: --landed" 0 "$?"
for w in "${sess[@]}"; do absent "folders: $w goes" "$w"; contains "folders: $w is reported removed" "removed worktree $w (feat/${w##*/})" "$out"; done
for lp in "${outlisted[@]}"; do exists "folders: $lp stays" "$lp"; lacks "folders: a normal run does not name $lp" "$lp" "$out"; done
lacks "folders: a normal run prints no kept line" "kept " "$out"
same "folders: the last line counts the session folders only" "Cleaned: ${#sess[@]} worktree(s), 0 process(es)" "$(tail -n 1 <<<"$out")"
out="$(run --landed --dry-run)"; for lp in "${outlisted[@]}"; do contains "folders, second dry run: names $lp again" "kept $lp:" "$out"; done
echo '{"remove_finished_worktrees": "none"}' >"$settings"; out="$(run --landed)"
lacks "folders, none: a worktree outside is not even listed as finished" "finished worktree $tmp/f-next" "$out"; echo "$SET_ALL" >"$settings"

# --- what must stay (A11): uncommitted files, an unmerged branch, a worktree in use, a folder a link points to, any file outside the worktree ---------------------
mkrepo z
mkdir -p "$tmp/z-target1/sub" "$tmp/z-target2" "$tmp/z-outside" "$repo/private"
echo t1 >"$tmp/z-target1/sub/keep.txt"; echo t2 >"$tmp/z-target2/keep.txt"; echo o >"$tmp/z-outside/file.txt"
echo main-note >"$repo/private/mine.md"; echo MAIN=1 >"$repo/.env"; echo home >"$HOME/important.txt"; echo built >"$repo/base-copy.txt"
cut linked; ln -s "$tmp/z-target1" "$(wt linked)/tracked-link"; git -C "$(wt linked)" add tracked-link; git -C "$(wt linked)" commit -q -m "a link to a folder"
mkdir -p "$(wt linked)/private"; ln -s "$tmp/z-target2" "$(wt linked)/private/out"; ln -s "$repo" "$(wt linked)/private/main"; ln -s "$tmp/z-outside/file.txt" "$(wt linked)/private/file-link"
merge linked
item dirty2; merge dirty2; echo wip >"$(wt dirty2)/wip.txt"
item unmerged2
item inuse; merge inuse; mkdir -p "$(wt inuse)/node_modules"
( cd "$(wt inuse)/node_modules" && exec sleep "$SLEEP_SECONDS" ) & holder=$!
until [ "$(ps -o comm= -p "$holder" | sed 's|.*/||')" = sleep ]; do :; done
mkdir -p "$tmp/z-next"; g worktree add -q -b feat/outside "$tmp/z-next/w"; echo o >"$tmp/z-next/w/o.txt"; git -C "$tmp/z-next/w" add -A; git -C "$tmp/z-next/w" commit -q -m o; merge outside
out="$(run --landed)"; check "A11" 0 "$?"
gone linked
same "a link to a folder: the folder and its file are intact" t1 "$(cat "$tmp/z-target1/sub/keep.txt" 2>/dev/null)"
same "an ignored link to a folder: the folder and its file are intact" t2 "$(cat "$tmp/z-target2/keep.txt" 2>/dev/null)"
same "a link to the main folder: its files are intact" main-note "$(cat "$repo/private/mine.md" 2>/dev/null)"; same "...and its .env" MAIN=1 "$(cat "$repo/.env" 2>/dev/null)"
same "a link to a file: the file is intact" o "$(cat "$tmp/z-outside/file.txt" 2>/dev/null)"
same "a file in the home is intact" home "$(cat "$HOME/important.txt" 2>/dev/null)"; exists "the main folder" "$repo/.git"
stays dirty2 "uncommitted files"; exists "its untracked file" "$(wt dirty2)/wip.txt"
stays unmerged2 "an unmerged branch"; stays inuse "a worktree in use"
exists "a worktree outside the session folders" "$tmp/z-next/w"; lacks "...and a normal run does not name it" "$tmp/z-next/w" "$out"
lacks "A11: a normal run prints no kept line" "kept " "$out"
stop_holder
out="$(run --landed --dry-run)"; contains "A11, dry run: names the dirty worktree" "kept $(wt dirty2): uncommitted files" "$out"
contains "A11, dry run: names the one outside" "kept $tmp/z-next/w:" "$out"

# --- --landed also runs the task-file scan, silently; the other modes do not ----------------------------------------------
readonly ITEM_TASK=64 TASK_DAY=86400 TASK_LAND_DAYS=5 TASK_FILE_DAYS=8
export AGENT_KIT_CHECK_LOG="$tmp/state/checks.jsonl" AGENT_KIT_OUTCOME_LOG="$tmp/state/outcomes.jsonl"
unset AGENT_KIT_TASK_FILES_SECONDS
taskrepo() {   # taskrepo NAME: a landed item with old task files, and nothing for the worktree sweep to do
  local landed files
  mkrepo "$1"; landed=$(( $(date +%s) - TASK_LAND_DAYS * TASK_DAY )); files=$(( $(date +%s) - TASK_FILE_DAYS * TASK_DAY ))
  GIT_AUTHOR_DATE="@$landed +0000" GIT_COMMITTER_DATE="@$landed +0000" g commit -q --allow-empty -m "feat: task" -m "Refs: #$ITEM_TASK"
  task="$repo/private/features/$ITEM_TASK-task"; mkdir -p "$task"
  printf 'Title: task\n' >"$task/item.md"; printf 'Verdict: ready\n' >"$task/playtest.md"; echo brief >"$task/brief.md"
  find "$task" -exec perl -e 'my $t = shift; utime $t, $t, @ARGV' "$files" {} +
}
untouched() { exists "$1: the brief stays" "$task/brief.md"; absent "$1: no state file" "$task/cleanup.md"; }
scanned() { absent "$1: the brief is cleaned away" "$task/brief.md"; exists "$1: the state file" "$task/cleanup.md"; }
taskrepo task1
run >/dev/null; untouched "a plain sweep"
run --merged-into develop >/dev/null; untouched "--merged-into"
run --landed --dry-run >/dev/null; untouched "--landed --dry-run"
out="$(run --landed)"; check "--landed with a task to clean" 0 "$?"; same "the scan adds no output" "" "$out"; scanned "--landed"
taskrepo task2; echo '{"remove_finished_worktrees": "none"}' >"$settings"
out="$(run --landed)"; check "--landed, worktrees stay" 0 "$?"; same "no output" "" "$out"; scanned "--landed with remove_finished_worktrees none"
echo "$SET_ALL" >"$settings"
taskrepo task3; echo '{"clean_task_files": "none"}' >"$settings"
out="$(run --landed)"; check "--landed, clean_task_files none" 0 "$?"; untouched "clean_task_files none"
echo "$SET_ALL" >"$settings"
# a scan that cannot do its work does not change the exit code or the output
taskrepo task4; echo file >"$tmp/a-file"
out="$(AGENT_KIT_HELD="$tmp/a-file/held" run --landed)"; check "--landed, a scan that fails" 0 "$?"; same "a failing scan says nothing" "" "$out"; untouched "a failing scan"

exit "$fails"
