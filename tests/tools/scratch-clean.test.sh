#!/usr/bin/env bash
# kit/bin/stages/scratch-clean [--dry-run] PATH...: removes files and folders only deep inside the temp roots. Fixtures live in
# a made-up folder that this test makes the TMPDIR root, so /tmp and the real $TMPDIR are never touched; the one folder
# the test makes in /tmp (a root's child, refused) is removed by the test. "Outside" is a folder in the checkout.
# Work that a removal could lose is not refused: it is moved into the holding folder (kit/bin/stages/held), here a made-up
# folder in AGENT_KIT_HELD, and the line is `removed PATH` all the same.
source "$(dirname "$0")/../lib/lib.sh"
source "$src/tests/lib/held-lib.sh"
readonly EXIT_REFUSED=1
readonly EXIT_USAGE=2
readonly MIN_ALLOW_ENTRIES=3
readonly ROOT_CHILD_PREFIX=/tmp/scratch-clean-test-child-
readonly IN_TEMP_LABEL_ARGS=2
readonly NO_COMMAND=127
sc="$src/kit/bin/stages/scratch-clean"
# In the system's temp folder whatever TMPDIR the run has: the cases below need a fixture root inside a system root.
base="$(env -u TMPDIR mktemp -d)"; base="$(cd "$base" && pwd -P)"
hroot="$(mktemp -d)"; hroot="$(cd "$hroot" && pwd -P)"
export AGENT_KIT_HELD="$hroot/held" HOME="$hroot/home"; mkdir -p "$HOME"
outside="$(mktemp -d "$src/tests/.scratch-outside.XXXXXX")"; outside="$(cd "$outside" && pwd -P)"
rootchild="$ROOT_CHILD_PREFIX$$"
trap 'rm -rf "$base" "$outside" "$rootchild" "$hroot"' EXIT
export TMPDIR="$base"
run() { "$sc" "$@" 2>&1; }
git_() { git -c user.name=t -c user.email=t@example.com "$@"; }
mkfile() { mkdir -p "$(dirname "$1")"; echo x >"$1"; }
same_() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }

