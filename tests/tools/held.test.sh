#!/usr/bin/env bash
# kit/bin/stages/held: the holding folder. `put PATH...` moves each PATH in as its own entry `<epoch>-<pid>-<n>-<basename>/`
# (the thing under its own name, and a file `from` with the original absolute path) and prints the entry id; `list` prints
# `id TAB age in days TAB original path`; `restore ID` moves it back and refuses when the original path exists; `purge`
# removes entries older than 3 days by the epoch in the name, touches nothing named another way, never follows a link and
# prints nothing; `put` purges first; a failed move leaves the original and exits 1. `put --keep DAYS PATH...` writes the days
# into each entry and `purge` obeys them (files held from a worktree stay 30 days); an entry whose days cannot be read stays.
# Every fixture lives in a made-up
# folder; HOME and AGENT_KIT_HELD point there, so the owner's holding folder is never reached.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_FAILED=1
readonly DAY_SECONDS=86400
readonly HOUR_SECONDS=3600
readonly MINUTE_SECONDS=60
readonly AGE_NEW_DAYS=0
readonly AGE_TWO_DAYS=2
readonly PURGE_DAYS=3
readonly OLD_DAYS=4
readonly KEEP_WORKTREE_DAYS=30
readonly EXIT_USAGE=2
readonly KEEP_SHORT_DAYS=5
readonly DAYS_BEFORE_WORKTREE_LIMIT=29
readonly DAYS_PAST_WORKTREE_LIMIT=31
readonly DAYS_AGES_AGO=100
readonly SHORT_BEFORE=4
readonly SHORT_PAST=6
readonly MODE_HELD=700
readonly UMASK_DEFAULT=022
readonly WANT_TWO=2
readonly ID_PATTERN='^[0-9]+-[0-9]+-[0-9]+-.+$'
readonly TAB=$'\t'
readonly MAC_BASH_MAJOR=3
hd="$src/kit/bin/stages/held"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export AGENT_KIT_HELD="$tmp/held"
source "$src/tests/lib/held-lib.sh"
if [ -x /bin/bash ] && /bin/bash -c "[ \"\${BASH_VERSINFO[0]}\" = $MAC_BASH_MAJOR ]"; then
  mkdir -p "$tmp/bash3"; ln -s /bin/bash "$tmp/bash3/bash"; export PATH="$tmp/bash3:$PATH"
fi
same() { [ "$2" = "$3" ] || { echo "  $1: want [$2], got [$3]"; fails=$((fails+1)); }; }
exists() { [ -e "$2" ] || [ -L "$2" ] || { echo "  $1: $2 is gone"; fails=$((fails+1)); }; }
absent() { { [ ! -e "$2" ] && [ ! -L "$2" ]; } || { echo "  $1: $2 is still there"; fails=$((fails+1)); }; }
mkfile() { mkdir -p "$(dirname "$1")"; printf '%s\n' "${2:-x}" >"$1"; }
modeof() { stat -c %a "$1" 2>/dev/null || stat -f %Lp "$1"; }
run() { "$hd" "$@"; }
# oldname ID DAYS EXTRA_SECONDS: the entry ID renamed so that its epoch lies DAYS days and EXTRA seconds in the past; prints the new id.
oldname() {
  local id="$1" new
  new="$(( $(date +%s) - $2 * DAY_SECONDS - $3 ))-${id#*-}"
  mv "$AGENT_KIT_HELD/$id" "$AGENT_KIT_HELD/$new"; echo "$new"
}

[ -x "$hd" ] || { echo "  $hd is not an executable file"; exit 1; }

