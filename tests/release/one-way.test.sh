#!/usr/bin/env bash
# kit/bin/landing/release-items --one-way: what the release shows the owner before the release word, one line for each listed item
# whose door is one-way, or whose door this machine cannot read. An item that merged without a question must never be missing.
# The last part is the words of /release. Fixture repos, handoff folders and adapters are made up; no network.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly ROOT_UID=0
readonly STEP_LIST=1
readonly STEP_REQUEST=7
readonly DATE=2027-01-02
readonly GAP_SHORT=80 GAP=120 GAP_REST=100 GAP_LONG=200   # how far apart two words of one sentence may stand
readonly WHAT="customer emails cannot be unsent"
readonly WHAT_OTHER="the old column's contents do not come back"
readonly DOOR_ONE="Door: one-way ($WHAT) (fast track, $DATE)"
readonly DOOR_ONE_PLAYTEST="Door: one-way ($WHAT_OTHER) (playtest, $DATE)"
readonly DOOR_ONE_BARE="Door: one-way (playtest, $DATE)"
readonly DOOR_TWO="Door: two-way (a revert is enough) (fast track, $DATE)"
readonly DOOR_GUESS_ONE="Door: one-way (guess: it sends mail, $DATE)"
readonly DOOR_GUESS_TWO="Door: two-way (guess: a label change, $DATE)"
readonly NOT_RECORDED="door not recorded on this machine, read its change request"
readonly ID_MAIL=3
readonly ID_LABEL=4
readonly ID_SLUG=5
readonly ID_NONE=6
readonly ID_SHIPPED=7
readonly ID_GONE=9
readonly ID_PAIR=10
readonly ID_BARE=11
readonly ID_SLICE=8
readonly KEY_ID=ABC-7
tmp="$(mktemp -d)" || exit 1; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
ri="$src/kit/bin/landing/release-items"
lm="$src/kit/bin/landing/landing-message"
readonly ONE_WAY=--one-way

mkrepo() {   # mkrepo DIR: main is production, develop the dev branch
  git init -q -b main "$1"
  git -C "$1" config user.email t@example.com; git -C "$1" config user.name t; git -C "$1" config commit.gpgsign false
  printf 'private/\n' >"$1/.gitignore"; git -C "$1" add -A; git -C "$1" commit -q -m first
  git -C "$1" checkout -q -b develop
}
land() { git -C "$1" commit -q --allow-empty -m "$2"; }   # land REPO MESSAGE (subject, body and trailers in one text)
folder() {   # folder REPO features|shipped DIRNAME LINE...
  local d="$1/private/$2/$3"; shift; shift; shift
  mkdir -p "$d"; printf '%s\n' "$@" >"$d/item.md"
}
run() { out="$( cd "$1" && shift && "$ri" "$ONE_WAY" --dev develop --prod main "$@" 2>"$tmp/err" )"; rc=$?; err="$(cat "$tmp/err")"; }
want() {   # want LABEL WANT-OUTPUT
  check "$1: exit" 0 "$rc"
  [ "$out" = "$2" ] || { echo "  $1: output is not what was wanted"; echo "    got:  $(printf '%s' "$out" | tr '\n' '|')"; echo "    want: $(printf '%s' "$2" | tr '\n' '|')"; fails=$((fails+1)); }
}
line_of() { awk -v p="$1 " 'index($0, p) == 1' <<<"$out"; }
listed() {   # listed LABEL ID ENDING: exactly one line for ID, ending in `: ENDING`
  local l; l="$(line_of "$2")"
  case "$l" in
    *$'\n'*) echo "  $1: more than one line for $2"; fails=$((fails+1)) ;;
    "$2 "*": $3") ;;
    *) echo "  $1: the line for $2 is '$l', want '$2 <title>: $3' (exit $rc, stderr: $err)"; fails=$((fails+1)) ;;
  esac
}
nl() { printf '%s\n' "$@"; }