[ -x "$sc" ] || { echo "  $sc is not an executable file"; exit 1; }
case "$outside" in "$base"/*|/tmp/*|/private/tmp/*) echo "  the checkout lies inside a temp root; cannot test"; exit 1 ;; esac

# A folder tree under a temp root is removed, with a link inside it removed as a link.
mkfile "$base/work/tree/a/b/f1"; mkfile "$base/work/tree/g"; mkfile "$outside/keep"
ln -s "$outside" "$base/work/tree/a/inner-link"
out="$(run "$base/work/tree")"; rc=$?; check "removes a tree" 0 "$rc"
contains "says removed" "removed $base/work/tree" "$out"
[ ! -e "$base/work/tree" ] || { echo "  the tree is still there"; fails=$((fails+1)); }
[ -f "$outside/keep" ] || { echo "  a link inside the tree was followed out"; fails=$((fails+1)); }
mkfile "$base/work/file1"
out="$(run "$base/work/file1")"; rc=$?; check "removes a file" 0 "$rc"; [ ! -e "$base/work/file1" ] || { echo "  the file is still there"; fails=$((fails+1)); }

# A tree with read-only folders (a copy of an installed kit) goes too. A link in it to a read-only folder outside goes as a link.
mkfile "$base/work/ro/bin/sub/f"; mkfile "$outside/ro-keep/f"; ln -s "$outside/ro-keep" "$base/work/ro/bin/sub/link"
chmod a-w "$outside/ro-keep"; chmod -R a-w "$base/work/ro/bin"; mode_before="$(/bin/ls -ld "$outside/ro-keep" | cut -c1-10)"
out="$(run "$base/work/ro")"; rc=$?; check "removes a tree with read-only folders" 0 "$rc"
same_ "read-only tree line" "removed $base/work/ro" "$out"
[ ! -e "$base/work/ro" ] || { echo "  the read-only tree is still there"; fails=$((fails+1)); chmod -R u+w "$base/work/ro"; }
[ -f "$outside/ro-keep/f" ] || { echo "  a link to a read-only folder was followed out"; fails=$((fails+1)); }
same_ "mode of the linked folder" "$mode_before" "$(/bin/ls -ld "$outside/ro-keep" | cut -c1-10)"
chmod u+w "$outside/ro-keep"

# A folder that cannot be read stays: the search for repositories could not look inside it.
mkfile "$base/work/shut/in/f"; chmod 000 "$base/work/shut/in"
out="$(run "$base/work/shut")"; rc=$?; check "unreadable folder" "$EXIT_REFUSED" "$rc"; contains "unreadable folder refused" "refused $base/work/shut:" "$out"
chmod u+rwx "$base/work/shut/in" && [ -f "$base/work/shut/in/f" ] || { echo "  an unreadable folder was emptied"; fails=$((fails+1)); }

# Several paths in one call.
mkfile "$base/work/m1/f"; mkfile "$base/work/m2/f"
out="$(run "$base/work/m1" "$base/work/m2")"; rc=$?; check "two paths" 0 "$rc"
[ ! -e "$base/work/m1" ] && [ ! -e "$base/work/m2" ] || { echo "  one of two paths is still there"; fails=$((fails+1)); }

# A dry run says what it would do and removes nothing.
mkfile "$base/work/dry/f"
out="$(run --dry-run "$base/work/dry")"; rc=$?; check "dry run" 0 "$rc"
contains "dry run line" "would remove $base/work/dry" "$out"; [ -f "$base/work/dry/f" ] || { echo "  the dry run removed the tree"; fails=$((fails+1)); }

# Refused: outside the roots.
out="$(run "$outside")"; rc=$?; check "outside the roots" "$EXIT_REFUSED" "$rc"
contains "refused line" "refused $outside:" "$out"; [ -f "$outside/keep" ] || { echo "  an outside folder was touched"; fails=$((fails+1)); }

# Refused: a root, a root's child, an ancestor of a root.
for root in /tmp /private/tmp /var/folders /private/var/folders "$base"; do
  [ -d "$root" ] || continue   # the /private roots are on macOS only
  out="$(run --dry-run "$root")"; rc=$?; check "root $root" "$EXIT_REFUSED" "$rc"; contains "root $root refused" "refused" "$out"
done
mkfile "$base/child/f"
out="$(run "$base/child")"; rc=$?; check "child of the TMPDIR root" 0 "$rc"; [ ! -e "$base/child" ] || { echo "  a root's child was not removed"; fails=$((fails+1)); }
mkdir -p "$rootchild"
out="$(run "$rootchild")"; rc=$?; check "child of /tmp" 0 "$rc"; [ ! -e "$rootchild" ] || { echo "  a child of /tmp was not removed"; fails=$((fails+1)); }
mk="$(mktemp -d "$TMPDIR/tmp.XXXXXX")"; mkfile "$mk/f"
out="$(run "$mk")"; rc=$?; check "a mktemp -d folder" 0 "$rc"; [ ! -e "$mk" ] || { echo "  a mktemp -d folder was not removed"; fails=$((fails+1)); }
# /var/folders is no root: another app's cache folder next to the temp folder is outside the roots.
cache="$(dirname "$(dirname "$base")")/C/scratch-clean-test-$$"
case "$base" in /private/var/folders/*) mkfile "$cache/foo"
  out="$(run "$cache/foo")"; rc=$?; check "/var/folders cache folder" "$EXIT_REFUSED" "$rc"; contains "cache refused as outside" "outside the temp roots" "$out"
  [ -f "$cache/foo" ] || { echo "  a /var/folders cache file was removed"; fails=$((fails+1)); }; rm -rf "$cache" ;; esac
# An agent session folder: a session's own folders are refused; a scratchpad is emptied and stays; what lies inside it goes.
sess="$base/claude-501/s/abc123"; mkfile "$sess/scratchpad/x/f"; mkfile "$sess/scratchpad/g"; mkfile "$sess/tasks/t1"; mkfile "$sess/scratchpad/tasks/t2"
sess2="$base/claude-501/s2/def456"; mkfile "$sess2/scratchpad/y"; mkfile "$sess2/tasks/t3"
for refused in "$base/claude-501" "$base/claude-501/s" "$sess" "$sess/tasks" "$sess/tasks/t1" "$sess/scratchpad/tasks/t2"; do
  out="$(run "$refused")"; rc=$?; check "session folder $refused" "$EXIT_REFUSED" "$rc"; contains "session reason" "running sessions" "$out"
  [ -e "$refused" ] || { echo "  $refused was removed"; fails=$((fails+1)); }
done
out="$(run "$sess/scratchpad/x")"; rc=$?; check "inside a scratchpad" 0 "$rc"; [ ! -e "$sess/scratchpad/x" ] && [ -f "$sess/scratchpad/g" ] || { echo "  scratchpad removal wrong"; fails=$((fails+1)); }
# A scratchpad folder itself is emptied, hidden files and links included, and stays; the neighbours are not touched.
rm -rf "$sess/scratchpad/tasks"
mkfile "$sess/scratchpad/.hidden" h; mkfile "$sess/scratchpad/sub dir/with space" w; ln -s "$outside" "$sess/scratchpad/out-link"
out="$(run "$sess/scratchpad")"; rc=$?; check "a scratchpad folder" 0 "$rc"; contains "scratchpad: removed line" "removed $sess/scratchpad" "$out"
[ -d "$sess/scratchpad" ] || { echo "  the scratchpad folder itself was removed"; fails=$((fails+1)); }
same_ "the scratchpad is empty" "" "$(/bin/ls -A "$sess/scratchpad" 2>/dev/null)"
[ -f "$outside/keep" ] || { echo "  emptying a scratchpad followed a link out"; fails=$((fails+1)); }
[ -f "$sess/tasks/t1" ] && [ -f "$sess2/scratchpad/y" ] && [ -f "$sess2/tasks/t3" ] || { echo "  emptying a scratchpad touched a tasks folder or another session"; fails=$((fails+1)); }
out="$(run "$sess/scratchpad")"; rc=$?; check "an empty scratchpad again" 0 "$rc"
out="$(run --dry-run "$sess2/scratchpad")"; rc=$?; check "dry run on a scratchpad" 0 "$rc"; contains "dry run line" "would remove $sess2/scratchpad" "$out"; [ -f "$sess2/scratchpad/y" ] || { echo "  the dry run emptied a scratchpad"; fails=$((fails+1)); }
# A direct child of a claude-* folder goes when neither it nor a folder up to 3 levels below is a scratchpad or tasks folder.
mkfile "$base/claude-501/probe/f"; mkfile "$base/claude-501/probe two/a/b/c/f"; mkfile "$base/claude-501/loose-file"
for child in probe "probe two" loose-file; do
  out="$(run "$base/claude-501/$child")"; rc=$?; check "direct child $child" 0 "$rc"; contains "$child: removed line" "removed $base/claude-501/$child" "$out"
  [ ! -e "$base/claude-501/$child" ] || { echo "  the direct child $child was not removed"; fails=$((fails+1)); }
done
mkfile "$base/claude-501/has-pad/u/scratchpad/f"; mkfile "$base/claude-501/has-tasks/u/tasks/f"; mkfile "$base/claude-501/deeper/a/b/scratchpad/f"; mkfile "$base/claude-501/tasks/f"
mkfile "$base/claude-501/-Users-x-proj/f"
for refused in has-pad has-tasks deeper tasks -Users-x-proj; do
  out="$(run "$base/claude-501/$refused")"; rc=$?; check "direct child $refused" "$EXIT_REFUSED" "$rc"
  [ -e "$base/claude-501/$refused" ] || { echo "  the direct child $refused was removed"; fails=$((fails+1)); }
done
[ -f "$base/claude-501/has-pad/u/scratchpad/f" ] && [ -f "$sess/tasks/t1" ] && [ -f "$sess2/tasks/t3" ] || { echo "  another session's folder was touched"; fails=$((fails+1)); }
out="$(run --dry-run "$(dirname "$base")")"; rc=$?; check "folder above a root" "$EXIT_REFUSED" "$rc"

# Refused: a ".." that leaves the roots, and a link that points outside. Nothing outside is touched.
ups=""; d="$base/work"; while [ "$d" != / ]; do ups="$ups../"; d="$(dirname "$d")"; done
out="$(run "$base/work/${ups}${outside#/}")"; rc=$?; check ".. escape" "$EXIT_REFUSED" "$rc"; [ -f "$outside/keep" ] || { echo "  a .. escape removed an outside folder"; fails=$((fails+1)); }
ln -s "$outside" "$base/work/out-link"
out="$(run "$base/work/out-link")"; rc=$?; check "link pointing outside" "$EXIT_REFUSED" "$rc"
contains "link refused line" "refused $base/work/out-link:" "$out"; [ -f "$outside/keep" ] || { echo "  a link removed its outside target"; fails=$((fails+1)); }
[ -L "$base/work/out-link" ] || { echo "  the refused link was removed"; fails=$((fails+1)); }

# A path that does not exist is done: nothing is printed, and the other paths of the call still go.
out="$(run "$base/work/nope")"; rc=$?; check "missing path" 0 "$rc"; same_ "missing path prints nothing" "" "$out"
out="$(run --dry-run "$base/work/nope")"; rc=$?; check "missing path, dry run" 0 "$rc"; same_ "missing path, dry run, prints nothing" "" "$out"
mkfile "$base/work/after-missing/f"
out="$(run "$base/work/nope" "$base/work/after-missing")"; rc=$?; check "missing path and a real one" 0 "$rc"
same_ "only the real one is named" "removed $base/work/after-missing" "$out"; [ ! -e "$base/work/after-missing" ] || { echo "  the path after a missing one stayed"; fails=$((fails+1)); }

# Git: a linked worktree of a repository outside the roots. Clean, it goes with `git worktree remove`; with uncommitted files
# it is held and the owning repository's entry is pruned; a locked one is refused; a folder that holds one is refused.
main="$outside/main"; mkdir -p "$main"; git_ -C "$main" init -q; echo a >"$main/a"; git_ -C "$main" add a; git_ -C "$main" commit -q -m "chore: first"
listed() { [ -n "$(git_ -C "$main" worktree list --porcelain | grep -xF "worktree $1")" ]; }
held_before="$(held_count)"
git_ -C "$main" worktree add -q "$base/work/wt-dirty" -b dirty-branch; echo more >"$base/work/wt-dirty/new-file"
out="$(run --dry-run "$base/work/wt-dirty")"; rc=$?; check "dry run on a worktree with uncommitted files" 0 "$rc"
contains "dry run says would remove" "would remove $base/work/wt-dirty" "$out"; [ -f "$base/work/wt-dirty/new-file" ] || { echo "  the dry run removed the uncommitted file"; fails=$((fails+1)); }
same_ "the dry run held nothing" "$held_before" "$(held_count)"
out="$(run "$base/work/wt-dirty")"; rc=$?; check "worktree with uncommitted files" 0 "$rc"
same_ "the line is removed, nothing to report" "removed $base/work/wt-dirty" "$out"
[ ! -e "$base/work/wt-dirty" ] || { echo "  the dirty worktree is still there"; fails=$((fails+1)); }
held_has "the uncommitted file is held with its path" "$base/work/wt-dirty/new-file" more
! listed "$base/work/wt-dirty" || { echo "  the owning repository still lists the held worktree"; fails=$((fails+1)); }
[ -z "$(find "$main/.git/worktrees" -mindepth 1 -maxdepth 1 -name 'wt-dirty*' 2>/dev/null)" ] || { echo "  the owning repository's entry for the held worktree was not pruned"; fails=$((fails+1)); }
git_ -C "$main" show-ref -q --verify refs/heads/dirty-branch || { echo "  the branch of a held worktree is gone"; fails=$((fails+1)); }
same_ "a worktree on a branch keeps no commit under refs/agent-kit/held" "" "$(git_ -C "$main" for-each-ref refs/agent-kit/held)"
git_ -C "$main" worktree add -q "$base/work/wt-clean" -b clean-branch
held_before="$(held_count)"
out="$(run "$base/work/wt-clean")"; rc=$?; check "clean linked worktree" 0 "$rc"
same_ "clean worktree: the line is removed" "removed $base/work/wt-clean" "$out"
[ ! -e "$base/work/wt-clean" ] || { echo "  a clean linked worktree was not removed"; fails=$((fails+1)); }
! listed "$base/work/wt-clean" || { echo "  the owning repository still lists the removed worktree"; fails=$((fails+1)); }
git_ -C "$main" show-ref -q --verify refs/heads/clean-branch || { echo "  the branch of a removed worktree is gone"; fails=$((fails+1)); }
same_ "a clean worktree holds nothing" "$held_before" "$(held_count)"
# Clean, with a commit no remote has: the branch stays in the owning repository, so the worktree goes.
git_ -C "$main" init -q --bare "$base/work/main-remote.git"; git_ -C "$main" remote add origin "$base/work/main-remote.git"
git_ -C "$main" worktree add -q "$base/work/wt-unpushed" -b unpushed-branch; echo u >"$base/work/wt-unpushed/u"; git_ -C "$base/work/wt-unpushed" add u; git_ -C "$base/work/wt-unpushed" commit -q -m "feat: unpushed"
out="$(run "$base/work/wt-unpushed")"; rc=$?; check "clean worktree with an unpushed commit" 0 "$rc"
[ ! -e "$base/work/wt-unpushed" ] || { echo "  a clean worktree with an unpushed commit was not removed"; fails=$((fails+1)); }
git_ -C "$main" show-ref -q --verify refs/heads/unpushed-branch || { echo "  the branch with the unpushed commit is gone"; fails=$((fails+1)); }
git_ -C "$main" remote remove origin
# HEAD on no branch, tag or remote ref: the commit is kept under refs/agent-kit/held/<entry id> in the owning repository.
git_ -C "$main" worktree add -q --detach "$base/work/wt-detached"; echo d >"$base/work/wt-detached/d.txt"; git_ -C "$base/work/wt-detached" add d.txt
git_ -C "$base/work/wt-detached" commit -q -m "feat: only here"; echo dirt >"$base/work/wt-detached/more.txt"
lonely="$(git_ -C "$base/work/wt-detached" rev-parse HEAD)"
out="$(run "$base/work/wt-detached")"; rc=$?; check "detached worktree with a commit of its own" 0 "$rc"
same_ "detached: the line" "removed $base/work/wt-detached" "$out"
[ ! -e "$base/work/wt-detached" ] || { echo "  the detached worktree is still there"; fails=$((fails+1)); }
held_has "detached: the uncommitted file is held" "$base/work/wt-detached/more.txt" dirt
heldref="$(git_ -C "$main" for-each-ref --format='%(refname) %(objectname)' refs/agent-kit/held)"
same_ "one ref keeps the commit" 1 "$(grep -c . <<<"$heldref")"
same_ "the ref points at the worktree's HEAD" "$lonely" "${heldref##* }"
refid="${heldref%% *}"; refid="${refid#refs/agent-kit/held/}"
[ -n "$(held_ids | grep -xF "$refid")" ] || { echo "  the ref name [$refid] is no held entry id"; fails=$((fails+1)); }
git_ -C "$main" cat-file -e "$lonely^{commit}" || { echo "  the commit of the detached worktree is not in the owning repository"; fails=$((fails+1)); }
# A detached HEAD that a branch already has needs no ref.
git_ -C "$main" worktree add -q --detach "$base/work/wt-detached2" dirty-branch; echo dirt >"$base/work/wt-detached2/more.txt"
refs_before="$(git_ -C "$main" for-each-ref refs/agent-kit/held | grep -c .)"
out="$(run "$base/work/wt-detached2")"; rc=$?; check "detached worktree at a branch commit" 0 "$rc"
same_ "no new ref when a branch has the commit" "$refs_before" "$(git_ -C "$main" for-each-ref refs/agent-kit/held | grep -c .)"
# A copy of a worktree has the same `.git` file: the copy is held, and the original and its entry stay whole.
git_ -C "$main" worktree add -q "$outside/live" -b live-branch
cp -R "$outside/live" "$base/work/copy"; echo changed >"$base/work/copy/a"; mkdir "$base/work/holds-copy"; cp -R "$outside/live" "$base/work/holds-copy/c"
out="$(run "$base/work/copy" "$base/work/holds-copy")"; rc=$?; check "copies of a live worktree" 0 "$rc"
[ ! -e "$base/work/copy" ] && [ ! -e "$base/work/holds-copy" ] || { echo "  a copy of a worktree is still there"; fails=$((fails+1)); }
held_has "the copy is held" "$base/work/copy/a" changed
same_ "the original worktree still works" live-branch "$(git_ -C "$outside/live" symbolic-ref --short HEAD 2>/dev/null)"; listed "$outside/live" || { echo "  the original worktree is not listed"; fails=$((fails+1)); }
git_ -C "$main" worktree remove --force "$outside/live"
# A link to a worktree goes as a link.
git_ -C "$main" worktree add -q "$base/work/wt-linked" -b linked-branch; ln -s "$base/work/wt-linked" "$base/work/wt-lnk"
out="$(run "$base/work/wt-lnk")"; rc=$?; check "a link to a worktree" 0 "$rc"
[ ! -L "$base/work/wt-lnk" ] && [ -f "$base/work/wt-linked/a" ] || { echo "  a link to a worktree: want the link gone and the worktree there"; fails=$((fails+1)); }
# A repository with uncommitted files inside a dirty worktree goes with it.
mkdir "$base/work/wt-linked/inner"; git_ -C "$base/work/wt-linked/inner" init -q; echo q >"$base/work/wt-linked/inner/q"
out="$(run "$base/work/wt-linked")"; rc=$?; check "a worktree with a repository inside" 0 "$rc"; held_has "the inner file is held" "$base/work/wt-linked/inner/q" q
# A locked worktree stays refused.
git_ -C "$main" worktree add -q "$base/work/wt-locked" -b locked-branch; git_ -C "$main" worktree lock "$base/work/wt-locked"
out="$(run "$base/work/wt-locked")"; rc=$?; check "locked worktree" "$EXIT_REFUSED" "$rc"; contains "locked worktree refused" "refused $base/work/wt-locked:" "$out"
[ -d "$base/work/wt-locked" ] || { echo "  a locked worktree was removed"; fails=$((fails+1)); }
git_ -C "$main" worktree unlock "$base/work/wt-locked"; git_ -C "$main" worktree remove "$base/work/wt-locked"
# A folder that holds a worktree stays refused, with nothing lost.
mkdir -p "$base/work/holder"; git_ -C "$main" worktree add -q "$base/work/holder/wt-inner" -b inner-branch; mkfile "$base/work/holder/other"
out="$(run "$base/work/holder")"; rc=$?; check "folder that holds a worktree" "$EXIT_REFUSED" "$rc"
[ -f "$base/work/holder/other" ] && [ -d "$base/work/holder/wt-inner" ] || { echo "  a refused path lost files"; fails=$((fails+1)); }
git_ -C "$main" worktree remove "$base/work/holder/wt-inner"
# A repository made wholly inside the roots: one with no commit and no file goes without a trace; uncommitted files and commits
# no remote has are held, also when it has no remote at all: that is the only copy.
mkdir -p "$base/work/own"; git_ -C "$base/work/own" init -q; echo a >"$base/work/own/a"; git_ -C "$base/work/own" add a; git_ -C "$base/work/own" commit -q -m "chore: first"
held_before="$(held_count)"
out="$(run "$base/work/own")"; rc=$?; check "scratch repository with no remote" 0 "$rc"; same_ "no remote: the line" "removed $base/work/own" "$out"
[ ! -e "$base/work/own" ] || { echo "  a scratch repository with no remote is still there"; fails=$((fails+1)); }
own_held="$(held_find "$base/work/own")" && [ "$(git_ -C "$own_held" log --format=%s -n 1 2>/dev/null)" = "chore: first" ] || { echo "  a commit of a repository with no remote was deleted"; fails=$((fails+1)); }
mkdir -p "$base/work/empty"; git_ init -q "$base/work/empty/plain"; git_ init -q --bare "$base/work/empty/bare.git"; held_before="$(held_count)"
out="$(run "$base/work/empty")"; rc=$?; check "empty scratch repositories" 0 "$rc"; same_ "empty scratch repositories hold nothing" "$held_before" "$(held_count)"
git_ init -q "$base/work/seed"; git_ -C "$base/work/seed" commit -q --allow-empty -m "chore: seed"; mkdir -p "$base/work/bares"; git_ clone -q --bare "$base/work/seed" "$base/work/bares/b.git"; git_ -C "$base/work/bares/b.git" remote remove origin
git_ init -q "$base/work/st"; git_ -C "$base/work/st" commit -q --allow-empty -m "chore: first"; echo s >"$base/work/st/a"; git_ -C "$base/work/st" add a; git_ -C "$base/work/st" stash -q
out="$(run "$base/work/bares" "$base/work/st")"; rc=$?; check "a bare repository and a stash, no remote" 0 "$rc"
held_find "$base/work/bares" >/dev/null || { echo "  a bare repository with commits was deleted"; fails=$((fails+1)); }
held_find "$base/work/st" >/dev/null || { echo "  a stash of a repository with no remote was deleted"; fails=$((fails+1)); }
# When git fails, the answer is not "all is pushed": the repository is held. Each row makes one in $1 with a commit no remote has.
lone_bare() { mkdir -p "$1"; git_ clone -q --bare "$base/work/seed" "$1/b.git"; git_ -C "$1/b.git" remote remove origin; }
keeps() { held_find "$2" >/dev/null || { echo "  $1: the only copy was deleted"; fails=$((fails+1)); }; }
lone_bare "$base/work/f-config"; echo '[broken' >"$base/work/f-config/b.git/config"
lone_bare "$base/work/f-line/in
ner"
git_ clone -q "$base/work/seed" "$base/work/f-ref"; git_ -C "$base/work/f-ref" checkout -q -b work; git_ -C "$base/work/f-ref" commit -q --allow-empty -m "chore: work"
git_ -C "$base/work/f-ref" checkout -q --detach origin/HEAD; tr '0-9a-f' 1 <"$base/work/f-ref/.git/refs/heads/work" >"$base/work/f-ref/.git/refs/heads/gone"
git_ clone -q "$base/work/seed" "$base/work/f-zero"; : >"$base/work/f-zero/.git/refs/heads/empty"
git_ clone -q "$base/work/seed" "$base/work/f-nested"; echo inner >"$base/work/f-nested/.git/info/exclude"
git_ clone -q "$base/work/seed" "$base/work/f-nested/inner"; git_ -C "$base/work/f-nested/inner" commit -q --allow-empty -m "chore: inner"; rm "$base/work/f-nested/inner/.git/HEAD"
run "$base/work/f-config" "$base/work/f-line" "$base/work/f-ref" "$base/work/f-zero" "$base/work/f-nested" >/dev/null; check "repositories git fails on" 0 "$?"
keeps "a broken config" "$base/work/f-config"; keeps "a missing object" "$base/work/f-ref"; keeps "an empty ref" "$base/work/f-zero"; keeps "an inner repository without HEAD" "$base/work/f-nested"
keeps "a line break in a name" "$base/work/f-line"
lone_bare "$base/work/f-safe"; lone_bare "$base/work/f-owner"
GIT_CONFIG_GLOBAL="$base/work/bare-config" git config --global safe.bareRepository explicit
GIT_CONFIG_GLOBAL="$base/work/bare-config" run "$base/work/f-safe" >/dev/null; keeps "safe.bareRepository" "$base/work/f-safe"
GIT_TEST_ASSUME_DIFFERENT_OWNER=1 run "$base/work/f-owner" >/dev/null; keeps "another owner" "$base/work/f-owner"
lone_bare "$base/work/f-nogit"; mkdir -p "$base/nogit"; printf '#!/bin/sh\nexit %s\n' "$NO_COMMAND" >"$base/nogit/git"; chmod +x "$base/nogit/git"
PATH="$base/nogit:$PATH" run "$base/work/f-nogit" >/dev/null; keeps "no git" "$base/work/f-nogit"
# A git hook hands its repository down in GIT_DIR; the answer must be about the folder that goes.
git_ clone -q "$base/work/seed" "$base/work/hooked"; git_ clone -q "$base/work/seed" "$base/work/g-clone"; git_ -C "$base/work/g-clone" commit -q --allow-empty -m "chore: work"; echo u >"$base/work/g-clone/u"
lone_bare "$base/work/g-bare"
GIT_DIR="$base/work/hooked/.git" GIT_WORK_TREE="$base/work/hooked" run "$base/work/g-clone" "$base/work/g-bare" >/dev/null
keeps "a clone under GIT_DIR" "$base/work/g-clone"; keeps "a bare repository under GIT_DIR" "$base/work/g-bare"
# A submodule that was taken out keeps its commits only in the repository's own .git folder.
git_ clone -q "$base/work/seed" "$base/work/super"; git_ -C "$base/work/super" -c protocol.file.allow=always submodule --quiet add "$base/work/seed" sub; git_ -C "$base/work/super" commit -q -m "chore: sub"
git_ -C "$base/work/super" push -q origin HEAD:refs/heads/super; git_ -C "$base/work/super/sub" commit -q --allow-empty -m "chore: lone"; git_ -C "$base/work/super" submodule --quiet deinit -f sub
same_ "the taken out submodule leaves a clean status" "" "$(git_ -C "$base/work/super" status --porcelain)"
run "$base/work/super" >/dev/null; keeps "a taken out submodule" "$base/work/super"
# A checked out submodule, where `.git` is a file: all pushed it goes, with a commit on a side branch that no remote has it is held.
for state in pushed lone; do git_ -c protocol.file.allow=always clone -q --recurse-submodules --branch super "$base/work/seed" "$base/work/sub-$state" 2>/dev/null; done
git_ -C "$base/work/sub-lone/sub" checkout -q -b side; git_ -C "$base/work/sub-lone/sub" commit -q --allow-empty -m "chore: side"; git_ -C "$base/work/sub-lone/sub" checkout -q --detach origin/HEAD
for state in pushed lone; do
  [ -f "$base/work/sub-$state/sub/.git" ] || { echo "  $state: the submodule is not checked out"; fails=$((fails+1)); }
  same_ "$state: clean status" "" "$(git_ -C "$base/work/sub-$state" status --porcelain)"
done
held_before="$(held_count)"; run "$base/work/sub-pushed" >/dev/null; same_ "a pushed submodule holds nothing" "$held_before" "$(held_count)"
[ ! -e "$base/work/sub-pushed" ] || { echo "  a clone with a pushed submodule is still there"; fails=$((fails+1)); }
run "$base/work/sub-lone" >/dev/null; keeps "a submodule with an unpushed branch" "$base/work/sub-lone"
# A clone with everything pushed still goes without a hold.
held_before="$(held_count)"; git_ clone -q "$base/work/seed" "$base/work/pushed"; run "$base/work/pushed" >/dev/null; same_ "a pushed clone holds nothing" "$held_before" "$(held_count)"
[ ! -e "$base/work/pushed" ] || { echo "  a pushed clone is still there"; fails=$((fails+1)); }
# A scratchpad that is a repository itself is held whole, and an empty scratchpad stays.
pad="$base/claude-pad/p/s/scratchpad"; mkdir -p "$(dirname "$pad")"; git_ clone -q "$base/work/seed" "$pad"; echo u >"$pad/u"; echo i >"$pad/i"; git_ -C "$pad" add i
out="$(run --dry-run "$pad")"; [ -f "$pad/u" ] || { echo "  a dry run emptied a scratchpad"; fails=$((fails+1)); }
out="$(run "$pad")"; rc=$?; check "a scratchpad that is a repository" 0 "$rc"; held_has "its untracked file" "$pad/u" u; held_has "its staged file" "$pad/i" i
[ -d "$pad" ] && [ -z "$(/bin/ls -A "$pad")" ] || { echo "  the scratchpad is not an empty folder"; fails=$((fails+1)); }
# A link named with a slash at its end is still the link: it goes, and what it points to stays.
mkfile "$base/work/lnk-target/f"; ln -s "$base/work/lnk-target" "$base/work/lnk"
out="$(run "$base/work/lnk/")"; rc=$?; check "a link with a slash" 0 "$rc"
[ ! -L "$base/work/lnk" ] && [ -f "$base/work/lnk-target/f" ] || { echo "  a link with a slash took its target"; fails=$((fails+1)); }
mkdir -p "$base/work/own2"; git_ -C "$base/work/own2" init -q; echo a >"$base/work/own2/a"
out="$(run --dry-run "$base/work/own2")"; rc=$?; check "dry run on a scratch repository with uncommitted files" 0 "$rc"
contains "dry run line" "would remove $base/work/own2" "$out"; [ -f "$base/work/own2/a" ] || { echo "  the dry run removed a scratch repository"; fails=$((fails+1)); }
out="$(run "$base/work/own2")"; rc=$?; check "scratch repository with uncommitted files" 0 "$rc"
same_ "scratch repository with uncommitted files: the line" "removed $base/work/own2" "$out"
[ ! -e "$base/work/own2" ] || { echo "  a scratch repository with uncommitted files is still there"; fails=$((fails+1)); }
held_has "uncommitted file of a scratch repository" "$base/work/own2/a" a
mkdir -p "$base/work/own3"; git_ -C "$base/work/own3" init -q; echo a >"$base/work/own3/a"; git_ -C "$base/work/own3" add a; git_ -C "$base/work/own3" commit -q -m "chore: first"
git_ -C "$base/work/own3" init -q --bare "$base/work/own3-remote.git"; git_ -C "$base/work/own3" remote add origin "$base/work/own3-remote.git"
out="$(run "$base/work/own3")"; rc=$?; check "scratch repository with commits no remote has" 0 "$rc"
same_ "unpushed commits: the line" "removed $base/work/own3" "$out"
[ ! -e "$base/work/own3" ] || { echo "  a scratch repository with unpushed commits is still there"; fails=$((fails+1)); }
own3held="$(held_find "$base/work/own3")" && [ "$(git_ -C "$own3held" log --format=%s -n 1 2>/dev/null)" = "chore: first" ] || { echo "  the unpushed commit is not in the held copy"; fails=$((fails+1)); }
# Work that `git status` in its plain form does not show, or git cannot read, is held too.
git_ clone -q "$main" "$base/work/stashed"; echo s >>"$base/work/stashed/a"; git_ -C "$base/work/stashed" stash -q
git_ init -q "$base/work/quiet"; echo q >"$base/work/quiet/q"; git_ -C "$base/work/quiet" config status.showUntrackedFiles no
git_ init -q "$base/work/broken"; echo b >"$base/work/broken/b"; rm "$base/work/broken/.git/HEAD"
git_ init -q "$base/work/tmain"; git_ -C "$base/work/tmain" commit -q --allow-empty -m "chore: first"; git_ -C "$base/work/tmain" worktree add -q "$base/work/twt"; echo t >"$base/work/twt/t"
out="$(run "$base/work/stashed" "$base/work/quiet" "$base/work/broken" "$base/work/twt")"; rc=$?; check "work git status does not show" 0 "$rc"
held_find "$base/work/stashed" >/dev/null || { echo "  a repository with a stash was deleted"; fails=$((fails+1)); }
held_has "hidden untracked file" "$base/work/quiet/q" q; held_has "a repository git cannot read" "$base/work/broken/b" b
held_has "a dirty worktree of a scratch repository" "$base/work/twt/t" t
# A name with spaces is held and restorable.
mkdir -p "$base/work/own sp"; git_ -C "$base/work/own sp" init -q; echo s >"$base/work/own sp/s file"
out="$(run "$base/work/own sp")"; rc=$?; check "scratch repository with spaces" 0 "$rc"; held_has "spaced path held" "$base/work/own sp/s file" s
spid="$(held_ids | while IFS= read -r i; do [ "$(cat "$AGENT_KIT_HELD/$i/from")" = "$base/work/own sp" ] && echo "$i"; done)"
"$src/kit/bin/stages/held" restore "$spid" >/dev/null 2>&1; [ -f "$base/work/own sp/s file" ] || { echo "  the held repository with spaces did not come back"; fails=$((fails+1)); }

# The system's own temp folder (getconf DARWIN_USER_TEMP_DIR) is a root too, when the system has one.
mkdir -p "$outside/darwin-temp"
mkfile "$outside/darwin-temp/probe/f"
out="$(run "$outside/darwin-temp/probe")"; rc=$?; check "outside, without a getconf answer" "$EXIT_REFUSED" "$rc"
mkdir -p "$base/fakebin"; printf '#!/bin/sh\n[ "$1" = DARWIN_USER_TEMP_DIR ] && { echo "%s/"; exit 0; }\nexit 1\n' "$outside/darwin-temp" >"$base/fakebin/getconf"; chmod +x "$base/fakebin/getconf"
out="$(PATH="$base/fakebin:$PATH" run "$outside/darwin-temp/probe")"; rc=$?; check "a folder in DARWIN_USER_TEMP_DIR" 0 "$rc"
[ ! -e "$outside/darwin-temp/probe" ] || { echo "  a folder in the system temp folder was not removed"; fails=$((fails+1)); }
out="$(PATH="$base/fakebin:$PATH" run "$outside/darwin-temp")"; rc=$?; check "DARWIN_USER_TEMP_DIR itself" "$EXIT_REFUSED" "$rc"

# Exit codes: one refused among removed paths gives 1 and still removes the rest; usage errors give 2.
mkfile "$base/work/mix/f"
out="$(run "$base/work/mix" "$outside")"; rc=$?; check "mixed" "$EXIT_REFUSED" "$rc"; [ ! -e "$base/work/mix" ] || { echo "  the removable path of a mixed call stayed"; fails=$((fails+1)); }
contains "mixed: removed line" "removed $base/work/mix" "$out"; contains "mixed: refused line" "refused $outside:" "$out"
out="$(run)"; rc=$?; check "no arguments" "$EXIT_USAGE" "$rc"
out="$(run --dry-run)"; rc=$?; check "dry run without a path" "$EXIT_USAGE" "$rc"
out="$(run --bogus "$base/work")"; rc=$?; check "unknown option" "$EXIT_USAGE" "$rc"
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/stages/scratch-clean" "$out"

# A link that leads out, among several arguments, and a root as an argument: each is refused and the real file stays.
mkfile "$outside/several/f"; mkfile "$base/work/s1/f"; ln -s "$outside/several" "$base/work/leads-out"
out="$(run "$base/work/s1" "$base/work/leads-out")"; rc=$?; check "a link that leads out among arguments" "$EXIT_REFUSED" "$rc"
contains "the link is refused" "refused $base/work/leads-out:" "$out"
[ -f "$outside/several/f" ] && [ -L "$base/work/leads-out" ] || { echo "  the link or its real target went"; fails=$((fails+1)); }
mkfile "$base/work/s2/f"
out="$(run "$base/work/s2" "$base")"; rc=$?; check "a temp root among arguments" "$EXIT_REFUSED" "$rc"
contains "the root is refused" "refused $base:" "$out"; [ -d "$base/work" ] || { echo "  the root was emptied"; fails=$((fails+1)); }

# A TMPDIR at the home folder, above it or at / is no root, so nothing under the home folder becomes a temp file.
fake_home="$outside/fake-home"; mkfile "$fake_home/project/f"
for bad in "$fake_home" "$outside" /; do
  out="$(HOME="$fake_home" TMPDIR="$bad" "$sc" "$fake_home/project" 2>&1)"; rc=$?; check "TMPDIR=$bad" "$EXIT_REFUSED" "$rc"
  contains "TMPDIR=$bad refused" "refused $fake_home/project:" "$out"
  [ -f "$fake_home/project/f" ] || { echo "  TMPDIR=$bad let a file under the home folder go"; fails=$((fails+1)); mkfile "$fake_home/project/f"; }
  HOME="$fake_home" TMPDIR="$bad" "$sc" --in-temp "$fake_home/project" >/dev/null 2>&1; check "--in-temp, TMPDIR=$bad" "$EXIT_REFUSED" "$?"
done
# Outside the system's temp folders a TMPDIR counts only when it is named like one, so a TMPDIR set at a project does not
# open it. The account's own home folder counts too, whatever HOME says.
mkfile "$fake_home/project/src/f"
for bad in "$fake_home/project" "$fake_home/project/src/.."; do
  out="$(HOME="$fake_home" TMPDIR="$bad" "$sc" "$fake_home/project/src" 2>&1)"; rc=$?; check "TMPDIR at a project" "$EXIT_REFUSED" "$rc"
  [ -f "$fake_home/project/src/f" ] || { echo "  TMPDIR at a project let its files go"; fails=$((fails+1)); mkfile "$fake_home/project/src/f"; }
done
real_home="$(perl -MUser::pwent -e 'print getpwuid($<)->dir')"
out="$(HOME=/nonexistent TMPDIR="$real_home" "$sc" --dry-run "$src" 2>&1)"; rc=$?; check "TMPDIR at the account's home, HOME faked" "$EXIT_REFUSED" "$rc"
mkfile "$fake_home/temp-monitor/src/f"
out="$(HOME="$fake_home" TMPDIR="$fake_home/temp-monitor" "$sc" "$fake_home/temp-monitor/src" 2>&1)"; rc=$?; check "TMPDIR at a project named temp-monitor" "$EXIT_REFUSED" "$rc"
for good in tmp .tmp Temp; do
  mkfile "$fake_home/$good/a/f"
  out="$(HOME="$fake_home" TMPDIR="$fake_home/$good" "$sc" "$fake_home/$good/a" 2>&1)"; rc=$?; check "TMPDIR named $good" 0 "$rc"
done
# A home folder that is a temp root or above it, inside a system root, keeps its root.
mkfile "$base/child2/f"
out="$(HOME="$base" "$sc" "$base/child2" 2>&1)"; rc=$?; check "TMPDIR=HOME under a system root" 0 "$rc"

# --in-temp: says by its exit code whether every PATH lies where scratch-clean may remove things. It prints nothing and removes nothing.
in_temp() {   # in_temp LABEL WANT PATH...
  local label="$1" want="$2" got rc; shift "$IN_TEMP_LABEL_ARGS"
  got="$("$sc" --in-temp "$@" 2>&1)"; rc=$?; check "--in-temp $label" "$want" "$rc"
  if [ "$want" = 0 ] && [ -n "$got" ]; then echo "  --in-temp $label printed: $got"; fails=$((fails+1)); fi
}
mkfile "$base/it/dir/f"; mkfile "$outside/it/f"
ln -s "$outside/it" "$base/it/out-link"; ln -s "$base/it/dir" "$base/it/in-link"; ln -s "$base/it/nowhere" "$base/it/dangling"
in_temp "an existing folder" 0 "$base/it/dir"
[ -f "$base/it/dir/f" ] || { echo "  --in-temp removed something"; fails=$((fails+1)); }
in_temp "a missing path" 0 "$base/it/no/such/folder"
in_temp "a missing child of /tmp" 0 "$ROOT_CHILD_PREFIX$$-none"
in_temp "a link to a temp folder" 0 "$base/it/in-link"
in_temp "a folder with uncommitted files (no git scan)" 0 "$base/it"
in_temp "a root" "$EXIT_REFUSED" "$base"
in_temp "a root with a slash" "$EXIT_REFUSED" "$base/"
in_temp "a root as root/." "$EXIT_REFUSED" "$base/."
in_temp "/" "$EXIT_REFUSED" /
in_temp "outside" "$EXIT_REFUSED" "$outside/it"
in_temp "missing outside" "$EXIT_REFUSED" "$outside/it/none"
in_temp "a link that leads out" "$EXIT_REFUSED" "$base/it/out-link"
in_temp "below a link that leads out" "$EXIT_REFUSED" "$base/it/out-link/none"
in_temp "a dangling link" "$EXIT_REFUSED" "$base/it/dangling"
in_temp "below a dangling link" "$EXIT_REFUSED" "$base/it/dangling/x"
in_temp "a relative path" "$EXIT_REFUSED" it/dir
in_temp ".. in the missing rest" "$EXIT_REFUSED" "$base/it/none/../dir"
in_temp "one bad path of two" "$EXIT_REFUSED" "$base/it/dir" "$outside/it"
in_temp "a session's tasks folder" "$EXIT_REFUSED" "$base/claude-9/p/s/tasks"
mkdir -p "$base/held-here"
AGENT_KIT_HELD="$base/held-here" "$sc" --in-temp "$base/held-here" >/dev/null 2>&1; check "--in-temp the holding folder" "$EXIT_REFUSED" "$?"
in_temp "no path" "$EXIT_USAGE"
in_temp "an option" "$EXIT_USAGE" --dry-run "$base/it"

# The files around the tool: auto mode allows it (after the defaults and the earlier entry), the global rules and the README name it.
am="$src/kit/settings/claude/automode.json"
[ "$(jq -r '.autoMode.allow[0]' "$am")" = '$defaults' ] || { echo "  automode.json: \$defaults is not first"; fails=$((fails+1)); }
[ "$(jq -r '.autoMode.allow | length' "$am")" -ge "$MIN_ALLOW_ENTRIES" ] && jq -e '.autoMode.allow[-1] | test("kit-bin/stages/scratch-clean")' "$am" >/dev/null \
  || { echo "  automode.json: the last allow entry does not name kit-bin/stages/scratch-clean"; fails=$((fails+1)); }
jq -e '.autoMode.allow[1] | test("git commit --amend")' "$am" >/dev/null || { echo "  automode.json: the earlier entry is not kept in second place"; fails=$((fails+1)); }
grep -qF 'kit-bin/stages/scratch-clean' "$src/kit/rules/AGENTS.global.md" || { echo "  AGENTS.global.md: the cleanup rule does not name kit-bin/stages/scratch-clean"; fails=$((fails+1)); }
jq -e '.autoMode.allow[-1] | test("held")' "$am" >/dev/null || { echo "  automode.json: the scratch-clean entry does not say that work is held"; fails=$((fails+1)); }
[ -n "$(sed '/^set /q' "$src/kit/bin/stages/scratch-clean" | grep -F 'held')" ] || { echo "  scratch-clean: the header does not mention the holding folder"; fails=$((fails+1)); }
grep -qF 'scratch-clean' "$src/kit/README.md" || { echo "  kit/README.md: no scratch-clean line"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "scratch-clean: all tests pass"
exit "$fails"