# --- put: one entry for each path --------------------------------------------------------------------------------------------------
umask "$UMASK_DEFAULT"
mkfile "$tmp/work/a.txt" alpha
out="$(run put "$tmp/work/a.txt")"; rc=$?; check "put a file" 0 "$rc"
id1="$out"
[ "$(grep -c . <<<"$out")" = 1 ] && grep -Eq "$ID_PATTERN" <<<"$id1" || { echo "  put: want one entry id, got [$out]"; fails=$((fails+1)); }
case "$id1" in *-a.txt) ;; *) echo "  put: the id [$id1] does not end with the basename"; fails=$((fails+1)) ;; esac
absent "put moved the file away" "$tmp/work/a.txt"
same "the entry holds the file under its own name" alpha "$(cat "$AGENT_KIT_HELD/$id1/a.txt" 2>/dev/null)"
same "from holds the original absolute path" "$tmp/work/a.txt" "$(cat "$AGENT_KIT_HELD/$id1/from" 2>/dev/null)"
same "the folder is mode 700" "$MODE_HELD" "$(modeof "$AGENT_KIT_HELD")"
same "the id starts with the time of the move" 1 "$(( $(date +%s) - ${id1%%-*} <= MINUTE_SECONDS ))"

# A folder, with a link inside it that leads out: the folder moves as it is, the link is not followed.
mkfile "$tmp/work/tree/deep/f" tree-file; mkfile "$tmp/outside/precious" keep; ln -s "$tmp/outside" "$tmp/work/tree/deep/out-link"
out="$(run put "$tmp/work/tree")"; rc=$?; check "put a folder" 0 "$rc"
same "the folder arrived whole" tree-file "$(cat "$AGENT_KIT_HELD/$out/tree/deep/f" 2>/dev/null)"
[ -L "$AGENT_KIT_HELD/$out/tree/deep/out-link" ] || { echo "  the link inside the folder was not kept as a link"; fails=$((fails+1)); }
exists "the link's target is untouched" "$tmp/outside/precious"
# A link as PATH: the link moves, not what it points to.
ln -s "$tmp/outside" "$tmp/work/lnk"
out="$(run put "$tmp/work/lnk")"; rc=$?; check "put a link" 0 "$rc"
absent "the link is gone from its place" "$tmp/work/lnk"; exists "its target stays" "$tmp/outside/precious"
[ -L "$AGENT_KIT_HELD/$out/lnk" ] || { echo "  the link was not held as a link"; fails=$((fails+1)); }

# Several paths in one call: one id each, even for two paths with the same basename.
mkfile "$tmp/work/p1/same" one; mkfile "$tmp/work/p2/same" two
out="$(run put "$tmp/work/p1/same" "$tmp/work/p2/same")"; rc=$?; check "put two paths" 0 "$rc"
same "two ids, one for each path" "$WANT_TWO" "$(grep -c . <<<"$out")"
same "the ids differ" "$WANT_TWO" "$(sort -u <<<"$out" | grep -c .)"
first="$(sed -n 1p <<<"$out")"; second="$(sed -n 2p <<<"$out")"
same "the first entry holds the first path" "$tmp/work/p1/same" "$(cat "$AGENT_KIT_HELD/$first/from")"
same "the second entry holds the second path" "$tmp/work/p2/same" "$(cat "$AGENT_KIT_HELD/$second/from")"
same "the first content" one "$(cat "$AGENT_KIT_HELD/$first/same")"; same "the second content" two "$(cat "$AGENT_KIT_HELD/$second/same")"

# A path with spaces, given as a relative path from another folder.
mkfile "$tmp/work/with space/file x.txt" spaced
out="$( cd "$tmp/work/with space" && run put "file x.txt" )"; rc=$?; check "put a relative path with spaces" 0 "$rc"
same "from is absolute" "$tmp/work/with space/file x.txt" "$(cat "$AGENT_KIT_HELD/$out/from")"
same "the file kept its name" spaced "$(cat "$AGENT_KIT_HELD/$out/file x.txt")"
space_id="$out"

