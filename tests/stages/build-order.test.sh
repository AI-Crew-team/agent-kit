#!/usr/bin/env bash
# kit/bin/stages/build-order: the one parser of the slice order in a planning handoff.
source "$(dirname "$0")/../lib/lib.sh"
readonly OK=0 BROKEN=1 USAGE=2 NOTHING=3
readonly TOOL="$src/kit/bin/stages/build-order"
readonly ITEM=12 TWO=2 THREE=3
readonly SL_A=13 SL_B=14 SL_C=15 SL_D=16 SL_E=17 SL_ABSENT=99   # ids in the lists
readonly LOCAL_A=$ITEM.1 LOCAL_B=$ITEM.2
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
  plan "$2"; shift ${TWO}; run "$ITEM" "$@"
  check "$label: exit" "$BROKEN" "$rc"
}
one_error_line() {   # one_error_line LABEL
  same "$1: stderr lines" 1 "$(printf '%s\n' "$err" | grep -c .)"
  case "$err" in "build-order: "*) ;; *) echo "  $1: stderr does not start 'build-order: ': $err"; fails=$((fails+1)) ;; esac
}

# --- the plain list -----------------------------------------------------------------------------------------------------------
three="$(row ${SL_A} filed - 'Import screen')"$'\n'"$(row ${SL_B} filed ${SL_A} 'Export button')"$'\n'"$(row ${SL_C} filed ${SL_A},${SL_B} 'Help page')"
listed "three slices in the listed order" \
  "- ${SL_A} Import screen | src/import/ | after nothing"$'\n'"- ${SL_B} Export button | src/export/ | after ${SL_A} (uses the parser)"$'\n'"- ${SL_C} Help page | docs/ | after ${SL_A} (same file), ${SL_B} (needs the button)" "$three"

# every list marker
listed "all list markers" "- ${SL_A} One"$'\n'"* ${SL_B} Two"$'\n'"+ ${SL_C} Three"$'\n'"1. ${SL_D} Four"$'\n'"2) ${SL_E} Five" \
  "$(row ${SL_A} filed - One)"$'\n'"$(row ${SL_B} filed - Two)"$'\n'"$(row ${SL_C} filed - Three)"$'\n'"$(row ${SL_D} filed - Four)"$'\n'"$(row ${SL_E} filed - Five)"

# marks around the id
listed "marks around the id are stripped" "- \`${SL_A}\` One"$'\n'"- **${SL_B}** Two"$'\n'"- #${SL_C} Three"$'\n'"- [${SL_D}] Four"$'\n'"- **#${SL_E}** Five | after #${SL_A} (x)" \
  "$(row ${SL_A} filed - One)"$'\n'"$(row ${SL_B} filed - Two)"$'\n'"$(row ${SL_C} filed - Three)"$'\n'"$(row ${SL_D} filed - Four)"$'\n'"$(row ${SL_E} filed ${SL_A} Five)"

listed "ids with letters and dots, and local slices" "- ABC-7 Filed one"$'\n'"- ${LOCAL_A} (local) Local one"$'\n'"- ${LOCAL_B} (local) Local two | after ${LOCAL_A} (x) and ABC-7 (y)" \
  "$(row ABC-7 filed - 'Filed one')"$'\n'"$(row ${LOCAL_A} local - 'Local one')"$'\n'"$(row ${LOCAL_B} local ${LOCAL_A},ABC-7 'Local two')"

# --- predecessors -------------------------------------------------------------------------------------------------------------
pair="$(row ${SL_A} filed - One)"$'\n'"$(row ${SL_B} filed - Two)"
both="$pair"$'\n'"$(row ${SL_C} filed ${SL_A},${SL_B} Three)"
head2="- ${SL_A} One"$'\n'"- ${SL_B} Two"$'\n'
listed "after with a comma" "$head2""- ${SL_C} Three | after ${SL_A} (x), ${SL_B} (y)" "$both"
listed "after with and" "$head2""- ${SL_C} Three | after ${SL_A} (x) and ${SL_B} (y)" "$both"
listed "after repeated" "$head2""- ${SL_C} Three | after ${SL_A} (x) after ${SL_B} (y)" "$both"
listed "reasons are optional" "$head2""- ${SL_C} Three | after ${SL_A}, ${SL_B}" "$both"
listed "a # before a predecessor" "$head2""- ${SL_C} Three | after #${SL_A} and #${SL_B}" "$both"
listed "a reason holds commas, the word after and ids, none read as predecessors" \
  "$head2""- ${SL_C} Three | after ${SL_A} (reads, after a save, what ${SL_B} and ${SL_ABSENT} wrote)" "$pair"$'\n'"$(row ${SL_C} filed ${SL_A} Three)"
