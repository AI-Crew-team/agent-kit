#!/usr/bin/env bash
# kit/project-checks/code/folder-structure.sh: a project with an agent-kit.json and tracked source must run
# check-structure.sh, from a file that really runs things or from the adapter's check, and name a structure profile for
# each part. Exit codes as kit/project-checks/README.md: 0 done, 1 missing (the message gives the lines, the baseline
# step last), 2 does not apply. Folders are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_DONE=0 EXIT_MISSING=1 EXIT_NOT_APPLICABLE=2
readonly NAME=folder-structure
readonly SCRIPT=scripts/structure/check-structure.sh PRIVATE_SCRIPT=private/scripts/structure/check-structure.sh
readonly CALL="bash $SCRIPT" PRIVATE_CALL="bash $PRIVATE_SCRIPT"
readonly ADAPTER=agent-kit.json PRIVATE_ADAPTER=private/agent-kit.json
readonly FLAT='{"layout":{"profile":"scripts"}}'
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "${tmp:?}"' EXIT
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
printf '[user]\n\tname = T\n\temail = t@example.com\n[init]\n\tdefaultBranch = main\n' >"$tmp/gitconfig"
check_file="$src/kit/project-checks/code/$NAME.sh"
[ -f "$check_file" ] || { echo "  kit/project-checks/code/$NAME.sh is missing"; fails=$((fails+1)); }

p="$tmp/p"
fresh() { rm -rf "${p:?}"; mkdir -p "$p"; git -C "$p" init -q; printf 'private/\n' >"$p/.gitignore"; }
put() { local path="$1"; shift; mkdir -p "$(dirname "$p/$path")"; printf '%s\n' "$@" >"$p/$path"; }
# base [ADAPTER_JSON]: a project with source, a committed adapter and the copied wrapper
base() { fresh; put src/app.sh 'echo'; put "$ADAPTER" "${1:-$FLAT}"; put "$SCRIPT" '# the copied wrapper'; }
# private_base [ADAPTER_JSON]: the same in the private layout
private_base() { fresh; put src/app.sh 'echo'; put "$PRIVATE_ADAPTER" "${1:-$FLAT}"; put "$PRIVATE_SCRIPT" '# the copied wrapper'; }
run() { git -C "$p" add -A; out="$(bash "$check_file" "$p" 2>/dev/null)"; rc=$?; }
want() { run; check "$1" "$2" "$rc"; }
matches() { grep -qE -- "$2" <<<"$3" || { echo "  $1: nothing matches '$2' in: $3"; fails=$((fails+1)); }; }
# with_check CHECK_COMMAND [JSON]: the adapter's JSON with that check
with_check() { jq -cn --arg c "$1" --argjson base "${2:-$FLAT}" '$base + {check: $c}'; }

# --- does not apply ----------------------------------------------------------------------------------------------------------
fresh; want "an empty folder" "$EXIT_NOT_APPLICABLE"
fresh; put src/app.sh 'echo'; want "source and no agent-kit.json" "$EXIT_NOT_APPLICABLE"
fresh; put README.md '# x'; put "$ADAPTER" "$FLAT"; want "an agent-kit.json and no source" "$EXIT_NOT_APPLICABLE"

# --- applies, and nothing runs it --------------------------------------------------------------------------------------------
base; want "nothing calls it" "$EXIT_MISSING"
private_base; want "private layout, nothing calls it" "$EXIT_MISSING"
fresh; put src/app.sh 'echo'; put "$ADAPTER" "$(with_check "$CALL")"; want "the script is not there" "$EXIT_MISSING"
# unwired LABEL FILE TEXT...
unwired() { local label="$1" file="$2"; shift; shift; base; put "$file" "$@"; want "$label" "$EXIT_MISSING"; }
unwired "a commented line" scripts/check.sh "# $CALL"
unwired "--update-baseline only" scripts/check.sh "$CALL --update-baseline"
unwired "--list only" Makefile "	$CALL --list"
unwired "|| true" scripts/check.sh "$CALL || true"
unwired "; echo" scripts/check.sh "$CALL; echo done"
unwired "a pipe" scripts/check.sh "$CALL | tee log"
unwired "an echo of the call" .husky/pre-commit "echo \"$CALL\""
unwired "a README" README.md "$CALL"
base "$(with_check "$CALL || true")"; want "the adapter's check throws the failure away" "$EXIT_MISSING"
private_base "$(with_check "$PRIVATE_CALL || true")"; want "the private adapter's check throws the failure away" "$EXIT_MISSING"