# --- list ------------------------------------------------------------------------------------------------------------------------------
out="$(run list)"; rc=$?; check "list" 0 "$rc"
line="$(grep -F "$space_id" <<<"$out")"
same "a line is id, age in days, original path, tab separated" "$space_id${TAB}$AGE_NEW_DAYS${TAB}$tmp/work/with space/file x.txt" "$line"
same "every entry has a line" "$(held_count)" "$(grep -c . <<<"$out")"
# An entry made two days ago shows its age.
mkfile "$tmp/work/aged" aged
aged="$(run put "$tmp/work/aged")"; aged="$(oldname "$aged" "$AGE_TWO_DAYS" "$HOUR_SECONDS")"
same "age in days" "$aged${TAB}$AGE_TWO_DAYS${TAB}$tmp/work/aged" "$(run list | grep -F "$aged")"
run purge >/dev/null; exists "two days old is not purged" "$AGENT_KIT_HELD/$aged"

# --- restore ---------------------------------------------------------------------------------------------------------------------
out="$(run restore "$aged")"; rc=$?; check "restore" 0 "$rc"
same "the file is back" aged "$(cat "$tmp/work/aged" 2>/dev/null)"; absent "the entry is gone" "$AGENT_KIT_HELD/$aged"
# The original path exists again: refused, nothing overwritten, the entry stays.
mkfile "$tmp/work/clash" original
clash="$(run put "$tmp/work/clash")"; mkfile "$tmp/work/clash" newer
out="$(run restore "$clash" 2>&1)"; rc=$?
[ "$rc" != 0 ] || { echo "  restore onto an existing path: exit 0"; fails=$((fails+1)); }
same "restore did not overwrite" newer "$(cat "$tmp/work/clash")"; exists "the entry stays after a refusal" "$AGENT_KIT_HELD/$clash/clash"
rm -f "$tmp/work/clash"
out="$(run restore "$clash")"; rc=$?; check "restore once the path is free" 0 "$rc"; same "restored content" original "$(cat "$tmp/work/clash")"
out="$(run restore no-such-entry 2>&1)"; rc=$?; [ "$rc" != 0 ] || { echo "  restore of an unknown id: exit 0"; fails=$((fails+1)); }
# A folder with spaces comes back whole.
mkfile "$tmp/work/dir sp/in side/f" nested
rid="$(run put "$tmp/work/dir sp")"; out="$(run restore "$rid")"; rc=$?; check "restore a folder with spaces" 0 "$rc"
same "nested file is back" nested "$(cat "$tmp/work/dir sp/in side/f" 2>/dev/null)"

