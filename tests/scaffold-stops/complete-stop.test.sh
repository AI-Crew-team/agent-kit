#!/usr/bin/env bash
# /scaffold, adapt mode: every failure after the first write ends with the list of written files and the way on, exactly once,
# whether a plain command failed or the script stopped itself. The exit code stays that of the failure. A refusal that says
# how to start over gets no second text, and a run that finishes says nothing of it.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=../scaffold-checks/lib/standins.sh
source "$(dirname "$0")/../scaffold-checks/lib/standins.sh"
[ "$(id -u)" != 0 ] || { echo "  this suite takes away write permission, which does not stop root: run it as another user"; exit 1; }
readonly STOP_WORDS='Nothing was undone' START_OVER_WORDS='The run wrote:'
readonly EXIT_GIT=70 READ_ONLY=555 WRITABLE=755 PILE_FILES=13 COPIED_AT_ROOT=3
# the script's own files, which starting over deletes
readonly STATE_FILE=private/scaffold-state.json ANSWERS_FILE=private/scaffold-answers.json
real_git="$(command -v git)"
real_jq="$(command -v jq)"

# project CASE [LAYOUT] [JQ]
project() { repo "$1"; put src/app.sh 'echo hello'; commit; adapt_answers "${2:-committed}" "${3:-.}"; }
times_said() { grep -cF -- "$1" <<<"$out"; }
# complete LABEL CODE: the run failed with CODE and said once what it wrote and how to go on
complete() {
  exits "$1: the code of the failure" "$2"
  is "$1: the list is printed once" 1 "$(times_said "$STOP_WORDS")"
  is "$1: agent-kit.json is in it once" 1 "$(grep -cE '^ *- (private/)?agent-kit\.json$' <<<"$out")"
  matches "$1: it says how to go on" '[Aa]gain' "$out"
}
# tidy LABEL: the trap the script had before still cleans up its temporary folders
tidy() { is "$1: no temporary folder is left" "" "$(cd "$TMPDIR" && ls -d scaffold.* 2>/dev/null)"; }
# own_tmp CASE: a temporary folder of the case's own
own_tmp() { export TMPDIR="$tmp/tmpdirs/$1"; mkdir -p "$TMPDIR"; }

# a plain mkdir: scripts/ is read-only, and the three scripts that are copied first are the owner's already
plain_mkdir() {
  local name
  own_tmp mkdir
  repo mkdir; put src/app.sh 'echo hello'
  for name in land tracker code-host; do put "scripts/$name.sh" 'echo the owner script'; done
  commit; adapt_answers committed
  chmod "$READ_ONLY" "$P/scripts"
  adapt
  chmod "$WRITABLE" "$P/scripts"
  complete "a plain mkdir" 1
  tidy "a plain mkdir"
}
private_mkdir() {
  local name
  own_tmp private-mkdir
  repo private-mkdir; put src/app.sh 'echo hello'; commit; adapt_answers private
  for name in land tracker code-host; do put "private/scripts/$name.sh" 'echo the owner script'; done
  chmod "$READ_ONLY" "$P/private/scripts"
  adapt
  chmod "$WRITABLE" "$P/private/scripts"
  complete "a plain mkdir, private layout" 1
}
# a plain git command: every `git add` fails
plain_git() {
  own_tmp "git-$1"
  project "git-$1" "${2:-committed}"
  script "$tmp/standin/git-add-$1/git" <<EOF2
for arg in "\$@"; do [ "\$arg" != add ] || { echo '$MARK' >&2; exit $EXIT_GIT; }; done
exec "$real_git" "\$@"
EOF2
  PATH="$tmp/standin/git-add-$1:$PATH" adapt
  complete "a plain git command" "$EXIT_GIT"
  tidy "a plain git command"
}
# a die() of the script: scripts/ is over its limit with the kit's copies, and jq fails at writing the exclusions
own_die() {
  local i
  own_tmp die
  repo die; put src/app.sh 'echo hello'
  for ((i = 1; i <= PILE_FILES - COPIED_AT_ROOT; i++)); do put "scripts/own-$i.sh" 'echo own'; done
  commit; adapt_answers committed
  script "$tmp/standin/jq-exclude/jq" <<EOF2
case "\$*" in *'.layout.exclude ='*) echo '$MARK' >&2; exit $EXIT_GIT ;; esac
exec "$real_jq" "\$@"
EOF2
  PATH="$tmp/standin/jq-exclude:$PATH" adapt
  matches "a die: the run got as far as the exclusions" 'could not add the exclusions' "$out"
  complete "a die" 1
  tidy "a die"
}
# a rerun that refuses says how to start over, and gets no second text
refusal() {
  own_tmp refusal
  project refusal
  PATH="$(node_dies refusal "$FIRST_LITERALS"):$PATH" adapt
  complete "a failed check" "$EXIT_STOPPED"
  put AGENTS.md 'the owner changed it'
  adapt
  exits "a refused rerun" "$EXIT_REFUSED"
  is "a refused rerun: no second list" 0 "$(times_said "$STOP_WORDS")"
  is "a refused rerun: it says what the run wrote once" 1 "$(times_said "$START_OVER_WORDS")"
  is "a refused rerun: it names both files to delete" 1 "$(times_said "delete $P/$STATE_FILE and $P/$ANSWERS_FILE")"
}
succeeds() {
  own_tmp succeeds
  project succeeds
  adapt
  exits "a run that finishes" "$EXIT_DONE"
  is "a run that finishes: no list" 0 "$(times_said "$STOP_WORDS")"
  tidy "a run that finishes"
}
# refused before the first write: there is nothing to list
before_writing() {
  own_tmp before
  project before
  put "my draft.txt" 'untracked'
  adapt
  exits "refused before the first write" "$EXIT_REFUSED"
  is "refused before the first write: no list" 0 "$(times_said "$STOP_WORDS")"
}

later mkdir plain_mkdir
later private-mkdir private_mkdir
later git plain_git committed
later die own_die
later refusal refusal
later succeeds succeeds
later before before_writing
gather
exit "$fails"
