#!/usr/bin/env bash
# kit/bin/ship/item-size N: one reading of an item's size (item.md `Size:`, then tracker.size, then `Size estimate:`), the
# --route answer of the ship commands and the --estimate write. Exit 0 found or builds, 1 plan first or no handoff folder,
# 2 usage, bad id or not in a project, 3 no size, 4 the session reads an `agent:` size itself. Fixture repo and tracker are
# made up; no network, everything is in a mktemp folder.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_OK=0 EXIT_REFUSED=1 EXIT_USAGE=2 EXIT_NO_SIZE=3 EXIT_AGENT=4
readonly SLOW_SECONDS=30 TIMEOUT_CEILING=25
readonly ITEM=12 OTHER=13 KEYED=ABC-7 NO_FOLDER=99
readonly TAB=$'\t'
readonly AGENT_LINE='agent: ask the tracker about item <N>'
readonly DATE_RE='[0-9]{4}-[0-9]{2}-[0-9]{2}'
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
tool="$src/kit/bin/ship/item-size"

repo="$tmp/repo"; feat="$repo/private/features"
g() { git -C "$repo" "$@"; }
git init -q -b main "$repo"
g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
printf 'private/\n' >"$repo/.gitignore"

# adapter CMD: the project's agent-kit.json with that tracker.size, or without the key when CMD is empty.
adapter() {
  if [ -n "$1" ]; then jq -n --arg c "$1" '{tracker: {size: $c}}' >"$repo/agent-kit.json"; else echo '{}' >"$repo/agent-kit.json"; fi
}
adapter ''; g add -A; g commit -q -m first

# The fake tracker: prints $tmp/sizes/<id>, exit 1 when there is none. Every call is logged.
mkdir -p "$tmp/sizes"
printf '#!/bin/sh\necho "$1" >>"%s/calls"\ncat "%s/sizes/$1" 2>/dev/null || exit 1\n' "$tmp" "$tmp" >"$tmp/size.sh"
readonly FAKE="sh $tmp/size.sh <N>"
tracker_says() { printf '%s\n' "$2" >"$tmp/sizes/$1"; }
tracker_silent() { rm -f "$tmp/sizes/$1"; }

# item ID LINE...: a fresh handoff folder whose item.md holds the lines. ID's older folder is removed first.
item() {
  local id="$1"; shift
  rm -rf "$feat/$id"-*; mkdir -p "$feat/$id-thing"
  printf '%s\n' "$@" >"$feat/$id-thing/item.md"
}
plan() {   # plan ID SPEC-LINE BUILD-ORDER-LINE...: planning-handoff.md of the item
  local id="$1" spec="$2"; shift; shift
  { printf '%s\n\nPlanning branch: feat/%s-thing\n\n## Build order\n\n' "$spec" "$id"; printf '%s\n' "$@"; printf '\n## Notes\n\n- not a slice\n'; } >"$feat/$id-thing/planning-handoff.md"
}

# run ARGS...: stdout in $out, stderr in $err, exit code in $rc. DIR overrides where it runs.
run() {
  out="$(cd "${DIR:-$repo}" && "$tool" "$@" 2>"$tmp/err" </dev/null)"; rc=$?
  err="$(cat "$tmp/err")"
}
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'${err:+ (stderr: $err)}"; fails=$((fails+1)); }; }
# reads LABEL ID SIZE SOURCE
reads() { run "$2"; check "$1" "$EXIT_OK" "$rc"; is "$1" "$3$TAB$4" "$out"; }
nosize() { run "$2"; check "$1" "$EXIT_NO_SIZE" "$rc"; is "$1: nothing on stdout" "" "$out"; }

# --- the order of the three sources -----------------------------------------------------------------------------------
adapter "$FAKE"
item "$ITEM" 'Title: a thing' 'Size estimate: XL (guess, 2026-01-02)' 'Size: M (owner, 2026-01-02)'
tracker_says "$ITEM" S
reads "Size: in item.md wins over tracker and estimate" "$ITEM" M item
item "$ITEM" 'Title: a thing' 'Size estimate: M (guess, 2026-01-02)'
reads "a sized tracker wins over an older estimate" "$ITEM" S tracker
tracker_silent "$ITEM"
reads "an unsized tracker (exit 1) falls back to the estimate" "$ITEM" M estimate
item "$ITEM" 'Title: a thing'
nosize "no size anywhere" "$ITEM"
for size in XS S M L XL; do
  item "$ITEM" 'Title: a thing' "Size: $size"
  reads "Size: $size is read" "$ITEM" "$size" item