# --- purge: older than 3 days by the epoch in the name -------------------------------------------------------------------------------
rm -rf "$AGENT_KIT_HELD"; mkdir -m "$MODE_HELD" "$AGENT_KIT_HELD"
mkfile "$tmp/work/o1" old1; mkfile "$tmp/work/o2" young; mkfile "$tmp/work/o3" edge-old; mkfile "$tmp/work/o4" edge-young
old="$(oldname "$(run put "$tmp/work/o1")" "$OLD_DAYS" 0)"
young="$(oldname "$(run put "$tmp/work/o2")" "$AGE_TWO_DAYS" 0)"
edge_old="$(oldname "$(run put "$tmp/work/o3")" "$PURGE_DAYS" "$MINUTE_SECONDS")"
edge_young="$(oldname "$(run put "$tmp/work/o4")" "$PURGE_DAYS" -"$MINUTE_SECONDS")"
# Things that are no entries: names of another form stay, however old they look.
mkfile "$AGENT_KIT_HELD/notes.txt" mine
mkfile "$AGENT_KIT_HELD/100-x/f" odd1; mkfile "$AGENT_KIT_HELD/100-1-x/f" odd2; mkfile "$AGENT_KIT_HELD/abc-1-2-x/f" odd3; mkfile "$AGENT_KIT_HELD/100-1-2-/f" odd4
# A link in an old entry that leads out, and an old link named like an entry: neither target is followed.
mkfile "$tmp/outside/target-a" ta; mkfile "$tmp/outside2/target-b" tb
mkdir -p "$AGENT_KIT_HELD/100-1-1-withlink"; ln -s "$tmp/outside" "$AGENT_KIT_HELD/100-1-1-withlink/lnk"
echo "$tmp/work/withlink" >"$AGENT_KIT_HELD/100-1-1-withlink/from"
ln -s "$tmp/outside2" "$AGENT_KIT_HELD/100-1-2-linked"
out="$(run purge 2>&1)"; rc=$?; check "purge" 0 "$rc"; same "purge prints nothing" "" "$out"
absent "an entry of 4 days is purged" "$AGENT_KIT_HELD/$old"
absent "an entry just over 3 days is purged" "$AGENT_KIT_HELD/$edge_old"
exists "an entry of 2 days stays" "$AGENT_KIT_HELD/$young"; exists "an entry just under 3 days stays" "$AGENT_KIT_HELD/$edge_young"
for odd in notes.txt 100-x/f 100-1-x/f abc-1-2-x/f 100-1-2-/f; do exists "a name of another form stays: $odd" "$AGENT_KIT_HELD/$odd"; done
exists "a link's target is not followed (in an entry)" "$tmp/outside/precious"; exists "and not followed (an entry that is a link)" "$tmp/outside2/target-b"
exists "the first target" "$tmp/outside/target-a"
# The old entry with the link inside goes, the link as a link: its target keeps everything.
absent "an old entry holding a link is purged" "$AGENT_KIT_HELD/100-1-1-withlink"
# AGENT_KIT_HELD set to a folder in use: the owner's own folder that only looks like an entry stays.
mkfile "$tmp/docs/2024-12-25-photos/p.jpg" photo; mkfile "$tmp/docs/100-1-1-mail/from" someone
AGENT_KIT_HELD="$tmp/docs" run purge
exists "a dated folder of the owner's is no entry" "$tmp/docs/2024-12-25-photos/p.jpg"; exists "nor is a folder with a file named from" "$tmp/docs/100-1-1-mail/from"
( cd "$tmp" && AGENT_KIT_HELD=rel run put "$tmp/docs" >/dev/null 2>&1 ); check "a relative AGENT_KIT_HELD" "$EXIT_USAGE" "$?"; exists "and nothing moved" "$tmp/docs"
# A read-only folder in an old entry does not keep it, and purge stays silent.
mkfile "$tmp/work/ro/deep/f" ro; chmod a-w "$tmp/work/ro/deep"; roid="$(oldname "$(run put "$tmp/work/ro")" "$OLD_DAYS" 0)"
out="$(run purge 2>&1)"; same "purge of a read-only folder prints nothing" "" "$out"; absent "and removes it" "$AGENT_KIT_HELD/$roid"
# A thing named like a file of the entry keeps its content and its way back.
for clash in from From .keep-days; do
  mkfile "$tmp/work/clashes/$clash" "mine $clash"; cid="$(run put --keep "$KEEP_SHORT_DAYS" "$tmp/work/clashes/$clash")"
  absent "clash $clash: moved" "$tmp/work/clashes/$clash"; run restore "$cid"
  same "clash $clash: restored" "mine $clash" "$(cat "$tmp/work/clashes/$clash" 2>/dev/null)"; rm -f "$tmp/work/clashes/$clash"
done
# A name that ends in a line break never moves its neighbour.
mkfile "$tmp/work/nl/a" plain; printf odd >"$tmp/work/nl/a"$'\n'
run put "$tmp/work/nl/a"$'\n' >/dev/null 2>&1; same "a line break at the end of a name: the neighbour stays" plain "$(cat "$tmp/work/nl/a" 2>/dev/null)"
out="$(AGENT_KIT_HELD="$tmp/no-such-held" run purge 2>&1)"; rc=$?; check "purge without a holding folder" 0 "$rc"; same "and prints nothing" "" "$out"

# --- put purges first ----------------------------------------------------------------------------------------------------------------------
mkfile "$tmp/work/pp1" soon-old; mkfile "$tmp/work/pp2" fresh
stale="$(oldname "$(run put "$tmp/work/pp1")" "$OLD_DAYS" 0)"
out="$(run put "$tmp/work/pp2")"; rc=$?; check "put after an old entry" 0 "$rc"
absent "put purged the old entry first" "$AGENT_KIT_HELD/$stale"; exists "and held the new one" "$AGENT_KIT_HELD/$out/pp2"
same "put prints only the new id" 1 "$(grep -c . <<<"$out")"

