#!/usr/bin/env bash
# kit/bin/gates/may-merge N|FOLDER: "do B after A" is one `After:` line in B's item.md. Exit 0 and no output when nothing
# waits, 1 with one line on stdout while an awaited item has not landed, 2 with one line on stderr for a line that cannot be
# read, a self reference, a loop, an XL, two folders for one id or a failing landed-refs. Fixture repo and ids are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_WAITS=1
readonly EXIT_USAGE=2
readonly LABEL_AND_LINE=2
readonly DEV=develop
readonly ME=7
readonly A=12
readonly B=13
readonly C=14
readonly D=15
readonly LEAD=20
readonly XL=30
readonly SLICE=12.1
readonly KEYED=ABC-12
readonly TWICE=40
readonly R_TABLE="shares the table"
readonly R_PAGE="same page"
readonly NOT_ON=": not on $DEV yet"
readonly NOT_HERE="no handoff folder here: not started, or a wrong id"
readonly PREFIX="may-merge: "
readonly STUB_WHY="made-up failure of the lookup"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
mm="$src/kit/bin/gates/may-merge"

repo=""; feat=""
g() { git -C "$repo" "$@"; }
# mkrepo NAME: a fresh project whose dev branch is develop, with an empty features folder.
mkrepo() {
  repo="$tmp/$1"; feat="$repo/private/features"
  git init -q -b "$DEV" "$repo"
  g config user.email t@example.com; g config user.name t; g config commit.gpgsign false
  printf '{"environments": {"dev": {"branch": "%s"}}}\n' "$DEV" >"$repo/agent-kit.json"
  g add -A; g commit -q -m first
  mkdir -p "$feat"
}
folder() { echo "$feat/$1-x"; }
# item ID [LINE...]: the item's handoff folder with an item.md that holds these lines.
item() {
  local id="$1" d; shift
  d="$(folder "$id")"; mkdir -p "$d"
  { printf 'Title: item %s\n' "$id"; [ $# -eq 0 ] || printf '%s\n' "$@"; } >"$d/item.md"
}
land() { g commit -q --allow-empty -m "feat: item $1" -m "Refs: #$1"; }   # land ID: a commit on the dev branch
errf="$tmp/err"
# run ARGS...: sets out (stdout), err (stderr) and rc.
run() { out="$(cd "${DIR:-$repo}" && "${TOOL:-$mm}" "$@" 2>"$errf")"; rc=$?; err="$(cat "$errf")"; }
eq() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
# silent LABEL ARG: nothing waits.
silent() {
  local label="$1"; shift
  run "$@"; check "$label" 0 "$rc"
  eq "$label: stdout" "" "$out"; eq "$label: stderr" "" "$err"
}
# waits LABEL LINE ARG: the merge waits, and the line on stdout is exactly LINE.
waits() {
  local label="$1" want="$2"; shift "$LABEL_AND_LINE"
  run "$@"; check "$label" "$EXIT_WAITS" "$rc"
  eq "$label: the line" "$want" "$out"; eq "$label: stderr" "" "$err"
}
# refused LABEL ARG: exit 2, nothing on stdout, one line on stderr that starts with the tool's name.
refused() {
  local label="$1"; shift
  run "$@"; check "$label" "$EXIT_USAGE" "$rc"
  eq "$label: stdout" "" "$out"
  eq "$label: one line on stderr" 1 "$(grep -c '' "$errf")"
  [[ $err == "$PREFIX"* ]] || { echo "  $label: stderr does not start with '$PREFIX': $err"; fails=$((fails+1)); }
}
names_item() { contains "$1: names the item.md" "features/$2-x/item.md" "$err"; }   # names_item LABEL ID

# --- nothing to wait for ------------------------------------------------------------------------------------------------------
mkrepo quiet
silent "no folder for the item" "$ME"
mkdir -p "$(folder "$ME")"
silent "a folder with no item.md" "$ME"
silent "a folder with no item.md, by path" "$(folder "$ME")"
item "$ME"
silent "no After line" "$ME"
item "$ME" "After: nothing"
silent "After: nothing" "$ME"
item "$ME" "- 3. The list loads after the save. Proof: look | after the reload | the row shows" \
  "   Proof: run | the job after the import | green" "After the merge the page reloads." "Afterwards: tidy up." "Aftercare: none"
silent "lines that only hold the word after" "$ME"
item "$ME"
# A slice brief and a planning handoff keep their own After lines: only item.md is read.
mkdir -p "$(folder "$ME")/slices/1"
for f in brief.md slices/1/brief.md planning-handoff.md; do printf 'After: %s (%s)\n' "$A" "$R_TABLE" >"$(folder "$ME")/$f"; done
silent "an After line in a brief or a planning handoff" "$ME"

item "$ME" "After the import runs, $A rows (at least) show" "After $A rows are in, show ($R_TABLE)"
silent "prose that starts with After and holds a number and a parenthesis" "$ME"

# A numbered line of the plan is prose, not an After line, though it starts with the word.
item "$ME" "1. After $A (noon), show Good afternoon."
silent "a numbered plan line in prose" "$ME"
item "$ME" "- 1. After $A (noon), show Good afternoon."
silent "a numbered plan line in prose, behind a bullet" "$ME"
item "$ME" "## Done when" "1. After: the import, the new row shows. Proof: look | open the list | the row shows"
silent "a plan line that starts with After: and has its Proof:" "$ME"

# --- an awaited item that has not landed --------------------------------------------------------------------------------------
mkrepo wait
item "$A"; item "$B"; item "$C"
item "$ME" "After: $A ($R_TABLE)"
waits "one id" "after $A ($R_TABLE)$NOT_ON" "$ME"
waits "one id, by folder" "after $A ($R_TABLE)$NOT_ON" "$(folder "$ME")"
DIR="$repo/private" waits "one id, by a relative folder" "after $A ($R_TABLE)$NOT_ON" "features/$ME-x"
g worktree add -q -b side "$tmp/wait-wt" "$DEV"
DIR="$tmp/wait-wt" waits "one id, from a linked worktree" "after $A ($R_TABLE)$NOT_ON" "$ME"
item "$ME" "After: $A ($R_TABLE), $B ($R_PAGE)"
waits "two groups" "after $A ($R_TABLE), $B ($R_PAGE)$NOT_ON" "$ME"
item "$ME" "After: $A ($R_TABLE), $B, $C ($R_PAGE)"
waits "a group of two ids" "after $A ($R_TABLE), $B ($R_PAGE), $C ($R_PAGE)$NOT_ON" "$ME"
item "$ME" "After: #$A ($R_TABLE), #$B ($R_PAGE)"
waits "a leading # is stripped" "after $A ($R_TABLE), $B ($R_PAGE)$NOT_ON" "$ME"
item "$ME" "After: $A ($R_TABLE, the same keys)"
waits "a comma inside the reason" "after $A ($R_TABLE, the same keys)$NOT_ON" "$ME"
item "$ME"
printf 'After: %s (%s)  \t\r\n' "$A" "$R_TABLE" >>"$(folder "$ME")/item.md"
waits "trailing blanks and CR" "after $A ($R_TABLE)$NOT_ON" "$ME"
printf 'Title: t\r\nAfter: %s (%s)\r\nDone: no\r\n' "$A" "$R_TABLE" >"$(folder "$ME")/item.md"
waits "a CRLF file" "after $A ($R_TABLE)$NOT_ON" "$ME"
item "$ME" "After: nothing  "
silent "After: nothing with trailing blanks" "$ME"
item "$SLICE"; item "$KEYED"
item "$ME" "After: $SLICE ($R_TABLE), $KEYED ($R_PAGE)"
waits "ids with a dot and with a key" "after $SLICE ($R_TABLE), $KEYED ($R_PAGE)$NOT_ON" "$ME"

# --- landed ids drop out ------------------------------------------------------------------------------------------------------
item "$ME" "After: $A ($R_TABLE), $B ($R_PAGE)"
land "$A"
waits "only the id not landed is listed" "after $B ($R_PAGE)$NOT_ON" "$ME"
land "$B"
silent "every id has landed" "$ME"
item "$ME" "After: $SLICE ($R_TABLE), $KEYED ($R_PAGE)"
land "$SLICE"; land "$KEYED"
silent "ids with a dot and with a key have landed" "$ME"

# --- ids are text, not numbers ------------------------------------------------------------------------------------------------
readonly DOT_SHORT=30.1
readonly DOT_LONG=30.10
mkrepo textids
item "$DOT_SHORT"; item "$DOT_LONG"; item "$ME" "After: $DOT_LONG ($R_TABLE)"
land "$DOT_SHORT"
waits "$DOT_LONG still waits when only $DOT_SHORT landed" "after $DOT_LONG ($R_TABLE)$NOT_ON" "$ME"
g commit -q --allow-empty -m "feat: item $DOT_SHORT again" -m "Refs: $DOT_SHORT"   # a trailer with no `#`
waits "$DOT_LONG still waits when $DOT_SHORT landed with no #" "after $DOT_LONG ($R_TABLE)$NOT_ON" "$ME"

# --- an id with no handoff folder ---------------------------------------------------------------------------------------------
mkrepo nofolder
item "$ME" "After: $A ($R_TABLE), $B ($R_PAGE)"
item "$A"
waits "one id has no folder" "after $A ($R_TABLE), $B ($R_PAGE)$NOT_ON; $B has $NOT_HERE" "$ME"
item "$ME" "After: $B ($R_PAGE), $C ($R_TABLE)"
waits "two ids have no folder" "after $B ($R_PAGE), $C ($R_TABLE)$NOT_ON; $B, $C have $NOT_HERE" "$ME"
land "$B"; land "$C"
silent "a landed id needs no folder" "$ME"

# --- a landing on the remote that this clone has not fetched ------------------------------------------------------------------
# mkremote NAME: mkrepo NAME with an `origin`, fetched once.
origin=""
mkremote() {
  mkrepo "$1"; origin="$tmp/$1-origin.git"
  git clone -q --bare "$repo" "$origin"
  g remote add origin "$origin"; g fetch -q origin
}
# push_commit ID: another clone of origin puts a commit with `Refs: #ID` on its dev branch; this clone does not fetch.
push_commit() {
  local other="$origin-$1"
  git clone -q -b "$DEV" "$origin" "$other"
  git -C "$other" -c user.email=t@example.com -c user.name=t -c commit.gpgsign=false \
    commit -q --allow-empty -m "feat: item $1" -m "Refs: #$1"
  git -C "$other" push -q origin "$DEV"
}
tracking() { g rev-parse "refs/remotes/origin/$DEV"; }

mkremote remote
item "$A"; item "$ME" "After: $A ($R_TABLE)"
push_commit "$A"
silent "landed on the remote, not fetched here: the first call" "$ME"

mkremote remote-loop
item "$ME" "After: $A ($R_TABLE)"; item "$A" "After: $ME ($R_PAGE)"
push_commit "$A"
silent "no loop once the fetch shows the awaited item landed" "$ME"

mkremote remote-deep
item "$LEAD" "After: $B ($R_TABLE)"; item "$B" "After: $A ($R_TABLE)"; item "$A" "After: $B ($R_PAGE)"
push_commit "$A"
waits "no loop further down once the fetch shows one item landed" "after $B ($R_TABLE)$NOT_ON" "$LEAD"

# Nothing to wait for on what is here: no fetch, so the remote-tracking ref stays where it was.
no_fetch() {   # no_fetch LABEL
  local was; was="$(tracking)"
  silent "$1" "$ME"
  eq "$1: origin/$DEV did not move" "$was" "$(tracking)"
}
mkremote nofetch
push_commit "$B"
no_fetch "no folder, no fetch"
item "$ME"
no_fetch "no After line, no fetch"
item "$ME" "After: nothing"
no_fetch "After: nothing, no fetch"
item "$A"; item "$ME" "After: $A ($R_TABLE)"
land "$A"
no_fetch "every id landed here, no fetch"

mkremote unreachable
g remote set-url origin "$tmp/no-such-origin.git"
item "$A"; item "$ME" "After: $A ($R_TABLE)"
waits "origin cannot be reached" "after $A ($R_TABLE)$NOT_ON" "$ME"

# --- a line that cannot be read, or nearly is one: never a silent pass ----------------------------------------------------------
mkrepo bad
item "$A"; item "$B"
unreadable() {   # unreadable LABEL LINE...: exit 2, naming the item.md and showing the last line given
  local label="$1" last; shift
  item "$ME" "$@"; last="${!#}"; last="${last#"${last%%[![:space:]]*}"}"
  refused "$label" "$ME"; names_item "$label" "$ME"; contains "$label: shows the line" "$last" "$err"
}
unreadable "no reason" "After: $A"
unreadable "an empty reason" "After: $A ()"
unreadable "a reason of only blanks" "After: $A (  )"
unreadable "no id" "After: ($R_TABLE)"
unreadable "nothing at all" "After:"
unreadable "an invalid id with a slash" "After: $A/$B ($R_TABLE)"
unreadable "an invalid id that starts with a dot" "After: .$A ($R_TABLE)"
unreadable "text after the last parenthesis" "After: $A ($R_TABLE) and more"
unreadable "a ) inside the reason" "After: $A (the a) table)"
unreadable "a second group with no reason" "After: $A ($R_TABLE), $B"
unreadable "a word between two groups" "After: $A ($R_TABLE) and $B ($R_PAGE)"
unreadable "lower case" "after: $A ($R_TABLE)"
unreadable "upper case" "AFTER: $A ($R_TABLE)"
unreadable "indented" "  After: $A ($R_TABLE)"
unreadable "behind a dash bullet" "- After: $A ($R_TABLE)"
unreadable "behind a star bullet" "* After: $A ($R_TABLE)"
unreadable "behind a quote mark" "> After: $A ($R_TABLE)"
unreadable "bold" "**After:** $A ($R_TABLE)"
unreadable "behind an empty checkbox" "- [ ] After: $A ($R_TABLE)"
unreadable "behind a ticked checkbox" "- [x] After: $A ($R_TABLE)"
unreadable "in backticks" "\`After: $A ($R_TABLE)\`"
unreadable "in double quotes" "\"After: $A ($R_TABLE)\""
# The build order writes `After <id> (<reason>)` with no colon; in item.md that is a line written wrong.
unreadable "no colon" "After $A ($R_TABLE)"
unreadable "no colon, lower case" "after $A ($R_TABLE)"
unreadable "no colon, behind a bullet with a #" "- after #$A ($R_TABLE)"
unreadable "the word alone in backticks" "\`After\`: $A ($R_TABLE)"
unreadable "the word alone in bold" "**After**: $A ($R_TABLE)"
unreadable "the word alone in double quotes" "\"After\": $A ($R_TABLE)"
unreadable "no colon, a tracker key that holds digits" "After A1-$A ($R_TABLE)"
unreadable "a numbered After line with no Proof:" "1. After: $A ($R_TABLE)"
unreadable "nothing with a reason" "After: nothing (first)"
unreadable "an id that reads as a flag" "After: -h ($R_TABLE)"
item "$ME" "After: $A ($R_TABLE)" "After: $B ($R_PAGE)"
refused "two After lines" "$ME"; names_item "two After lines" "$ME"
item "$ME" "After: nothing" "After: $A ($R_TABLE)"
refused "After: nothing and another After line" "$ME"
item "$ME" "After: $A ($R_TABLE)" "after: $B ($R_PAGE)"
refused "a good line and a near one" "$ME"
land "$A"; land "$B"
item "$ME" "After: $A"
refused "an unreadable line is refused even when its id landed" "$ME"

# --- the item itself ------------------------------------------------------------------------------------------------------------
mkrepo self
item "$ME" "After: $ME ($R_TABLE)"
refused "the item itself" "$ME"; names_item "the item itself" "$ME"
refused "the item itself, by folder" "$(folder "$ME")"; names_item "the item itself, by folder" "$ME"
item "$ME" "After: #$ME ($R_TABLE)"
refused "the item itself with a #" "$ME"
item "$SLICE" "After: $SLICE ($R_TABLE)"
refused "a slice id names itself" "$SLICE"; names_item "a slice id names itself" "$SLICE"
refused "a slice id names itself, by folder" "$(folder "$SLICE")"

land "$ME"
item "$ME" "After: $ME ($R_TABLE)"
refused "the item itself, after it landed" "$ME"; names_item "the item itself, after it landed" "$ME"

# --- loops ----------------------------------------------------------------------------------------------------------------------
mkrepo loops
item "$A" "After: $C ($R_TABLE)"; item "$C" "After: $A ($R_PAGE)"
refused "a loop of two" "$A"; contains "a loop of two: names an item.md" "item.md" "$err"; contains "a loop of two: the chain" "$A -> $C -> $A" "$err"
refused "a loop of two, by folder" "$(folder "$A")"; contains "a loop of two, by folder: the chain" "$A -> $C -> $A" "$err"
item "$C" "After: $D ($R_PAGE)"; item "$D" "After: $A ($R_PAGE)"
refused "a loop of three" "$A"; contains "a loop of three: the chain" "$A -> $C -> $D -> $A" "$err"
item "$D" "After: $C ($R_PAGE)"; item "$LEAD" "After: $C ($R_TABLE)"
refused "a loop the item only leads to" "$LEAD"; contains "a loop the item only leads to: the chain" "$C -> $D -> $C" "$err"
contains "a loop the item only leads to: names an item.md" "item.md" "$err"
item "$LEAD" "After: $B ($R_TABLE), $C ($R_TABLE)"; item "$B"
refused "a loop behind the second id" "$LEAD"; contains "a loop behind the second id: the chain" "$C -> $D -> $C" "$err"
# An item that two others wait for is no loop.
item "$D"; item "$B" "After: $D ($R_PAGE)"; item "$C" "After: $D ($R_PAGE)"
waits "two ways to one item" "after $B ($R_TABLE), $C ($R_TABLE)$NOT_ON" "$LEAD"
# An edge to a landed item ends the walk.
item "$A" "After: $C ($R_TABLE)"; item "$C" "After: $A ($R_PAGE)"; land "$C"
silent "a loop through a landed item" "$A"
# Another item's unreadable line is that item's problem and ends the walk.
item "$A" "After: $B ($R_TABLE)"; item "$B" "After: $A"
waits "another item's line cannot be read" "after $B ($R_TABLE)$NOT_ON" "$A"

# --- an XL never lands itself --------------------------------------------------------------------------------------------------
mkrepo xl
item "$XL" "Size: XL (owner, /planning, 2026-12-20)"
item "$ME" "After: $XL ($R_TABLE)"
refused "waiting for an XL" "$ME"; names_item "waiting for an XL" "$ME"
contains "waiting for an XL: says XL" "XL" "$err"; contains "waiting for an XL: names it" "$XL" "$err"
item "$A" "Size: L (owner, /planning, 2026-12-20)"
item "$ME" "After: $A ($R_TABLE)"
waits "an L is waited for" "after $A ($R_TABLE)$NOT_ON" "$ME"
item "$ME" "After: $XL ($R_TABLE)"; land "$XL"
silent "a landed XL" "$ME"

# --- two folders for one id -----------------------------------------------------------------------------------------------------
mkrepo twice
item "$TWICE"; mkdir -p "$feat/$TWICE-y"
refused "two folders for the item" "$TWICE"
contains "two folders for the item: names both" "$TWICE-y" "$err"
item "$ME" "After: $TWICE ($R_TABLE)"
refused "two folders for an awaited id" "$ME"
contains "two folders for an awaited id: names both" "$TWICE-y" "$err"

land "$TWICE"
silent "a landed id with two folders holds nothing" "$ME"

# --- landed-refs: not called without an After line; its failure is carried ---------------------------------------------------------
# A copy of kit/bin whose landed-refs logs each call, and fails when asked to.
cp -R "$src/kit/bin" "$tmp/kitbin"
calls="$tmp/landed-calls"
cat >"$tmp/kitbin/landing/landed-refs" <<STUB_EOF
#!/usr/bin/env bash
echo "\$*" >>"$calls"
[ ! -e "$tmp/landed-fails" ] || { echo "landed-refs: $STUB_WHY" >&2; exit $EXIT_USAGE; }
exec "$src/kit/bin/landing/landed-refs" "\$@"
STUB_EOF
chmod +x "$tmp/kitbin/landing/landed-refs"
mkrepo calls
TOOL="$tmp/kitbin/gates/may-merge"
never_called() {   # never_called LABEL
  : >"$calls"; silent "$1" "$ME"
  eq "$1: landed-refs calls" "" "$(cat "$calls")"
}
never_called "not called: no folder"
item "$ME"
never_called "not called: no After line"
item "$A"; item "$ME" "After: $A ($R_TABLE)"
: >"$calls"; waits "control: with an After line" "after $A ($R_TABLE)$NOT_ON" "$ME"
[ -s "$calls" ] || { echo "  control: landed-refs was not called"; fails=$((fails+1)); }
: >"$tmp/landed-fails"
refused "landed-refs fails" "$ME"; names_item "landed-refs fails" "$ME"
contains "landed-refs fails: carries its text" "$STUB_WHY" "$err"
rm -f "$tmp/landed-fails"
TOOL=""

# --- usage -----------------------------------------------------------------------------------------------------------------------
refused "no argument"
refused "two arguments" "$ME" "$A"
refused "an unknown flag" --nope
run --help; check "--help" 0 "$rc"; contains "--help names the tool" "may-merge" "$out"

# --- a prerequisite in another repository ------------------------------------------------------------------------------------
# An id that planning-handoff.md lists under `## Prerequisites in other repositories` is looked up only there. Where the case
# must hold, the same id has landed in this repository, so that a lookup here would let it through.
# shellcheck source=../prerequisites/two-repos-lib.sh
source "$src/tests/prerequisites/two-repos-lib.sh"
readonly R_API="adds the endpoint"
app=""; api=""; world=0
# pair: a fresh feature repository `app` with item ME, and `api` beside it; ME waits for A, a prerequisite in api.
pair() {
  local root
  world=$((world + 1)); root="$tmp/two$world"; mkdir -p "$root"
  two_env "$root"
  app="$root/app"; api="$root/api"
  two_repo "$app" app "$TWO_APP_DEV" "$TWO_APP_PROD" "{\"api\": \"$(identity api)\"}"
  two_repo "$api" api "$TWO_API_DEV" "$TWO_API_PROD" "{\"app\": \"$(identity app)\"}"
  item_in "$app" "$ME" "After: $A ($R_API)"
  prerequisite_plan "$app" "$ME" "- $A in api ($R_API)"
}
holds() {   # holds LABEL: exit 1, one line on stdout that names A
  DIR="$app" run "$ME"; check "$1" "$EXIT_WAITS" "$rc"
  eq "$1: one line" 1 "$(printf '%s\n' "$out" | grep -c .)"; contains "$1: names the id" "$A" "$out"
  eq "$1: stderr" "" "$err"
}
passes() { DIR="$app" silent "$1" "$ME"; }

pair
land_on "$app" "$A"
holds "the same id landed only in this repository"

pair
land_remote api "$TWO_API_DEV" "$A"
passes "landed on the other origin, not fetched there yet"
DIR="$app" silent "landed there, by folder" "$(handoff "$app" "$ME")"
git -C "$app" worktree add -q -b side "${app%/*}/wt/side" "$TWO_APP_DEV"
DIR="${app%/*}/wt/side" silent "landed there, from a linked worktree" "$ME"

pair
land_on "$api" "$A"
land_on "$app" "$A"
holds "landed on the other dev branch here only, never pushed"

pair
land_remote api "$TWO_APP_DEV" "$A"
land_remote api "$TWO_APP_PROD" "$A"
land_on "$app" "$A"
holds "the other repository's branches come from its own agent-kit.json"

pair
release_remote api "$TWO_API_DEV" "$TWO_API_PROD" "$A"
passes "after a release the production branch counts"

pair
release_remote api "$TWO_API_DEV" "$TWO_API_PROD" "$A"
git -C "$(bare_of api)" symbolic-ref HEAD "refs/heads/$TWO_API_PROD"
git -C "$(bare_of api)" branch -q -D "$TWO_API_DEV"
git -C "$api" update-ref -d "refs/remotes/origin/$TWO_API_DEV"
passes "the dev branch is gone after a release"

pair
land_remote api "$TWO_API_DEV" "$A"
item_in "$app" "$ME" "After: $A ($R_API), $B ($R_PAGE)"
item_in "$app" "$B"
DIR="$app" waits "an id outside the section is looked up here" "after $B ($R_PAGE): not on $TWO_APP_DEV yet" "$ME"
land_remote api "$TWO_API_DEV" "$B"
DIR="$app" waits "an id outside the section that landed only there still waits" "after $B ($R_PAGE): not on $TWO_APP_DEV yet" "$ME"
land_on "$app" "$B"
passes "each id landed in its own repository"

pair
land_on "$app" "$A"
rm -rf "$api"
holds "the other repository is not there"

pair
land_on "$app" "$A"
land_remote api "$TWO_API_DEV" "$A"
git -C "$api" remote set-url origin "$(origin_url other)"
git init -q --bare "$(bare_of other)"
git -C "$api" push -q "$(bare_of other)" "$TWO_API_DEV"
holds "the folder has another origin"

pair
land_on "$app" "$A"
land_remote api "$TWO_API_DEV" "$A"
git -C "$api" remote set-url --push origin "$(origin_url other)"
holds "the folder pushes elsewhere"

pair
land_on "$app" "$A"
land_remote api "$TWO_API_DEV" "$A"
git -C "$api" fetch -q origin
mv "$(bare_of api)" "$(bare_of api).gone"
holds "the fetch fails, though the last fetch saw it landed"

pair
land_on "$app" "$A"
adapter "$api" no-such-dev no-such-prod "{}"
holds "the lookup there fails"

pair
land_on "$app" "$A"
prerequisite_plan "$app" "$ME" "- $A in nowhere ($R_API)"
holds "a name that agent-kit.json does not list"

pair
land_remote api "$TWO_API_DEV" "$A"
mkdir -p "${app%/*}/far"
mv "$api" "${app%/*}/far/checkout"
printf '{"repository_paths": {"%s": "%s"}}\n' "$(identity api)" "${app%/*}/far/checkout" >"$AGENT_KIT_SETTINGS"
passes "the machine settings say where the repository lies"

[ "$fails" = 0 ] && echo "may-merge: all tests pass"
[ "$fails" -eq 0 ] || exit 1
exit 0
