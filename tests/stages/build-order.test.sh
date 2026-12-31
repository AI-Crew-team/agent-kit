#!/usr/bin/env bash
# kit/bin/stages/build-order: the one parser of the slice order in a planning handoff.
source "$(dirname "$0")/../lib/lib.sh"
readonly OK=0 BROKEN=1 USAGE=2 NOTHING=3
readonly TOOL="$src/kit/bin/stages/build-order"
readonly ITEM=12
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=test@example.invalid
unset AGENT_KIT_PROJECT
mkdir -p "$HOME"
repo="$tmp/repo"
git init -q -b main "$repo"; cd "$repo" || exit 1
echo '{}' >agent-kit.json; echo private/ >.gitignore
git add -A; git commit -qm 'chore: start'
readonly DIR="$repo/private/features/$ITEM-search"
readonly PLAN="$DIR/planning-handoff.md"
mkdir -p "$DIR"

plan() {   # plan BODY: a handoff whose Build order section holds BODY
  printf 'Spec: approved\n\nItem 12.\n\n## Build order\n\n%s\n' "$1" >"$PLAN"
}
run() {   # run ARGS...: sets out, err and rc
  out="$("$TOOL" "$@" 2>"$tmp/err" </dev/null)"; rc=$?
  err="$(cat "$tmp/err")"
}
row() { printf '%s\t%s\t%s\t%s' "$@"; }   # row ID KIND PREDECESSORS TITLE
same() {   # same LABEL WANT GOT
  [ "$2" = "$3" ] || { printf '  %s: want\n%s\n  got\n%s\n' "$1" "$2" "$3"; fails=$((fails+1)); }
}
listed() {   # listed LABEL BODY WANT: the list parses to exactly these lines
  plan "$2"; run "$ITEM"
  check "$1: exit" "$OK" "$rc"
  same "$1" "$3" "$out"
}
broken() {   # broken LABEL BODY [ARGS...]: exit 1 with one stderr line
  local label="$1"
  plan "$2"; shift 2; run "$ITEM" "$@"
  check "$label: exit" "$BROKEN" "$rc"
}
one_error_line() {   # one_error_line LABEL
  same "$1: stderr lines" 1 "$(printf '%s\n' "$err" | grep -c .)"
  case "$err" in "build-order: "*) ;; *) echo "  $1: stderr does not start 'build-order: ': $err"; fails=$((fails+1)) ;; esac
}

# --- the plain list -----------------------------------------------------------------------------------------------------------
three="$(row 13 filed - 'Import screen')"$'\n'"$(row 14 filed 13 'Export button')"$'\n'"$(row 15 filed 13,14 'Help page')"
listed "three slices in the listed order" \
  $'- 13 Import screen | src/import/ | after nothing\n- 14 Export button | src/export/ | after 13 (uses the parser)\n- 15 Help page | docs/ | after 13 (same file), 14 (needs the button)' "$three"

# every list marker
listed "all list markers" $'- 13 One\n* 14 Two\n+ 15 Three\n1. 16 Four\n2) 17 Five' \
  "$(row 13 filed - One)"$'\n'"$(row 14 filed - Two)"$'\n'"$(row 15 filed - Three)"$'\n'"$(row 16 filed - Four)"$'\n'"$(row 17 filed - Five)"

# marks around the id
listed "marks around the id are stripped" $'- `13` One\n- **14** Two\n- #15 Three\n- [16] Four\n- **#17** Five | after #13 (x)' \
  "$(row 13 filed - One)"$'\n'"$(row 14 filed - Two)"$'\n'"$(row 15 filed - Three)"$'\n'"$(row 16 filed - Four)"$'\n'"$(row 17 filed 13 Five)"

listed "ids with letters and dots, and local slices" $'- ABC-7 Filed one\n- 12.1 (local) Local one\n- 12.2 (local) Local two | after 12.1 (x) and ABC-7 (y)' \
  "$(row ABC-7 filed - 'Filed one')"$'\n'"$(row 12.1 local - 'Local one')"$'\n'"$(row 12.2 local 12.1,ABC-7 'Local two')"