done
item "$KEYED" 'Title: a keyed item' 'Size: L (owner, 2026-01-02)'
reads "a keyed id" "$KEYED" L item
adapter ''
item "$ITEM" 'Title: a thing' 'Size estimate: S (guess, 2026-01-02)'
reads "no tracker.size key: the estimate" "$ITEM" S estimate
item "$ITEM" 'Title: a thing'
nosize "no tracker.size key and no line" "$ITEM"

# --- a tracker without a folder, a failing one, a slow one, invalid words ---------------------------------------------
adapter "$FAKE"
tracker_says "$NO_FOLDER" S
reads "no handoff folder: the tracker still answers" "$NO_FOLDER" S tracker
tracker_silent "$NO_FOLDER"
nosize "no handoff folder and no tracker size" "$NO_FOLDER"
[ -z "$(find "$feat" -name "$NO_FOLDER-*" 2>/dev/null)" ] || { echo "  reading made a handoff folder"; fails=$((fails+1)); }

item "$ITEM" 'Title: a thing' 'Size estimate: M (guess, 2026-01-02)'
tracker_says "$ITEM" huge
reads "an invalid tracker word is no tracker size" "$ITEM" M estimate
tracker_says "$ITEM" S
item "$ITEM" 'Title: a thing' 'Size: huge'
reads "an invalid Size: word is no size there" "$ITEM" S tracker
tracker_silent "$ITEM"
item "$ITEM" 'Title: a thing' 'Size estimate: huge (guess, 2026-01-02)'
nosize "an invalid estimate word" "$ITEM"

adapter "sleep $SLOW_SECONDS"
item "$ITEM" 'Title: a thing' 'Size estimate: L (guess, 2026-01-02)'
start="$(date +%s)"; reads "a tracker over its time limit is no tracker size" "$ITEM" L estimate; took=$(( $(date +%s) - start ))
[ "$took" -lt "$TIMEOUT_CEILING" ] || { echo "  slow tracker: took ${took}s"; fails=$((fails+1)); }

# --- the tracker command runs from the checkout's top, a linked worktree's too ----------------------------------------
adapter 'cat size-here'
echo XS >"$repo/size-here"; mkdir -p "$repo/sub"
item "$ITEM" 'Title: a thing'
DIR="$repo/sub" reads "tracker.size runs from the top, called from a subfolder" "$ITEM" XS tracker
g add agent-kit.json; g commit -q -m adapter
g worktree add -q "$tmp/linked" -b side
echo XL >"$tmp/linked/size-here"
DIR="$tmp/linked" reads "in a linked worktree it runs from that worktree's top" "$ITEM" XL tracker
item "$ITEM" 'Title: a thing' 'Size: M'
DIR="$tmp/linked" reads "a linked worktree reads item.md in the main folder" "$ITEM" M item

# --- an agent: tracker.size --------------------------------------------------------------------------------------------
adapter "$AGENT_LINE"
item "$ITEM" 'Title: a thing' 'Size estimate: M (guess, 2026-01-02)'
run "$ITEM"; check "agent: line without Size: (an estimate does not answer for the tracker)" "$EXIT_AGENT" "$rc"
case "$out" in
  "agent$TAB"*"ask the tracker about item $ITEM"*) ;;
  *) echo "  agent: expected 'agent<TAB>' and the instruction with the id, got '$out'"; fails=$((fails+1)) ;;