# --- a failed move leaves the original and exits 1 ------------------------------------------------------------------------------------------
mkfile "$tmp/work/stay" stays; : >"$tmp/blocker"
out="$(AGENT_KIT_HELD="$tmp/blocker/held" run put "$tmp/work/stay" 2>/dev/null)"; rc=$?
check "the holding folder cannot be made" "$EXIT_FAILED" "$rc"; same "no id is printed" "" "$out"; same "the original stays" stays "$(cat "$tmp/work/stay" 2>/dev/null)"
out="$(run put "$tmp/work/does-not-exist" 2>/dev/null)"; rc=$?; check "a path that does not exist" "$EXIT_FAILED" "$rc"; same "no id for it" "" "$out"


# --- A10: put --keep DAYS: the days are written into the entry and purge obeys them -------------------------------------------------------
rm -rf "$AGENT_KIT_HELD"; mkdir -m "$MODE_HELD" "$AGENT_KIT_HELD"
mkfile "$tmp/work/k/data" kept30; mkfile "$tmp/work/k2/data" kept30b; mkfile "$tmp/work/k3/data" kept5; mkfile "$tmp/work/k4/data" plain3
out="$(run put --keep "$KEEP_WORKTREE_DAYS" "$tmp/work/k/data")"; rc=$?; check "put --keep 30" 0 "$rc"
kid="$out"
[ "$(grep -c . <<<"$out")" = 1 ] && grep -Eq "$ID_PATTERN" <<<"$kid" || { echo "  put --keep: want one entry id, got [$out]"; fails=$((fails+1)); }
case "$kid" in *-data) ;; *) echo "  put --keep: the id [$kid] does not end with the basename"; fails=$((fails+1)) ;; esac
absent "put --keep moved the file away" "$tmp/work/k/data"
same "put --keep: the entry holds the file under its own name" kept30 "$(cat "$AGENT_KIT_HELD/$kid/data" 2>/dev/null)"
same "put --keep: from is the original path" "$tmp/work/k/data" "$(cat "$AGENT_KIT_HELD/$kid/from" 2>/dev/null)"
same "put --keep: list still shows id, age, path" "$kid${TAB}$AGE_NEW_DAYS${TAB}$tmp/work/k/data" "$(run list | grep -F "$kid")"
# Two paths in one call get the same days.
mkfile "$tmp/work/ka/one" a; mkfile "$tmp/work/kb/two" b
out="$(run put --keep "$KEEP_WORKTREE_DAYS" "$tmp/work/ka/one" "$tmp/work/kb/two")"; rc=$?; check "put --keep with two paths" 0 "$rc"
same "put --keep: two ids" "$WANT_TWO" "$(grep -c . <<<"$out")"
pair1="$(sed -n 1p <<<"$out")"; pair2="$(sed -n 2p <<<"$out")"
old30="$(oldname "$kid" "$OLD_DAYS" 0)"
pair1="$(oldname "$pair1" "$DAYS_BEFORE_WORKTREE_LIMIT" 0)"; pair2="$(oldname "$pair2" "$DAYS_PAST_WORKTREE_LIMIT" 0)"
# A plain put and a --keep 5 put, for the contrast.
plain="$(oldname "$(run put "$tmp/work/k4/data")" "$OLD_DAYS" 0)"
short_young="$(oldname "$(run put --keep "$KEEP_SHORT_DAYS" "$tmp/work/k3/data")" "$SHORT_BEFORE" 0)"
mkfile "$tmp/work/k5/data" five-old; short_old="$(oldname "$(run put --keep "$KEEP_SHORT_DAYS" "$tmp/work/k5/data")" "$SHORT_PAST" 0)"
out="$(run purge 2>&1)"; rc=$?; check "purge with --keep entries" 0 "$rc"; same "purge prints nothing" "" "$out"
exists "a --keep 30 entry of 4 days stays" "$AGENT_KIT_HELD/$old30"
exists "a --keep 30 entry of 29 days stays" "$AGENT_KIT_HELD/$pair1"
absent "a --keep 30 entry of 31 days is purged" "$AGENT_KIT_HELD/$pair2"
absent "a plain entry of 4 days is still purged (3 days)" "$AGENT_KIT_HELD/$plain"
exists "a --keep 5 entry of 4 days stays" "$AGENT_KIT_HELD/$short_young"
absent "a --keep 5 entry of 6 days is purged" "$AGENT_KIT_HELD/$short_old"
# put purges first with the same rule: an old --keep entry survives it, a plain one does not.
mkfile "$tmp/work/pp3" fresh3
out="$(run put "$tmp/work/pp3")"; rc=$?; check "put after --keep entries" 0 "$rc"
exists "put's own purge keeps a --keep 30 entry of 4 days" "$AGENT_KIT_HELD/$old30"
# restore of a --keep entry puts the thing back and removes the entry.
out="$(run restore "$old30")"; rc=$?; check "restore of a --keep entry" 0 "$rc"
same "restore: the file is back" kept30 "$(cat "$tmp/work/k/data" 2>/dev/null)"; absent "restore: the entry is gone" "$AGENT_KIT_HELD/$old30"
# A days count that is no number: nothing moves, a usage error.
mkfile "$tmp/work/bad/data" stay
out="$(run put --keep abc "$tmp/work/bad/data" 2>&1)"; rc=$?; [ "$rc" != 0 ] || { echo "  put --keep abc: exit 0"; fails=$((fails+1)); }
same "put --keep abc: the file stays" stay "$(cat "$tmp/work/bad/data" 2>/dev/null)"