# --- done --------------------------------------------------------------------------------------------------------------------
# counted LABEL FILE TEXT...
counted() { local label="$1" file="$2"; shift; shift; base; put "$file" "$@"; want "$label" "$EXIT_DONE"; }
counted "a package.json script" package.json "{\"scripts\":{\"lint\":\"$CALL\"}}"
counted "a GitLab job" .gitlab-ci.yml "    - $CALL"
counted "a workflow step" .github/workflows/ci.yml "      - run: $CALL"
counted "a shell script in scripts/" scripts/check.sh "$CALL"
base "$(with_check "$CALL && make check")"; want "the adapter's check" "$EXIT_DONE"
private_base "$(with_check "$PRIVATE_CALL && make check")"; want "the private adapter's check" "$EXIT_DONE"

# --- a profile for each part -------------------------------------------------------------------------------------------------
base '{}'; put scripts/check.sh "$CALL"; want "flat, no layout.profile" "$EXIT_MISSING"
matches "flat, no layout.profile: the message says profile" 'profile' "$out"
readonly PARTS='{"parts":{"web":{"path":"web","profile":"vue"},"server":{"path":"server","profile":"go-server"}}}'
readonly PARTS_ONE_BARE='{"parts":{"web":{"path":"web","profile":"vue"},"server":{"path":"server"}}}'
base "$PARTS"; put scripts/check.sh "$CALL"; want "every part has a profile" "$EXIT_DONE"
base "$PARTS_ONE_BARE"; put scripts/check.sh "$CALL"; want "a part without a profile" "$EXIT_MISSING"
matches "a part without a profile: it is named" 'server' "$out"

# --- a repository whose file list is larger than a pipe holds ----------------------------------------------------------------
# the source sorts before the filler, so a search that stops at its first match leaves the listing still writing
readonly FILLER_COUNT=3000
readonly FILLER_DIR=zz-filler/a-rather-long-folder-name-to-fill-the-pipe/another-rather-long-folder-name-for-the-same-reason
readonly FLAT_SOURCE=src/app.sh PART_DIR=server
readonly PART_SOURCE="$PART_DIR/internal/app.go"
# large ADAPTER_JSON SOURCE_FILE FILLER_PARENT: a project that calls the check, SOURCE_FILE and the filler below FILLER_PARENT
large() {
  local i dir="$p/$3/$FILLER_DIR"
  fresh; put "$ADAPTER" "$1"; put "$SCRIPT" '# the copied wrapper'; put scripts/check.sh "$CALL"; put "$2" 'echo'
  mkdir -p "$dir"
  for ((i = 0; i < FILLER_COUNT; i++)); do : >"$dir/file-with-a-long-name-$i.txt"; done
}
large '{}' "$FLAT_SOURCE" .; want "a large repo, no layout.profile" "$EXIT_MISSING"
matches "a large repo: the message names layout.profile" '"layout": \{"profile"' "$out"
large "$PARTS_ONE_BARE" "$PART_SOURCE" "$PART_DIR"; want "a large part without a profile" "$EXIT_MISSING"
matches "a large part: it is named" "parts\.$PART_DIR" "$out"
large "$FLAT" "$FLAT_SOURCE" .; want "a large repo with layout.profile" "$EXIT_DONE"
large "$PARTS" "$PART_SOURCE" "$PART_DIR"; want "a large part with a profile" "$EXIT_DONE"

# --- the message: what is wrong, the lines to add, the baseline step last ----------------------------------------------------
base; run
check "message exit" "$EXIT_MISSING" "$rc"
contains "line 1 names the check" 'structure' "$(head -n 1 <<<"$out")"
matches "it says where to copy from" 'templates/project/structure' "$out"
matches "it gives the exact call" "^.*bash scripts/structure/check-structure\.sh( \.)?([^ a-z-]| [^-]|\$)" "$out"
matches "the last step writes the baseline" 'check-structure\.sh.*--update-baseline' "$(grep -v '^[[:space:]]*$' <<<"$out" | tail -n 1)"