esac
lacks "agent: the placeholder is filled in" '<N>' "$out"
run "$ITEM" --tracker-size S; check "--tracker-size S" "$EXIT_OK" "$rc"; is "--tracker-size S" "S${TAB}tracker" "$out"
run "$ITEM" --tracker-size none; check "--tracker-size none" "$EXIT_OK" "$rc"; is "--tracker-size none falls back to the estimate" "M${TAB}estimate" "$out"
item "$ITEM" 'Title: a thing'
run "$ITEM" --tracker-size none; check "--tracker-size none, nothing else" "$EXIT_NO_SIZE" "$rc"; is "--tracker-size none: nothing on stdout" "" "$out"
item "$ITEM" 'Title: a thing' 'Size: L'
reads "agent: line with Size: in item.md" "$ITEM" L item
run "$ITEM" --tracker-size S; check "--tracker-size beside Size:" "$EXIT_OK" "$rc"; is "Size: wins over --tracker-size" "L${TAB}item" "$out"
adapter "$FAKE"
item "$ITEM" 'Title: a thing'; tracker_says "$ITEM" XL; rm -f "$tmp/calls"
run "$ITEM" --tracker-size S; check "--tracker-size replaces a command" "$EXIT_OK" "$rc"; is "--tracker-size replaces a command" "S${TAB}tracker" "$out"
[ ! -e "$tmp/calls" ] || { echo "  --tracker-size still ran the tracker command"; fails=$((fails+1)); }

# --- --route ------------------------------------------------------------------------------------------------------------
# route LABEL EXIT LINE [ARGS...]: item $ITEM, the exact stdout line.
route() {
  local label="$1" want="$2" line="$3"; shift; shift; shift
  run "$ITEM" --route "$@"; check "$label" "$want" "$rc"; is "$label" "$line" "$out"
}
tracker_silent "$ITEM"
item "$ITEM" 'Title: a thing' 'Size: XS (owner, 2026-01-02)'
route "route XS" "$EXIT_OK" "build: #$ITEM is XS (item)"
item "$ITEM" 'Title: a thing'; tracker_says "$ITEM" S
route "route S from the tracker" "$EXIT_OK" "build: #$ITEM is S (tracker)"
tracker_silent "$ITEM"; item "$ITEM" 'Title: a thing' 'Size estimate: S (guess, 2026-01-02)'
route "route S estimated" "$EXIT_OK" "build: #$ITEM is S (estimate)"
item "$ITEM" 'Title: a thing'
route "route without a size" "$EXIT_NO_SIZE" "size: #$ITEM has no size"

item "$ITEM" 'Title: a thing' 'Size estimate: M (guess, 2026-01-02)'
route "route M, no planning" "$EXIT_REFUSED" "plan: #$ITEM is M (estimate) and has no slices. Run /planning $ITEM first."
item "$ITEM" 'Title: a thing' 'Size: L (owner, 2026-01-02)'
route "route L, no planning" "$EXIT_REFUSED" "plan: #$ITEM is L (item) and has no slices. Run /planning $ITEM first."
for size in M L; do
  item "$ITEM" 'Title: a thing' "Size: $size"
  plan "$ITEM" 'Spec: approved' "- #$ITEM.1 first slice (After: nothing)" "- $ITEM.2 (local) second slice"
  run "$ITEM" --route; check "route $size with an approved plan and slices" "$EXIT_OK" "$rc"
  case "$out" in "build: #$ITEM "*) ;; *) echo "  route $size planned: expected a 'build: #$ITEM ' line, got '$out'"; fails=$((fails+1)) ;; esac
  plan "$ITEM" 'Spec: approved' 'The slices come later.'
  route "route $size approved with an empty build order" "$EXIT_REFUSED" "plan: #$ITEM is $size (item) and has no slices. Run /planning $ITEM first."
  plan "$ITEM" 'Spec: in progress' "- #$ITEM.1 first slice"
  route "route $size with slices but no approval" "$EXIT_REFUSED" "plan: #$ITEM is $size (item) and has no slices. Run /planning $ITEM first."
done

item "$ITEM" 'Title: a parent' 'Size: XL (owner, 2026-01-02)'
run "$ITEM" --route; check "route XL, no planning" "$EXIT_REFUSED" "$rc"
contains "route XL unplanned names the size" "plan: #$ITEM is XL." "$out"
contains "route XL unplanned names planning" "Run /planning $ITEM first." "$out"
lacks "route XL unplanned names no children" 'each child' "$out"
plan "$ITEM" 'Spec: approved' "- $OTHER first child"
route "route XL with a build order" "$EXIT_REFUSED" "plan: #$ITEM is XL. Run the ship command on each child."