# --- the door from item.md: one-way and unrecorded items are listed, two-way ones and slices are not --------------------------------
r="$tmp/items"; mkrepo "$r"
folder "$r" features "$ID_MAIL-mail" 'Title: Mail digest' "$DOOR_GUESS_TWO" "$DOOR_ONE" 'One-way effect: production (nothing is sent before the release)'
folder "$r" features "$ID_LABEL-label" 'Title: New label' "$DOOR_GUESS_ONE" "$DOOR_TWO"
folder "$r" features "$ID_SLUG-drop-old-column" 'Size: M' "$DOOR_TWO" "$DOOR_ONE_PLAYTEST"
folder "$r" features "$ID_NONE-guess-only" 'Title: Guess only' "$DOOR_GUESS_TWO"
folder "$r" features "$ID_BARE-bare" 'Title: No reason' "$DOOR_ONE_BARE"
folder "$r" features "$ID_SLICE-slice" 'Title: A slice' "$DOOR_ONE"
printf 'Slices: %s\n' "$ID_SLICE" >"$r/private/features/$ID_MAIL-mail/playtest-handoff.md"
land "$r" "feat: mail digest"$'\n\n'"Refs: #$ID_MAIL, #$ID_SLICE"
land "$r" "feat: new label"$'\n\n'"Refs: #$ID_LABEL"
land "$r" "feat: drop a column"$'\n\n'"Refs: #$ID_SLUG"
land "$r" "feat: only guessed"$'\n\n'"Refs: #$ID_NONE"
run "$r"
check "items: exit" 0 "$rc"
want "one-way and unrecorded items in landing order" "$(nl "$ID_MAIL Mail digest: $WHAT" "$ID_SLUG drop-old-column: $WHAT_OTHER" "$ID_NONE Guess only: $NOT_RECORDED")"
lacks "a slice never appears" "A slice" "$out"
lacks "a two-way item is left out" "New label" "$out"
land "$r" "feat: a one-way door with no reason"$'\n\n'"Refs: #$ID_BARE"
run "$r"
case "$(line_of "$ID_BARE")" in "$ID_BARE No reason: "?*) ;; *) echo "  a one-way door with no reason: the item is missing: '$out'"; fails=$((fails+1)) ;; esac

# every item two-way: nothing; nothing landed: nothing
r="$tmp/two"; mkrepo "$r"
run "$r"; want "nothing landed" ""
folder "$r" features "$ID_LABEL-label" 'Title: New label' "$DOOR_TWO"
land "$r" "feat: new label"$'\n\n'"Refs: #$ID_LABEL"
run "$r"; want "only two-way items" ""

# --- shipped/, and no folder at all ---------------------------------------------------------------------------------------------------
r="$tmp/shipped"; mkrepo "$r"
folder "$r" shipped "$ID_SHIPPED-archived" 'Title: Archived' "$DOOR_ONE"
land "$r" "feat: archived"$'\n\n'"Refs: #$ID_SHIPPED"
run "$r"; listed "item.md under shipped/" "$ID_SHIPPED" "$WHAT"
land "$r" "feat: no record"$'\n\n'"Refs: #$ID_GONE"
run "$r"; listed "no folder and nothing in the commit" "$ID_GONE" "$NOT_RECORDED"
# words in the body that are no door must not hide the item
r="$tmp/words"; mkrepo "$r"
land "$r" "feat: two-way sync"$'\n\n'"Calendars now sync two-way. Two-way edits are kept."$'\n\n'"Refs: #$ID_GONE"
run "$r"; listed "two-way in the prose is no door" "$ID_GONE" "$NOT_RECORDED"

