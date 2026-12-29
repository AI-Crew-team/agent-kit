#!/usr/bin/env bash
# kit/bin/gates/spec-approved N: exit 0 when the handoff folder <private_dir>/features/N-*/ in the main worktree has a
# planning-handoff.md whose first line is exactly `Spec: approved`; 1 (one line why) when not; 2 on bad input.
# Fixture repo, folders and adapter are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_USAGE=2
readonly SPEC_APPROVED=12
readonly SPEC_NO_NEWLINE=13
readonly SPEC_MORE_LINES=14
readonly SPEC_DRAFT=20
readonly SPEC_SECOND_LINE=21
readonly SPEC_LOWER=22
readonly SPEC_SUFFIX=23
readonly SPEC_PREFIX=24
readonly SPEC_EMPTY=25
readonly SPEC_BLANK_FIRST=26
readonly SPEC_NO_FILE=27
readonly SPEC_NO_FOLDER=99
readonly SPEC_LONGER=123
readonly SPEC_OTHER_NUMBER=5
readonly SPEC_TAIL_DIGIT=3
readonly SPEC_SHORT=7
readonly SPEC_DOUBLED=77
readonly SPEC_NO_DASH=88
readonly SPEC_OLD_ONLY=150
readonly SPEC_BOTH=154
readonly SPEC_NEITHER=155
readonly SPEC_TWINS=30
readonly SPEC_LINKED_ONLY=40
readonly SPEC_CUSTOM=50
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
sa="$src/kit/bin/gates/spec-approved"

repo="$tmp/repo"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t; git -C "$repo" config commit.gpgsign false
echo one >"$repo/f"; git -C "$repo" add f; git -C "$repo" commit -q -m first
feat="$repo/private/features"; mkdir -p "$feat"

run() { ( cd "${DIR:-$repo}" && "$sa" "$@" 2>&1 ); }   # run ARGS...; DIR=... to run elsewhere
oneline() {   # oneline LABEL OUTPUT: exactly one non-empty line
  [ -n "$2" ] && [ "$(printf '%s\n' "$2" | wc -l | tr -d ' ')" = 1 ] || { echo "  $1: expected one line, got: ${2:-nothing}"; fails=$((fails+1)); }
}
folder() { mkdir -p "$feat/$1"; }                                       # folder NAME
spec() { folder "$1"; printf '%s' "$2" >"$feat/$1/planning-handoff.md"; }   # spec NAME CONTENT (written as is)

# --- exit 0: first line is exactly `Spec: approved` ------------------------------------------------------------------------------
spec "$SPEC_APPROVED-gate-scripts" $'Spec: approved\nThe rest of the handoff.\n'
out="$(run "$SPEC_APPROVED")"; rc=$?; check "approved" 0 "$rc"
spec "$SPEC_NO_NEWLINE-no-newline" 'Spec: approved'
out="$(run "$SPEC_NO_NEWLINE")"; rc=$?; check "approved, file ends without a newline" 0 "$rc"
spec "$SPEC_MORE_LINES-more-lines" $'Spec: approved\nSpec: in progress\n'
out="$(run "$SPEC_MORE_LINES")"; rc=$?; check "approved first line, other lines do not matter" 0 "$rc"