# An entry whose days cannot be read stays, however old it is. The days sit somewhere in the entry beside the held thing and `from`;
# every file the entry has besides the thing is overwritten with garbage (purge reads the epoch in the name and the days only).
n=0
for garbage in abc "" "3x"; do
  n=$((n + 1)); mkfile "$tmp/work/g$n/data" "g$n"
  gid="$(run put --keep "$KEEP_WORKTREE_DAYS" "$tmp/work/g$n/data")"; touched=0
  for f in "$AGENT_KIT_HELD/$gid"/* "$AGENT_KIT_HELD/$gid"/.[!.]*; do
    [ -f "$f" ] && [ "$(basename "$f")" != data ] || continue
    printf '%s' "$garbage" >"$f"; touched=$((touched + 1))
  done
  [ "$touched" -ge 1 ] || { echo "  unreadable days [$garbage]: the entry has no file besides the thing (the days must be written into it)"; fails=$((fails+1)); }
  gid="$(oldname "$gid" "$DAYS_AGES_AGO" 0)"
  run purge >/dev/null 2>&1
  exists "an entry with unreadable days [$garbage] stays at $DAYS_AGES_AGO days" "$AGENT_KIT_HELD/$gid/data"
done
# A bare --keep with no days is a usage error too.
out="$(run put --keep 2>&1)"; rc=$?; [ "$rc" != 0 ] || { echo "  put --keep with nothing: exit 0"; fails=$((fails+1)); }

# --- R4: put --as ORIGINAL PATH: the entry is the one of ORIGINAL, whatever PATH is called ------------------------------------------------
rm -rf "$AGENT_KIT_HELD"; mkdir -m "$MODE_HELD" "$AGENT_KIT_HELD"
as="$tmp/work/as"
mkfile "$as/.7-x.going/brief.md" brief; mkfile "$as/7-x/item.md" kept
out="$(run put --as "$as/7-x" "$as/.7-x.going" 2>&1)"; rc=$?; check "put --as, ORIGINAL exists" 0 "$rc"
aid="$out"
[ "$(grep -c . <<<"$out")" = 1 ] && grep -Eq "$ID_PATTERN" <<<"$aid" || { echo "  put --as: want one entry id, got [$out]"; fails=$((fails+1)); }
case "$aid" in *-7-x) ;; *) echo "  put --as: the id [$aid] does not end with ORIGINAL's name"; fails=$((fails+1)) ;; esac
absent "put --as moved PATH" "$as/.7-x.going"
same "put --as left ORIGINAL alone" kept "$(cat "$as/7-x/item.md" 2>/dev/null)"
same "put --as: from is ORIGINAL" "$as/7-x" "$(cat "$AGENT_KIT_HELD/$aid/from" 2>/dev/null)"
same "put --as: the thing lies under ORIGINAL's name" brief "$(cat "$AGENT_KIT_HELD/$aid/7-x/brief.md" 2>/dev/null)"
same "put --as: list shows ORIGINAL" "$aid${TAB}$AGE_NEW_DAYS${TAB}$as/7-x" "$(run list | grep -F "$aid")"
rm -rf "$as/7-x"
out="$(run restore "$aid" 2>&1)"; rc=$?; check "restore of a put --as entry" 0 "$rc"
same "restore brings it to ORIGINAL" brief "$(cat "$as/7-x/brief.md" 2>/dev/null)"; absent "and not back to PATH" "$as/.7-x.going"
# With --keep DAYS.
mkfile "$as/.8-y.going/f" kept-long
out="$(run put --keep "$KEEP_WORKTREE_DAYS" --as "$as/8-y" "$as/.8-y.going" 2>&1)"; rc=$?; check "put --keep DAYS --as" 0 "$rc"
kas="$(oldname "$(tail -n 1 <<<"$out")" "$OLD_DAYS" 0)"
run purge >/dev/null 2>&1; exists "put --keep --as: the days are obeyed" "$AGENT_KIT_HELD/$kas/8-y/f"
same "put --keep --as: from is ORIGINAL" "$as/8-y" "$(cat "$AGENT_KIT_HELD/$kas/from" 2>/dev/null)"
# ORIGINAL must be absolute, and there is one PATH only: otherwise nothing moves.
count="$(held_count)"
mkfile "$as/rel-src" stays
out="$( cd "$as" && run put --as rel/name "$as/rel-src" 2>&1 )"; rc=$?
[ "$rc" != 0 ] || { echo "  put --as with a relative ORIGINAL: exit 0"; fails=$((fails+1)); }
same "relative ORIGINAL: PATH stays" stays "$(cat "$as/rel-src" 2>/dev/null)"
mkfile "$as/two-a" a; mkfile "$as/two-b" b
out="$(run put --as "$as/target" "$as/two-a" "$as/two-b" 2>&1)"; rc=$?
[ "$rc" != 0 ] || { echo "  put --as with two PATHs: exit 0"; fails=$((fails+1)); }
same "two PATHs: the first stays" a "$(cat "$as/two-a" 2>/dev/null)"; same "two PATHs: the second stays" b "$(cat "$as/two-b" 2>/dev/null)"
out="$(run put --as "$as/target" 2>&1)"; rc=$?; [ "$rc" != 0 ] || { echo "  put --as with no PATH: exit 0"; fails=$((fails+1)); }
same "a refused put --as makes no entry" "$count" "$(held_count)"

# --- the default folder -----------------------------------------------------------------------------------------------------------------------
mkfile "$tmp/work/dflt" d
out="$(env -u AGENT_KIT_HELD HOME="$HOME" "$hd" put "$tmp/work/dflt")"; rc=$?; check "put with the default folder" 0 "$rc"
same "it is ~/.local/state/agent-kit/held" d "$(cat "$HOME/.local/state/agent-kit/held/$out/dflt" 2>/dev/null)"

# --- usage -----------------------------------------------------------------------------------------------------------------------------------
out="$(run 2>&1)"; rc=$?; [ "$rc" != 0 ] || { echo "  no command: exit 0"; fails=$((fails+1)); }
out="$(run bogus 2>&1)"; rc=$?; [ "$rc" != 0 ] || { echo "  unknown command: exit 0"; fails=$((fails+1)); }

[ "$fails" = 0 ] && echo "held: all tests pass"
exit "$fails"