# --- a failure lost behind a later command --------------------------------------------------------------------------------------
base "$(with_check "$CALL && make check; make check")"; want "a later command hides the failure" "$EXIT_MISSING"
base "$(with_check "$CALL; make check")"; want "the call, then another command" "$EXIT_MISSING"
base "$(with_check "$CALL &&"$'\n'"make check; make check")"; want "a later command on the next line" "$EXIT_MISSING"
private_base "$(with_check "$PRIVATE_CALL && make check; make check")"; want "private: a later command hides the failure" "$EXIT_MISSING"
base "$(with_check "$CALL && make check || true")"; want "the whole chain is thrown away" "$EXIT_MISSING"
base "$(with_check "$CALL && (make check; make check)")"; want "the old commands wrapped" "$EXIT_DONE"
base "$(with_check "$CALL &&"$'\n'"("$'\n'"make check; make check # both"$'\n'")")"; want "wrapped over several lines" "$EXIT_DONE"
base; run
# \n is two characters: the form is the text of a JSON string
readonly WRAP=' && (\n<the command that is there>\n)'
contains "the step that adds the call shows the old command wrapped" "$CALL$WRAP" "$out"
# the private call holds quotes, which a JSON string holds escaped
private_base; run
form="$(grep -oE 'bash .*<the command that is there>[^)]*\)' <<<"$out")"
decoded="$(printf '"%s"' "$form" | jq -r . 2>/dev/null)"; check "private: the printed form is the text of a JSON string" 0 $?
contains "private: decoded, it names the main worktree" 'bash "$(git rev-parse' "$decoded"

# --- a failure lost through the shell's grammar ------------------------------------------------------------------------------
readonly NL=$'\n'
# script_json TEXT: a package.json whose one script is TEXT
script_json() { jq -cn --arg c "$1" '{scripts: {lint: $c}}'; }
# swallows LABEL COMMAND: neither the adapter's check nor a script counts it
swallows() {
  base "$(with_check "$2")"; want "$1, the adapter's check" "$EXIT_MISSING"
  unwired "$1, a script" scripts/check.sh "$2"
}
# keeps LABEL COMMAND: both count it
keeps() {
  base "$(with_check "$2")"; want "$1, the adapter's check" "$EXIT_DONE"
  counted "$1, a script" scripts/check.sh "$2"
}
swallows "an if on the call" "if $CALL; then true; fi"
swallows "an if on the call, several lines" "if $CALL${NL}then${NL}  true${NL}fi"
swallows "while" "while $CALL; do break; done"
swallows "until" "until $CALL; do break; done"
swallows "a negation" "! $CALL"
swallows "if not, and nothing fails" "if ! $CALL; then echo failed; fi"
unwired "a script line with the if only" scripts/check.sh "if $CALL; then" "  true" "fi"
unwired "a package.json script, another command on the next line" package.json "$(script_json "$CALL${NL}true")"
keeps "if not, then exit" "if ! $CALL; then exit 1; fi"
keeps "if not, then exit, several lines" "if ! $CALL; then${NL}  echo failed${NL}  exit 1${NL}fi"
counted "if not, a script that shows the end of the if later" scripts/check.sh "if ! $CALL; then" "  exit 1" "fi"

# --- a call that is never reached is no call ----------------------------------------------------------------------------------
swallows "after ||" "true || $CALL"
swallows "after an exit" "exit 0; $CALL"
swallows "after exec" "exec make check; $CALL"
keeps "after &&" "make check && $CALL"

# --- reads and never writes; shape -------------------------------------------------------------------------------------------
listing() { find "$p" -path "$p/.git" -prune -o -type f -exec cksum {} + | LC_ALL=C sort; }
base; before="$(listing)"; run
check "the check changes nothing" "$before" "$(listing)"
line="$(grep -E '^- (\*\*)?By hand:.*project-checks/' "$src/CHANGELOG.md" | grep -E "project-checks/(code/)?$NAME\.sh" | head -n 1)"
[ -n "$line" ] || { echo "  CHANGELOG.md has no line that begins 'By hand:' and names $NAME"; fails=$((fails+1)); }
check "line 1 is the bash shebang" '#!/usr/bin/env bash' "$(sed -n 1p "$check_file" 2>/dev/null)"
line2="$(sed -n 2p "$check_file" 2>/dev/null)"
case "$line2" in
  "# changelog: By hand:"?*) contains "line 2 quotes the CHANGELOG line" "${line2#\# changelog: }" "${line//\*\*/}" ;;
  *) echo "  line 2 of $NAME.sh is not '# changelog: By hand: ...': '$line2'"; fails=$((fails+1)) ;;
esac

# --- the runner --------------------------------------------------------------------------------------------------------------
runner="$src/kit/bin/checks/project-checks"
base; git -C "$p" add -A
rout="$("$runner" "$p" --only "$NAME" 2>&1)"; check "runner, missing" "$EXIT_MISSING" $?
contains "runner prints FAIL" "FAIL $NAME" "$rout"
put scripts/check.sh "$CALL"; git -C "$p" add -A
rout="$("$runner" "$p" --only "$NAME" --all 2>&1)"; check "runner, wired" "$EXIT_DONE" $?
contains "runner prints ok" "ok   $NAME" "$rout"
exit "$fails"