# --- exit 1, one line why -----------------------------------------------------------------------------------------------------------
spec "$SPEC_DRAFT-draft" $'Spec: in progress\nnotes\n'
out="$(run "$SPEC_DRAFT")"; rc=$?; check "in progress" 1 "$rc"; oneline "in progress" "$out"
spec "$SPEC_SECOND_LINE-second-line" $'# Handoff\nSpec: approved\n'
out="$(run "$SPEC_SECOND_LINE")"; rc=$?; check "approved on the second line only" 1 "$rc"; oneline "second line" "$out"
spec "$SPEC_LOWER-lower" $'spec: approved\n'
out="$(run "$SPEC_LOWER")"; rc=$?; check "wrong case" 1 "$rc"; oneline "wrong case" "$out"
spec "$SPEC_SUFFIX-suffix" $'Spec: approved later\n'
out="$(run "$SPEC_SUFFIX")"; rc=$?; check "text after approved" 1 "$rc"; oneline "suffix" "$out"
spec "$SPEC_PREFIX-prefix" $'**Spec: approved**\n'
out="$(run "$SPEC_PREFIX")"; rc=$?; check "Markdown marks" 1 "$rc"; oneline "marks" "$out"
spec "$SPEC_EMPTY-empty" ''
out="$(run "$SPEC_EMPTY")"; rc=$?; check "empty file" 1 "$rc"; oneline "empty file" "$out"
spec "$SPEC_BLANK_FIRST-blank-first" $'\nSpec: approved\n'
out="$(run "$SPEC_BLANK_FIRST")"; rc=$?; check "blank first line" 1 "$rc"; oneline "blank first line" "$out"
folder "$SPEC_NO_FILE-no-file"
out="$(run "$SPEC_NO_FILE")"; rc=$?; check "folder without planning-handoff.md" 1 "$rc"; oneline "no file" "$out"
contains "missing file named" "planning-handoff.md" "$out"
out="$(run "$SPEC_NO_FOLDER")"; rc=$?; check "no folder matches" 1 "$rc"; oneline "no folder" "$out"

# --- N must be followed by `-`: 12 never matches 123-x ---------------------------------------------------------------------------------
spec "$SPEC_LONGER-other" $'Spec: approved\n'
spec "$SPEC_OTHER_NUMBER-x" $'Spec: approved\n'
out="$(run 1)"; rc=$?; check "1 does not match 12-... or 123-..." 1 "$rc"
out="$(run "$SPEC_TAIL_DIGIT")"; rc=$?; check "3 does not match 123-x (suffix of a number)" 1 "$rc"
out="$(run "$SPEC_APPROVED")"; rc=$?; check "12 still finds only 12-gate-scripts, not 123-other" 0 "$rc"
spec "$SPEC_SHORT-only" $'Spec: in progress\n'; spec "$SPEC_DOUBLED-approved" $'Spec: approved\n'
out="$(run "$SPEC_SHORT")"; rc=$?; check "$SPEC_SHORT reads $SPEC_SHORT-only, never $SPEC_DOUBLED-approved" 1 "$rc"
mkdir -p "$feat/$SPEC_NO_DASH"; printf 'Spec: approved\n' >"$feat/$SPEC_NO_DASH/planning-handoff.md"
out="$(run "$SPEC_NO_DASH")"; rc=$?; check "a folder named just 88 (no dash) does not match" 1 "$rc"

# --- the old file name is gone: storyboard-handoff.md is no longer read ------------------------------------------------------
old() { folder "$1"; printf '%s' "$2" >"$feat/$1/storyboard-handoff.md"; }   # old NAME CONTENT: a folder with only the old file name
old "$SPEC_OLD_ONLY-old-approved" $'Spec: approved\nThe rest.\n'
out="$(run "$SPEC_OLD_ONLY")"; rc=$?; check "only storyboard-handoff.md, approved: not found" 1 "$rc"; oneline "old file only" "$out"
contains "old file only: names the new file" "planning-handoff.md" "$out"; lacks "old file only: does not send the reader to the old name" "storyboard-handoff" "$out"
spec "$SPEC_BOTH-both" $'Spec: in progress\n'; printf 'Spec: approved\n' >"$feat/$SPEC_BOTH-both/storyboard-handoff.md"
out="$(run "$SPEC_BOTH")"; rc=$?; check "both file names, the new one is in progress: the new one decides" 1 "$rc"; oneline "new file decides" "$out"
contains "the new file is the one named" "planning-handoff.md" "$out"
folder "$SPEC_NEITHER-neither"
out="$(run "$SPEC_NEITHER")"; rc=$?; check "neither file name" 1 "$rc"; contains "names the new file" "planning-handoff.md" "$out"