# --- predecessors -------------------------------------------------------------------------------------------------------------
pair="$(row 13 filed - One)"$'\n'"$(row 14 filed - Two)"
both="$pair"$'\n'"$(row 15 filed 13,14 Three)"
head2=$'- 13 One\n- 14 Two\n'
listed "after with a comma" "$head2"'- 15 Three | after 13 (x), 14 (y)' "$both"
listed "after with and" "$head2"'- 15 Three | after 13 (x) and 14 (y)' "$both"
listed "after repeated" "$head2"'- 15 Three | after 13 (x) after 14 (y)' "$both"
listed "reasons are optional" "$head2"'- 15 Three | after 13, 14' "$both"
listed "a # before a predecessor" "$head2"'- 15 Three | after #13 and #14' "$both"
listed "a reason holds commas, the word after and ids, none read as predecessors" \
  "$head2"'- 15 Three | after 13 (reads, after a save, what 14 and 99 wrote)' "$pair"$'\n'"$(row 15 filed 13 Three)"
listed "after nothing, with a reason" $'- 13 One | after nothing (first of all, 99 too)' "$(row 13 filed - One)"

# --- the title ----------------------------------------------------------------------------------------------------------------
listed "the title ends at a pipe" $'- 13 Import screen | src/' "$(row 13 filed - 'Import screen')"
listed "the title ends at a semicolon" $'- 13 Import screen; changes src/' "$(row 13 filed - 'Import screen')"
listed "the title ends at a colon and space" $'- 13 Import screen: src/' "$(row 13 filed - 'Import screen')"
listed "a colon with no space stays" $'- 13 Read a:b pairs' "$(row 13 filed - 'Read a:b pairs')"
listed "the title ends at a files bracket" $'- 13 Import screen (files: src/a, src/b)' "$(row 13 filed - 'Import screen')"
listed "the title ends at the after of a predecessor" $'- 13 One\n- 14 Two after 13 (x)' "$(row 13 filed - One)"$'\n'"$(row 14 filed 13 Two)"
listed "the word after in a title is no predecessor" $'- 13 Retry after a failure' "$(row 13 filed - 'Retry after a failure')"
listed "a title with after and a real predecessor" $'- 13 One\n- 14 Clean up after import after 13 (x)' \
  "$(row 13 filed - One)"$'\n'"$(row 14 filed 13 'Clean up after import')"

# --- a predecessor in a bracket -----------------------------------------------------------------------------------------------
listed "a bracketed after with a listed id" $'- 13 One\n- 14 Two (after 13)' "$(row 13 filed - One)"$'\n'"$(row 14 filed 13 Two)"
listed "a bracketed after with a comma" "$head2"'- 15 Three (after 13, 14)' "$both"
listed "a bracketed after with and" "$head2"'- 15 Three (after 13 and 14)' "$both"
listed "a bracketed after with #" $'- 13 One\n- 14 Two (after #13)' "$(row 13 filed - One)"$'\n'"$(row 14 filed 13 Two)"
listed "the title ends before the bracketed after" $'- 13 One\n- 14 Two (after 13) | src/' \
  "$(row 13 filed - One)"$'\n'"$(row 14 filed 13 Two)"
listed "a bracketed after on a local slice" $'- 12.1 (local) One\n- 12.2 (local) Two (after 12.1)' \
  "$(row 12.1 local - One)"$'\n'"$(row 12.2 local 12.1 Two)"
listed "a bracketed after with no listed id stays title" $'- 13 Retry (after 3 failures)' "$(row 13 filed - 'Retry (after 3 failures)')"
listed "a bracketed after with a word stays title" $'- 13 Clean up (after import)' "$(row 13 filed - 'Clean up (after import)')"
plan $'- 14 Two (after 13)\n- 13 One'
run "$ITEM" --first
same "--first skips a slice with a bracketed after" "$(row 13 filed - One)" "$out"

# --- the shape of the section -------------------------------------------------------------------------------------------------
listed "an indented line belongs to the entry above" $'- 13 One\n- 14 Two | src/\n  after 13 (x)' \
  "$(row 13 filed - One)"$'\n'"$(row 14 filed 13 Two)"