adapter "$AGENT_LINE"
item "$ITEM" 'Title: a thing'
run "$ITEM" --route; check "route with an agent: size" "$EXIT_AGENT" "$rc"
contains "route with an agent: size says agent" "agent$TAB" "$out"
contains "route with an agent: size gives the instruction" "ask the tracker about item $ITEM" "$out"
route "route after --tracker-size" "$EXIT_OK" "build: #$ITEM is S (tracker)" --tracker-size S
route "route after --tracker-size none" "$EXIT_NO_SIZE" "size: #$ITEM has no size" --tracker-size none

# --- --route --has-subtasks: open subtasks in the tracker count as slices -----------------------------------------------------------
adapter ''
for size in M L; do
  item "$ITEM" 'Title: a parent' "Size: $size (owner, 2026-01-02)"
  run "$ITEM" --route --has-subtasks; check "--has-subtasks: $size builds without a plan" "$EXIT_OK" "$rc"
  case "$out" in "build: #$ITEM is $size (item)"*) ;; *) echo "  --has-subtasks $size: expected 'build: #$ITEM is $size (item)...', got '$out'"; fails=$((fails+1)) ;; esac
done
item "$ITEM" 'Title: a parent' 'Size: XL (owner, 2026-01-02)'
run "$ITEM" --route --has-subtasks; check "--has-subtasks: XL still stops" "$EXIT_REFUSED" "$rc"
contains "--has-subtasks: XL names the size" "plan: #$ITEM is XL." "$out"
item "$ITEM" 'Title: a parent' 'Size: S (owner, 2026-01-02)'
route "--has-subtasks: S as before" "$EXIT_OK" "build: #$ITEM is S (item)" --has-subtasks
item "$ITEM" 'Title: a parent'
route "--has-subtasks: still needs a size" "$EXIT_NO_SIZE" "size: #$ITEM has no size" --has-subtasks

# --- --estimate ----------------------------------------------------------------------------------------------------------
adapter ''
item "$ITEM" 'Title: a thing' 'Mutation: off (owner, /build, 2026-01-02)' 'Door: two-way (guess: text only, 2026-01-02)'
f="$feat/$ITEM-thing/item.md"; before="$(cat "$f")"
estimate_lines() { grep -c '^Size estimate:' "$f"; }
others() { grep -v '^Size estimate:' "$f"; }
today="$(date +%F)"
run "$ITEM" --estimate S --reason 'one change in a/b & c\d'; check "--estimate S" "$EXIT_OK" "$rc"
later="$(date +%F)"
line="$(grep '^Size estimate:' "$f")"
[ "$line" = "Size estimate: S (one change in a/b & c\\d, $today)" ] || [ "$line" = "Size estimate: S (one change in a/b & c\\d, $later)" ] ||
  { echo "  --estimate wrote: '$line'"; fails=$((fails+1)); }
is "--estimate keeps every other line" "$before" "$(others)"
reads "the written estimate is read back" "$ITEM" S estimate
run "$ITEM" --estimate M --reason 'two areas'; check "--estimate again" "$EXIT_OK" "$rc"
is "--estimate replaces the older line" 1 "$(estimate_lines)"
grep -Eq "^Size estimate: M \(two areas, $DATE_RE\)\$" "$f" || { echo "  the replaced estimate: $(grep '^Size' "$f")"; fails=$((fails+1)); }
is "replacing keeps every other line" "$before" "$(others)"
! grep -q '^Size:' "$f" || { echo "  --estimate wrote a Size: line"; fails=$((fails+1)); }

item "$ITEM" 'Title: a thing' 'Size: L (owner, 2026-01-02)'
run "$ITEM" --estimate S --reason 'small'; check "--estimate beside Size:" "$EXIT_OK" "$rc"
is "--estimate leaves Size: as it was" 'Size: L (owner, 2026-01-02)' "$(grep '^Size:' "$f")"
is "--estimate beside Size: writes one estimate" 1 "$(estimate_lines)"

rm -rf "$feat/$ITEM"-*; mkdir -p "$feat/$ITEM-thing"
run "$ITEM" --estimate S --reason 'small'; check "--estimate in a folder without item.md" "$EXIT_OK" "$rc"
grep -q '^Size estimate: S ' "$f" 2>/dev/null || { echo "  no item.md with the estimate was written"; fails=$((fails+1)); }