# --- the folder is gone: the landing commit's text, as landing-message writes it ------------------------------------------------------
compose() {   # compose ID DESCRIPTION: the squash message of a change request with that description
  printf 'feat: add the digest\n\n%s\n' "$2" >"$tmp/request.txt"
  "$lm" --file "$tmp/request.txt" --item "$1"
}
desc() { printf '## Why\n\nPeople miss news.\n\n## What changes\n\n- A digest is sent.\n\n## Can it be undone\n\n%s\n\n## How to check it\n\nWait.' "$1"; }
r="$tmp/commit"; mkrepo "$r"
msg="$(compose "$ID_GONE" "$(desc "One-way ($WHAT)")")" || { echo "  landing-message refused the one-way description"; fails=$((fails+1)); }
land "$r" "$msg"
run "$r"; listed "from the message landing-message composes" "$ID_GONE" "$WHAT"
msg="$(compose "$ID_PAIR" "## Can it be undone"$'\n\n'"One-way ($WHAT_OTHER)")"
land "$r" "$msg"
run "$r"; listed "a description with only that section" "$ID_PAIR" "$WHAT_OTHER"
# a follow-up commit for the same item says nothing about the door: the one that does still counts
land "$r" "fix: follow-up"$'\n\n'"Refs: #$ID_GONE"
run "$r"; listed "a later commit with no door text" "$ID_GONE" "$WHAT"
# a squash behind a merge commit
git -C "$r" checkout -q -b feat/key develop
land "$r" "feat: keyed ($KEY_ID)"$'\n\n'"One-way ($WHAT)"$'\n\n'"Refs: $KEY_ID"
git -C "$r" checkout -q develop; git -C "$r" merge -q --no-ff -m "Merge branch 'feat/key' into 'develop'" feat/key
run "$r"; listed "the squash behind a merge commit" "$KEY_ID" "$WHAT"
# the folder is there and holds no final door: the commit's text is read
folder "$r" features "$ID_GONE-digest" 'Title: Digest' "$DOOR_GUESS_TWO"
run "$r"; listed "a folder with only a guess" "$ID_GONE" "$WHAT"
if [ "$(id -u)" -ne "$ROOT_UID" ]; then
  folder "$r" features "$ID_SHIPPED-closed" 'Title: Closed' "$DOOR_TWO"
  chmod a-r "$r/private/features/$ID_SHIPPED-closed/item.md"
  land "$r" "feat: unreadable record"$'\n\n'"Refs: #$ID_SHIPPED"
  run "$r"; listed "an unreadable item.md" "$ID_SHIPPED" "$NOT_RECORDED"
fi

# --- exit codes are those of release-items --------------------------------------------------------------------------------------------
r="$tmp/dup"; mkrepo "$r"
folder "$r" features "$ID_MAIL-a" "$DOOR_ONE"; folder "$r" features "$ID_MAIL-b" "$DOOR_TWO"
land "$r" "feat: twice"$'\n\n'"Refs: #$ID_MAIL"
run "$r"; check "two folders for one id" "$EXIT_USAGE" "$rc"
contains "two folders: the message names the id" "$ID_MAIL" "$err"
run "$r" --dev no-such-branch; check "a ref that is no commit" "$EXIT_USAGE" "$rc"
contains "a bad ref is named" "no-such-branch" "$err"
run "$r" --bogus; check "an unknown option" "$EXIT_USAGE" "$rc"
contains "the unknown option is the other one, not $ONE_WAY" "--bogus" "$err"
out="$( cd "$tmp" && "$ri" "$ONE_WAY" 2>/dev/null )"; rc=$?; check "outside a git worktree" "$EXIT_USAGE" "$rc"
contains "--help names $ONE_WAY" "$ONE_WAY" "$("$ri" --help 2>&1)"

# --- the release skill ----------------------------------------------------------------------------------------------------------------
skill="$src/kit/skills/release/SKILL.md"
step() { awk -v n="$1" '/^## Steps/ { on = 1 } on && $0 ~ "^" n "\\. " { print; exit }' "$skill"; }
has() { grep -Eiq -- "$2" <<<"$3" || { echo "  $1: no match for /$2/"; fails=$((fails+1)); }; }
readonly COMMAND='release-items --one-way'
readonly LABEL='**Cannot be undone**'
readonly ASKS='**Needs your answer**'
s1="$(step "$STEP_LIST")"; s7="$(step "$STEP_REQUEST")"
contains "step 1 runs the command" "$COMMAND" "$s1"
contains "step 7 names the command" "$COMMAND" "$s7"
contains "step 7 has the label" "$LABEL" "$s7"
has "step 7: none when empty" "cannot be undone\\*\\*.{0,${GAP_LONG}}none" "$s7"
has "step 7: a failure of the command stops the release" "(one-way|cannot be undone).{0,${GAP_LONG}}.{0,${GAP_REST}}(fail|non-zero).{0,${GAP_SHORT}}stop|(fail|non-zero)[^.]{0,${GAP}}(one-way|cannot be undone)[^.]{0,${GAP}}stop" "$s7"
has "step 7: the release request's description holds the same lines" "description.{0,${GAP_LONG}}(cannot be undone|--one-way|same lines)|(cannot be undone|--one-way|same lines).{0,${GAP_LONG}}description" "$s7"
# the lines are shown before the owner is asked for the word
before="${s7%%"$ASKS"*}"
contains "step 7: the label comes before the question" "$LABEL" "$before"

exit "$fails"