listed "blank lines between entries" $'- 13 One\n\n- 14 Two' "$pair"
listed "the next heading ends the list" $'- 13 One\n- 14 Two\n\n### Parallel sessions\n\n- 13 again\n- 99 Not a slice' "$pair"
listed "a level two heading ends the list" $'- 13 One\n- 14 Two\n## Other\n- 99 Not a slice' "$pair"
printf 'Spec: approved\n\n## Slices\n- 99 Not a slice\n\n## Build order\n- 13 One\n' >"$PLAN"
run "$ITEM"; same "only the Build order section counts" "$(row 13 filed - One)" "$out"

# --- --first ------------------------------------------------------------------------------------------------------------------
plan $'- 14 Two | after 13 (x)\n- 13 One\n- 15 Three'
run "$ITEM" --first
check "--first: exit" "$OK" "$rc"
same "--first: the first slice that comes after nothing" "$(row 13 filed - One)" "$out"

# --- a list that cannot be built ----------------------------------------------------------------------------------------------
broken "an id listed twice" $'- 13 One\n- 13 Again'; one_error_line "an id listed twice"
broken "the same id with and without #" $'- 13 One\n- #13 Again'
broken "a predecessor not in the list" $'- 13 One | after 99 (x)'; one_error_line "a predecessor not in the list"
broken "a cycle of two" $'- 13 One | after 14 (x)\n- 14 Two | after 13 (y)'; one_error_line "a cycle of two"
broken "a cycle of three" $'- 13 One | after 15 (x)\n- 14 Two | after 13 (y)\n- 15 Three | after 14 (z)'
broken "a slice after itself" $'- 13 One | after 13 (x)'
broken "a cycle below a free slice" $'- 13 One\n- 14 Two | after 15 (x)\n- 15 Three | after 14 (y)'
broken "a cycle through bracketed afters" $'- 13 One (after 14)\n- 14 Two (after 13)'
broken "--first on a cycle" $'- 13 One\n- 14 Two | after 14 (x)' --first

# --- nothing to list ----------------------------------------------------------------------------------------------------------
nothing() {   # nothing LABEL ARGS...: exit 3 with nothing on stdout
  local label="$1"; shift
  run "$@"
  check "$label: exit" "$NOTHING" "$rc"
  same "$label: stdout" "" "$out"
}
nothing "no handoff folder" 99
printf 'Spec: approved\n\nNo order here.\n' >"$PLAN"; nothing "no Build order heading" "$ITEM"
plan ""; nothing "a heading with no entry" "$ITEM"
plan $'No slices yet.\n\n## Later\n- 13 One'; nothing "entries only under a later heading" "$ITEM"
nothing "--first with no entry" "$ITEM" --first
rm "$PLAN"; nothing "no planning handoff" "$ITEM"

# --- where it runs ------------------------------------------------------------------------------------------------------------
plan $'- 13 One'
git worktree add -q "$tmp/wt" -b other
out="$(cd "$tmp/wt" && "$TOOL" "$ITEM" </dev/null)"; check "a linked worktree: exit" "$OK" "$?"
same "a linked worktree reads the main folder's handoff" "$(row 13 filed - One)" "$out"
mkdir -p "$tmp/plain"
(cd "$tmp/plain" && GIT_CEILING_DIRECTORIES="$tmp" "$TOOL" "$ITEM" >/dev/null 2>&1 </dev/null); check "outside a project" "$USAGE" "$?"

# --- usage --------------------------------------------------------------------------------------------------------------------
run; check "no arguments" "$USAGE" "$rc"
run "$ITEM" 13; check "two ids" "$USAGE" "$rc"
run "$ITEM" --nope; check "an unknown flag" "$USAGE" "$rc"
run ../x; check "a bad id" "$USAGE" "$rc"
run --first; check "--first with no id" "$USAGE" "$rc"
run -h; check "-h: exit" "$OK" "$rc"; contains "-h names the script" build-order "$out"; contains "-h names --first" --first "$out"

[ "$fails" -eq 0 ] && echo "build-order: all tests pass"
exit "$fails"