# refused LABEL ARGS...: exit 2 and item.md unchanged
refused() {
  local label="$1" old; shift
  old="$(cat "$f")"
  run "$ITEM" "$@"; check "$label" "$EXIT_USAGE" "$rc"
  is "$label: item.md unchanged" "$old" "$(cat "$f")"
}
item "$ITEM" 'Title: a thing' 'Size estimate: S (old, 2026-01-02)'
refused "--estimate: a reason with a newline" --estimate M --reason $'first\nSize: XS'
refused "--estimate: an invalid size" --estimate HUGE --reason 'x'
refused "--estimate: none is no size" --estimate none --reason 'x'
refused "--estimate without --reason" --estimate M
refused "--estimate without a size" --estimate

run "$NO_FOLDER" --estimate S --reason 'small'; check "--estimate without a handoff folder" "$EXIT_REFUSED" "$rc"
[ -z "$(find "$feat" -name "$NO_FOLDER-*" 2>/dev/null)" ] || { echo "  --estimate made a handoff folder"; fails=$((fails+1)); }

# --- --parent: a subtask's folder is inside the parent's ----------------------------------------------------------------------------
readonly CHILD=$ITEM.1
adapter ''
item "$ITEM" 'Title: a parent'
pdir="$feat/$ITEM-thing"; f="$pdir/$CHILD/item.md"
own_folders() { find "$feat" -maxdepth 1 -name "$CHILD-*"; }
run "$CHILD" --parent "$ITEM"; check "--parent: no subfolder and no size" "$EXIT_NO_SIZE" "$rc"
[ ! -e "$pdir/$CHILD" ] || { echo "  reading with --parent made the subtask's folder"; fails=$((fails+1)); }
run "$CHILD" --parent "$ITEM" --estimate S --reason 'small'; check "--parent --estimate" "$EXIT_OK" "$rc"
grep -q '^Size estimate: S (small, ' "$f" 2>/dev/null || { echo "  --parent --estimate wrote no estimate to the subtask's item.md"; fails=$((fails+1)); }
is "--parent --estimate makes no folder under features/" "" "$(own_folders)"
run "$CHILD" --parent "$ITEM"; check "--parent reads the estimate" "$EXIT_OK" "$rc"; is "--parent reads the estimate" "S${TAB}estimate" "$out"
run "$CHILD" --parent "#$ITEM" --estimate M --reason 'two areas'; check "--parent #N --estimate again" "$EXIT_OK" "$rc"
is "--parent --estimate replaces the line" 1 "$(grep -c '^Size estimate:' "$f" 2>/dev/null)"
mkdir -p "$pdir/$CHILD"; printf 'Size: XS\n' >>"$f"
run "$CHILD" --parent "$ITEM"; check "--parent reads Size:" "$EXIT_OK" "$rc"; is "--parent reads Size:" "XS${TAB}item" "$out"
# The order: Size: in the parent's subfolder, then in features/<id>-*, then tracker.size, then Size estimate: in the same two places.
adapter "$FAKE"; tracker_says "$CHILD" S
own="$feat/$CHILD-thing/item.md"
in_parent() { mkdir -p "$pdir/$CHILD"; printf '%s\n' "$@" >"$f"; }
child_reads() { run "$CHILD" --parent "$ITEM"; check "$1" "$EXIT_OK" "$rc"; is "$1" "$2$TAB$3" "$out"; }
in_parent 'Size: XS'; item "$CHILD" 'Size: L'
child_reads "--parent: Size: in the parent's subfolder wins over the item's own" XS item
in_parent 'Size estimate: M (guess, 2026-01-02)'
child_reads "--parent: Size: in the item's own folder wins over tracker and estimate" L item
run "$CHILD" --parent "$NO_FOLDER"; check "--parent without a handoff folder: the own Size:" "$EXIT_OK" "$rc"; is "--parent without a handoff folder: the own Size:" "L${TAB}item" "$out"
item "$CHILD" 'Size estimate: XL (guess, 2026-01-02)'
child_reads "--parent: tracker.size wins over both estimates" S tracker
tracker_silent "$CHILD"
child_reads "--parent: the estimate of the parent's subfolder comes first" M estimate
rm -rf "${pdir:?}/$CHILD"
child_reads "--parent: then the estimate of the item's own folder" XL estimate
item "$CHILD" 'Size: L'; old="$(cat "$own")"
run "$CHILD" --parent "$ITEM" --estimate S --reason 'small'; check "--parent --estimate beside an own folder" "$EXIT_OK" "$rc"
grep -q '^Size estimate: S (small, ' "$f" 2>/dev/null || { echo "  --parent --estimate did not write to the parent's subfolder"; fails=$((fails+1)); }
is "--parent --estimate leaves the own item.md as it was" "$old" "$(cat "$own")"
rm -rf "${pdir:?}/$CHILD" "${feat:?}/$CHILD"-*
adapter "$FAKE"; tracker_says "$CHILD" S
run "$CHILD" --parent "$ITEM"; check "--parent: the tracker answers" "$EXIT_OK" "$rc"; is "--parent: the tracker answers" "S${TAB}tracker" "$out"
run "$CHILD" --parent "$NO_FOLDER"; check "--parent without a handoff folder reads on" "$EXIT_OK" "$rc"; is "--parent without a handoff folder reads on" "S${TAB}tracker" "$out"
tracker_silent "$CHILD"
run "$CHILD" --parent "$NO_FOLDER"; check "--parent without a handoff folder and no size" "$EXIT_NO_SIZE" "$rc"
run "$CHILD" --parent "$NO_FOLDER" --estimate S --reason 'small'; check "--parent --estimate without a handoff folder" "$EXIT_REFUSED" "$rc"
is "--parent without a handoff folder makes none" "" "$(find "$feat" -name "$NO_FOLDER-*" -o -name "$CHILD")"