listed "after nothing, with a reason" "- ${SL_A} One | after nothing (first of all, ${SL_ABSENT} too)" "$(row ${SL_A} filed - One)"

# --- the title ----------------------------------------------------------------------------------------------------------------
listed "the title ends at a pipe" "- ${SL_A} Import screen | src/" "$(row ${SL_A} filed - 'Import screen')"
listed "the title ends at a semicolon" "- ${SL_A} Import screen; changes src/" "$(row ${SL_A} filed - 'Import screen')"
listed "the title ends at a colon and space" "- ${SL_A} Import screen: src/" "$(row ${SL_A} filed - 'Import screen')"
listed "a colon with no space stays" "- ${SL_A} Read a:b pairs" "$(row ${SL_A} filed - 'Read a:b pairs')"
listed "the title ends at a files bracket" "- ${SL_A} Import screen (files: src/a, src/b)" "$(row ${SL_A} filed - 'Import screen')"
listed "the title ends at the after of a predecessor" "- ${SL_A} One"$'\n'"- ${SL_B} Two after ${SL_A} (x)" "$(row ${SL_A} filed - One)"$'\n'"$(row ${SL_B} filed ${SL_A} Two)"
listed "the word after in a title is no predecessor" "- ${SL_A} Retry after a failure" "$(row ${SL_A} filed - 'Retry after a failure')"
listed "a title with after and a real predecessor" "- ${SL_A} One"$'\n'"- ${SL_B} Clean up after import after ${SL_A} (x)" \
  "$(row ${SL_A} filed - One)"$'\n'"$(row ${SL_B} filed ${SL_A} 'Clean up after import')"

# --- a predecessor in a bracket -----------------------------------------------------------------------------------------------
listed "a bracketed after with a listed id" "- ${SL_A} One"$'\n'"- ${SL_B} Two (after ${SL_A})" "$(row ${SL_A} filed - One)"$'\n'"$(row ${SL_B} filed ${SL_A} Two)"
listed "a bracketed after with a comma" "$head2""- ${SL_C} Three (after ${SL_A}, ${SL_B})" "$both"
listed "a bracketed after with and" "$head2""- ${SL_C} Three (after ${SL_A} and ${SL_B})" "$both"
listed "a bracketed after with #" "- ${SL_A} One"$'\n'"- ${SL_B} Two (after #${SL_A})" "$(row ${SL_A} filed - One)"$'\n'"$(row ${SL_B} filed ${SL_A} Two)"
listed "the title ends before the bracketed after" "- ${SL_A} One"$'\n'"- ${SL_B} Two (after ${SL_A}) | src/" \
  "$(row ${SL_A} filed - One)"$'\n'"$(row ${SL_B} filed ${SL_A} Two)"
listed "a bracketed after on a local slice" "- ${LOCAL_A} (local) One"$'\n'"- ${LOCAL_B} (local) Two (after ${LOCAL_A})" \
  "$(row ${LOCAL_A} local - One)"$'\n'"$(row ${LOCAL_B} local ${LOCAL_A} Two)"
listed "a bracketed after with no listed id stays title" "- ${SL_A} Retry (after ${THREE} failures)" "$(row ${SL_A} filed - "Retry (after ${THREE} failures)")"
listed "a bracketed after with a word stays title" "- ${SL_A} Clean up (after import)" "$(row ${SL_A} filed - 'Clean up (after import)')"
plan "- ${SL_B} Two (after ${SL_A})"$'\n'"- ${SL_A} One"
run "$ITEM" --first
same "--first skips a slice with a bracketed after" "$(row ${SL_A} filed - One)" "$out"

# --- the shape of the section -------------------------------------------------------------------------------------------------
listed "an indented line belongs to the entry above" "- ${SL_A} One"$'\n'"- ${SL_B} Two | src/"$'\n'"  after ${SL_A} (x)" \
  "$(row ${SL_A} filed - One)"$'\n'"$(row ${SL_B} filed ${SL_A} Two)"
