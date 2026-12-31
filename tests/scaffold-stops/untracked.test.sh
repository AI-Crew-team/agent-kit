#!/usr/bin/env bash
# /scaffold, adapt mode, and files git does not track: the owner's are seen whatever the project's git settings say, the run
# stages by name only, and what the mutation tool's install adds, changes and deletes goes into the kit's commit as it is.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=../scaffold-checks/lib/standins.sh
source "$(dirname "$0")/../scaffold-checks/lib/standins.sh"
readonly SHOWN_CALLS=3
readonly DRAFT='my draft.txt' DRAFT_TEXT='the owner draft' OLD_TEXT='as committed' NEW_TEXT='written by the install'
readonly HIDE=status.showUntrackedFiles HIDE_VALUE=no
readonly MUTATION='.mutation = "on" | .mutation_tool = "fixture-mutator" | .mutation_reader = "stryker"
  | .mutation_test = "true" | .mutation_install_ok = "yes"'
# names a shell or a git pathspec would read as something else
readonly NEW_NAMES=('new tool.lock' 'quo"te.txt' "apo'strophe.txt" 'naïve.txt' 'star*.txt' 'brack[1].txt')
real_git="$(command -v git)"

# project CASE [LAYOUT] [JQ]
project() {
  repo "$1"; put src/app.sh 'echo hello'; put keep.txt "$OLD_TEXT"; put gone.txt "$OLD_TEXT"; commit
  adapt_answers "${2:-committed}" "${3:-.}"
}
# untouched LABEL: the owner's draft is where it was, byte for byte, and no commit holds it
untouched() {
  if [ -f "$P/$DRAFT" ]; then is "$1: the draft keeps its text" "$DRAFT_TEXT" "$(<"$P/$DRAFT")"; else fail "$1: the draft is gone"; fi
  is "$1: no commit holds the draft" "" "$(git -C "$P" log --all --format=%h -- "$DRAFT")"
}
# refused_draft LABEL
refused_draft() {
  adapt
  exits "$1: refused" "$EXIT_REFUSED"
  matches "$1: it names the file" 'my draft\.txt' "$out"
  untouched "$1"
  is "$1: still on main" main "$(git -C "$P" symbolic-ref --short HEAD)"
  no_ "$1: no kit-setup branch" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
  no_ "$1: no file of the kit" test -e "$P/agent-kit.json"
}
hidden() { project hidden; git -C "$P" config "$HIDE" "$HIDE_VALUE"; put "$DRAFT" "$DRAFT_TEXT"; refused_draft "untracked files hidden"; }
shown_() { project shown; put "$DRAFT" "$DRAFT_TEXT"; refused_draft "untracked files shown"; }
private_layout() {
  project private private; git -C "$P" config "$HIDE" "$HIDE_VALUE"; put "$DRAFT" "$DRAFT_TEXT"
  adapt
  exits "private layout: the run finishes" "$EXIT_DONE"
  untouched "private layout"
}
# appears during the last read, after the preflight
later_file() {
  project late; git -C "$P" config "$HIDE" "$HIDE_VALUE"
  PATH="$(node_then late "$OPEN_LITERALS" "printf '%s\n' '$DRAFT_TEXT' >'$DRAFT'"):$PATH" adapt
  exits "a file that turns up later: refused" "$EXIT_REFUSED"
  untouched "a file that turns up later"
}

# installing CASE: the project, with an install that adds files with awkward names, changes one and deletes one. The install
# runs under bash, which reads the names as printf %q writes them
installing() {
  local name
  {
    for name in "${NEW_NAMES[@]}"; do printf 'printf "%%s\\n" %q >%q\n' "$NEW_TEXT" "$name"; done
    printf 'printf "%%s\\n" %q >keep.txt\nrm gone.txt\n' "$NEW_TEXT"
  } | script "$tmp/install/$1.sh"
  project "$1" committed "$MUTATION | .mutation_install = \"bash $tmp/install/$1.sh\""
}
# committed LABEL: the kit's commit holds what the install did, and the branch the owner is on is as it was
committed() {
  local name
  is "$1: one commit" 1 "$(git -C "$P" rev-list --count main..kit-setup 2>/dev/null)"
  for name in "${NEW_NAMES[@]}" keep.txt; do
    is "$1: $name is committed as written" "$NEW_TEXT" "$(git -C "$P" show "kit-setup:$name" 2>&1)"
  done
  no_ "$1: the deleted file is deleted in the commit" git -C "$P" cat-file -e kit-setup:gone.txt
  is "$1: back on main" main "$(git -C "$P" symbolic-ref --short HEAD)"
  is "$1: nothing is left uncommitted" "" "$(git -C "$P" status --porcelain --untracked-files=all)"
}
install_done() {
  installing "$1"
  [ -z "${2:-}" ] || git -C "$P" config "$HIDE" "$HIDE_VALUE"
  adapt
  exits "$1: the run finishes" "$EXIT_DONE"
  committed "$1"
}
resumed() {
  installing resumed
  export SCAFFOLD_FAIL_AFTER=mutation-tool
  adapt
  unset SCAFFOLD_FAIL_AFTER
  adapt
  exits "resumed: the run finishes" "$EXIT_DONE"
  committed resumed
}
# the git calls in the owner's repository: it stages by name only
by_name() {
  local log="$tmp/git-calls" real
  installing by-name
  real="$(cd "$P" && pwd -P)"
  script "$tmp/standin/git-log/git" <<EOF2
if [ "\$(pwd -P)" = "$real" ] || { [ "\${1:-}" = -C ] && [ "\${2:-}" = "$P" ]; }; then printf ' %s \n' "\$*" >>"$log"; fi
exec "$real_git" "\$@"
EOF2
  PATH="$tmp/standin/git-log:$PATH" adapt
  exits "by name: the run finishes" "$EXIT_DONE"
  yes_ "by name: the stand-in saw the staging" grep -qE ' add ' "$log"
  no_ "by name: git add takes everything: $(grep -E ' add .*(-A|--all|-u| \. )' "$log" | head -n "$SHOWN_CALLS")" grep -qE ' add (.* )?(-A|--all|-u|\.) ' "$log"
  no_ "by name: git commit takes everything" grep -qE ' commit (.* )?(-a|--all|-am) ' "$log"
}

later hidden hidden
later shown shown_
later private private_layout
later late later_file
later install install_done install
later install-hidden install_done install-hidden hide
later resumed resumed
later by-name by_name
gather
exit "$fails"