# --- exit 2: usage, several folders, not a git worktree ---------------------------------------------------------------------------
out="$(run)"; rc=$?; check "no argument" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  no argument: no message"; fails=$((fails+1)); }
out="$(run "$SPEC_APPROVED" "$SPEC_NO_NEWLINE")"; rc=$?; check "two arguments" "$EXIT_USAGE" "$rc"
out="$(run "")"; rc=$?; check "empty argument" "$EXIT_USAGE" "$rc"
spec "$SPEC_TWINS-a" $'Spec: approved\n'; spec "$SPEC_TWINS-b" $'Spec: approved\n'
out="$(run "$SPEC_TWINS")"; rc=$?; check "two folders match 30-*" "$EXIT_USAGE" "$rc"
contains "names a folder" "$SPEC_TWINS-a" "$out"; contains "names the other folder" "$SPEC_TWINS-b" "$out"
out="$(DIR="$tmp" run "$SPEC_APPROVED")"; rc=$?; check "not in a git worktree" "$EXIT_USAGE" "$rc"; [ -n "$out" ] || { echo "  not a worktree: no message"; fails=$((fails+1)); }

# --- where the folder is: the main worktree, whatever the cwd ------------------------------------------------------------------
mkdir -p "$repo/sub/dir"
out="$(DIR="$repo/sub/dir" run "$SPEC_APPROVED")"; rc=$?; check "run from a subfolder" 0 "$rc"
git -C "$repo" worktree add -q --detach "$tmp/wt" HEAD
[ ! -e "$tmp/wt/private" ] || { echo "  fixture: linked worktree has its own private folder"; fails=$((fails+1)); }
out="$(DIR="$tmp/wt" run "$SPEC_APPROVED")"; rc=$?; check "linked worktree reads the main worktree's folder" 0 "$rc"
out="$(DIR="$tmp/wt" run "$SPEC_DRAFT")"; rc=$?; check "linked worktree, in progress" 1 "$rc"
mkdir -p "$tmp/wt/private/features/$SPEC_LINKED_ONLY-local"; printf 'Spec: approved\n' >"$tmp/wt/private/features/$SPEC_LINKED_ONLY-local/planning-handoff.md"
out="$(DIR="$tmp/wt" run "$SPEC_LINKED_ONLY")"; rc=$?; check "a folder inside the linked worktree is not read" 1 "$rc"

# --- private_dir from the adapter ---------------------------------------------------------------------------------------------------
mkdir -p "$repo/docs/handoffs/features/$SPEC_CUSTOM-custom"; printf 'Spec: approved\n' >"$repo/docs/handoffs/features/$SPEC_CUSTOM-custom/planning-handoff.md"
out="$(run "$SPEC_CUSTOM")"; rc=$?; check "custom folder, no adapter: default private/ has no 50-*" 1 "$rc"
printf '{"private_dir": "docs/handoffs"}\n' >"$tmp/adapter.json"; export AGENT_KIT_PROJECT="$tmp/adapter.json"
out="$(run "$SPEC_CUSTOM")"; rc=$?; check "private_dir from the adapter" 0 "$rc"
out="$(DIR="$tmp/wt" run "$SPEC_CUSTOM")"; rc=$?; check "private_dir from the adapter, linked worktree" 0 "$rc"
out="$(run "$SPEC_APPROVED")"; rc=$?; check "with private_dir set, private/features is not read" 1 "$rc"
printf '{"check": "true"}\n' >"$tmp/adapter.json"
out="$(run "$SPEC_APPROVED")"; rc=$?; check "adapter without private_dir: default private" 0 "$rc"

# --- missing jq is exit 2 (an adapter is present, so the script has a reason to need jq) ------------------------------------
nojq="$tmp/nojq"; nojq_bin "$nojq"
out="$(cd "$repo" && PATH="$nojq" "$sa" "$SPEC_APPROVED" 2>&1)"; rc=$?; check "jq missing" "$EXIT_USAGE" "$rc"
contains "jq missing says jq" "jq" "$out"

exit "$fails"