# parent_usage LABEL NAMED ARGS...: exit 2, and stderr names NAMED
parent_usage() {
  local label="$1" named="$2"; shift; shift
  run "$@"; check "$label" "$EXIT_USAGE" "$rc"; contains "$label: says why" "$named" "$err"
}
parent_usage "--parent without a value" '--parent' "$CHILD" --parent
parent_usage "--parent with --route" '--parent' "$CHILD" --parent "$ITEM" --route
for id in ../escape 'a b' .hidden; do
  parent_usage "--parent: bad id '$id'" "'$id'" "$CHILD" --parent "$id"
done
parent_usage "--parent: empty id" '--parent' "$CHILD" --parent ''
run -h; contains "-h names --parent" '--parent' "$out"

readonly DOC_COMMAND='item-size <id> --parent <N> --estimate <size> --reason "<why>"'
grep -qF -- "$DOC_COMMAND" "$src/kit/docs/ship-workflow.md" || { echo "  kit/docs/ship-workflow.md does not name: $DOC_COMMAND"; fails=$((fails+1)); }

# --- usage, bad ids, outside a project -------------------------------------------------------------------------------------
run; check "no arguments" "$EXIT_USAGE" "$rc"
run "$ITEM" --nope; check "unknown flag" "$EXIT_USAGE" "$rc"
run "$ITEM" "$OTHER"; check "two ids" "$EXIT_USAGE" "$rc"
run "$ITEM" --tracker-size; check "--tracker-size without a value" "$EXIT_USAGE" "$rc"
for id in '' .hidden ../escape 'a b' 'x*'; do
  run "$id"; check "bad id '$id'" "$EXIT_USAGE" "$rc"
  run "$id" --route; check "bad id '$id' with --route" "$EXIT_USAGE" "$rc"
done
run -h; check "-h" "$EXIT_OK" "$rc"; contains "-h shows the usage" 'item-size' "$out"
mkdir -p "$tmp/plain"
DIR="$tmp/plain" run "$ITEM"; check "outside a git repository" "$EXIT_USAGE" "$rc"
git init -q "$tmp/bare-repo"
DIR="$tmp/bare-repo" run "$ITEM" --route; check "a repository without agent-kit.json is no project" "$EXIT_USAGE" "$rc"

[ "$fails" -eq 0 ] && echo "item-size: all tests pass"
exit "$((fails > 0))"