listed "blank lines between entries" "- ${SL_A} One"$'\n\n'"- ${SL_B} Two" "$pair"
listed "the next heading ends the list" "- ${SL_A} One"$'\n'"- ${SL_B} Two"$'\n\n'"### Parallel sessions"$'\n\n'"- ${SL_A} again"$'\n'"- ${SL_ABSENT} Not a slice" "$pair"
listed "a level two heading ends the list" "- ${SL_A} One"$'\n'"- ${SL_B} Two"$'\n'"## Other"$'\n'"- ${SL_ABSENT} Not a slice" "$pair"
printf "Spec: approved\\n\\n## Slices\\n- ${SL_ABSENT} Not a slice\\n\\n## Build order\\n- ${SL_A} One\\n" >"$PLAN"
run "$ITEM"; same "only the Build order section counts" "$(row ${SL_A} filed - One)" "$out"

# --- --first ------------------------------------------------------------------------------------------------------------------
plan "- ${SL_B} Two | after ${SL_A} (x)"$'\n'"- ${SL_A} One"$'\n'"- ${SL_C} Three"
run "$ITEM" --first
check "--first: exit" "$OK" "$rc"
same "--first: the first slice that comes after nothing" "$(row ${SL_A} filed - One)" "$out"

# --- a list that cannot be built ----------------------------------------------------------------------------------------------
broken "an id listed twice" "- ${SL_A} One"$'\n'"- ${SL_A} Again"; one_error_line "an id listed twice"
broken "the same id with and without #" "- ${SL_A} One"$'\n'"- #${SL_A} Again"
broken "a predecessor not in the list" "- ${SL_A} One | after ${SL_ABSENT} (x)"; one_error_line "a predecessor not in the list"
broken "a cycle of two" "- ${SL_A} One | after ${SL_B} (x)"$'\n'"- ${SL_B} Two | after ${SL_A} (y)"; one_error_line "a cycle of two"
broken "a cycle of three" "- ${SL_A} One | after ${SL_C} (x)"$'\n'"- ${SL_B} Two | after ${SL_A} (y)"$'\n'"- ${SL_C} Three | after ${SL_B} (z)"
broken "a slice after itself" "- ${SL_A} One | after ${SL_A} (x)"
broken "a cycle below a free slice" "- ${SL_A} One"$'\n'"- ${SL_B} Two | after ${SL_C} (x)"$'\n'"- ${SL_C} Three | after ${SL_B} (y)"
broken "a cycle through bracketed afters" "- ${SL_A} One (after ${SL_B})"$'\n'"- ${SL_B} Two (after ${SL_A})"
broken "--first on a cycle" "- ${SL_A} One"$'\n'"- ${SL_B} Two | after ${SL_B} (x)" --first

# --- nothing to list ----------------------------------------------------------------------------------------------------------
nothing() {   # nothing LABEL ARGS...: exit 3 with nothing on stdout
  local label="$1"; shift
  run "$@"
  check "$label: exit" "$NOTHING" "$rc"
  same "$label: stdout" "" "$out"
}
nothing "no handoff folder" ${SL_ABSENT}
printf 'Spec: approved\n\nNo order here.\n' >"$PLAN"; nothing "no Build order heading" "$ITEM"
plan ""; nothing "a heading with no entry" "$ITEM"
plan "No slices yet."$'\n\n'"## Later"$'\n'"- ${SL_A} One"; nothing "entries only under a later heading" "$ITEM"
nothing "--first with no entry" "$ITEM" --first
rm "$PLAN"; nothing "no planning handoff" "$ITEM"

# --- where it runs ------------------------------------------------------------------------------------------------------------
plan "- ${SL_A} One"
git worktree add -q "$tmp/wt" -b other
out="$(cd "$tmp/wt" && "$TOOL" "$ITEM" </dev/null)"; check "a linked worktree: exit" "$OK" "$?"
same "a linked worktree reads the main folder's handoff" "$(row ${SL_A} filed - One)" "$out"
mkdir -p "$tmp/plain"
(cd "$tmp/plain" && GIT_CEILING_DIRECTORIES="$tmp" "$TOOL" "$ITEM" >/dev/null 2>&1 </dev/null); check "outside a project" "$USAGE" "$?"

# --- usage --------------------------------------------------------------------------------------------------------------------
run; check "no arguments" "$USAGE" "$rc"
run "$ITEM" ${SL_A}; check "two ids" "$USAGE" "$rc"
run "$ITEM" --nope; check "an unknown flag" "$USAGE" "$rc"
run ../x; check "a bad id" "$USAGE" "$rc"
run --first; check "--first with no id" "$USAGE" "$rc"
run -h; check "-h: exit" "$OK" "$rc"; contains "-h names the script" build-order "$out"; contains "-h names --first" --first "$out"

[ "$fails" -eq 0 ] && echo "build-order: all tests pass"
exit "$fails"
