#!/usr/bin/env bash
# /scaffold, adapt mode, a step that fails after the first write: it stops with exit 1 and changes nothing more. What
# another process or the installer did meanwhile stays, the staged version too. It prints what it wrote and both branches,
# the same command finishes when nothing changed, and refuses with exit 2 when something did.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=../scaffold-checks/lib/standins.sh
source "$(dirname "$0")/../scaffold-checks/lib/standins.sh"
readonly OWN_NOTE='the owner notes' LATER_NOTE='written during the run' DRAFT='a draft' OUTSIDE_TEXT='kept outside the project'
readonly STAGED_LINE='staged by the owner' UNSTAGED_LINE='edited after staging'
readonly MUTATION='.mutation = "on" | .mutation_tool = "fixture-mutator" | .mutation_reader = "stryker"
  | .mutation_test = "true" | .mutation_install_ok = "yes"'

# project CASE [LAYOUT] [JQ]: a Python project with a tracked notes.txt
project() {
  repo "$1"; put src/app.py "print($MAGIC)"; put notes.txt "$OWN_NOTE"; commit
  adapt_answers "${2:-committed}" ".profile = \"python\" | ${3:-.}"
}
# installed CASE COMMANDS: the project, with a mutation tool whose install runs the COMMANDS
installed() {
  script "$tmp/install/$1.sh" <<<"$2"
  project "$1" committed "$MUTATION | .mutation_install = \"sh $tmp/install/$1.sh\""
}
# failing_baseline CASE: run with the first literals baseline failing
failing_baseline() { PATH="$(node_dies "$1" "$FIRST_LITERALS"):$PATH" adapt; }
has_line() { grep -qxF -- "$3" "$P/$2" 2>/dev/null || fail "$1: $2 lost the line '$3'"; }
commits() { git -C "$P" rev-list --count main..kit-setup 2>/dev/null || echo 0; }

# --- what happens during the run is not the run's to undo ----------------------------------------------------------------------
meanwhile() {
  installed meanwhile "printf '%s\n' '$DRAFT' >draft.txt; printf '%s\n' '$LATER_NOTE' >>notes.txt"
  failing_baseline meanwhile
  exits "meanwhile: the run stops" "$EXIT_STOPPED"
  has_line meanwhile draft.txt "$DRAFT"
  has_line meanwhile notes.txt "$LATER_NOTE"
  has_line meanwhile notes.txt "$OWN_NOTE"
}
linked() {
  local out_file="$tmp/outside-linked"
  printf '%s\n' "$OUTSIDE_TEXT" >"$out_file"
  installed linked "rm notes.txt; ln -s '$out_file' notes.txt"
  failing_baseline linked
  exits "linked: the run stops" "$EXIT_STOPPED"
  is "linked: the file outside keeps its bytes" "$OUTSIDE_TEXT" "$(<"$out_file")"
}
readonly STAGES="printf '%s\n' '$STAGED_LINE' >>AGENTS.md; git add AGENTS.md; printf '%s\n' '$UNSTAGED_LINE' >>AGENTS.md"
# staged LABEL: the index holds what the owner staged, and the work tree the later edit
staged() {
  local index; index="$(git -C "$P" show :AGENTS.md 2>&1)"
  matches "$1: the staged version is still staged" "$STAGED_LINE" "$index"
  no_ "$1: the later edit is not staged" grep -qF "$UNSTAGED_LINE" <<<"$index"
  has_line "$1" AGENTS.md "$UNSTAGED_LINE"
}
staged_then_fails() {
  installed staged "$STAGES; exit 1"
  adapt
  exits "staged: the install fails" "$EXIT_STOPPED"
  staged staged
}
# the owner stages and writes during the last read, after the run's last write and before it stages
staged_before_commit() {
  project before-commit
  PATH="$(node_then before-commit "$OPEN_LITERALS" "$STAGES; printf '%s\n' '$DRAFT' >draft.txt"):$PATH" adapt
  exits "before the commit: the run refuses" "$EXIT_REFUSED"
  matches "before the commit: it names the new file" 'draft\.txt' "$out"
  matches "before the commit: it names the edited file" 'AGENTS\.md' "$out"
  staged "before the commit"
  no_ "before the commit: the new file is not staged" git -C "$P" ls-files --error-unmatch draft.txt
  is "before the commit: nothing is committed" 0 "$(commits)"
}

# --- the stop itself, and going on ----------------------------------------------------------------------------------------------
# stop_committed CASE: a run stopped by the first literals baseline, and what it says
stop_committed() {
  local main path
  project "$1"; main="$(git -C "$P" rev-parse main)"
  failing_baseline "$1"
  exits "$1: the run stops" "$EXIT_STOPPED"
  matches "$1: it names the check" 'literals' "$out"
  matches "$1: it gives the reason" "$MARK" "$out"
  matches "$1: it names the branch the project is on" 'kit-setup' "$out"
  matches "$1: it names the branch it was on" '(^|[^A-Za-z/-])main([^A-Za-z/-]|$)' "$out"
  matches "$1: it says how to go on" '[Aa]gain' "$out"
  is "$1: HEAD stays" kit-setup "$(git -C "$P" symbolic-ref --short HEAD)"
  is "$1: main is where it was" "$main" "$(git -C "$P" rev-parse main)"
  is "$1: nothing is committed" 0 "$(commits)"
  yes_ "$1: the index still holds what the run staged" git -C "$P" ls-files --error-unmatch agent-kit.json
  while IFS= read -r path; do
    listed "$path" || fail "$1: the list lacks $path"
  done < <(git -C "$P" status --porcelain --untracked-files=all | cut -c4-)
  yes_ "$1: the run wrote agent-kit.json" test -f "$P/agent-kit.json"
  for path in src/app.py notes.txt Makefile; do no_ "$1: the list names $path, which the run did not write" listed "$path"; done
}
goes_on() {
  stop_committed goes-on
  adapt
  exits "goes on: the same command finishes" "$EXIT_DONE"
  is "goes on: one commit" 1 "$(commits)"
  git -C "$P" checkout -q kit-setup 2>/dev/null || { fail "goes on: no kit-setup branch"; return; }
  matches "goes on: the check is in" "$LITERALS_CALL" "$(check_line)"
  check_passes "goes on"
}
edited() {
  local before
  stop_committed edited
  put AGENTS.md "$LATER_NOTE"; before="$(snapshot)"
  adapt
  exits "edited: the rerun refuses" "$EXIT_REFUSED"
  matches "edited: it names the file" 'AGENTS\.md' "$out"
  is "edited: nothing changed" "$before" "$(snapshot)"
}
half_done() {
  local before
  installed half "printf '%s\n' '$DRAFT' >half.lock; exit 1"
  adapt
  exits "half done: the install fails" "$EXIT_STOPPED"
  matches "half done: the command may have changed more" 'git status' "$out"
  yes_ "half done: the kit's files stay" test -f "$P/agent-kit.json"
  listed agent-kit.json || fail "half done: the list lacks agent-kit.json"
  before="$(snapshot)"
  adapt
  exits "half done: the rerun refuses" "$EXIT_REFUSED"
  matches "half done: it names what the install left" 'half\.lock' "$out"
  is "half done: nothing changed" "$before" "$(snapshot)"
}
private_layout() {
  local path before
  project private-stop private
  before="$(cd "$P" && find . -path ./.git -prune -o -type f -print | LC_ALL=C sort)"
  failing_baseline private-stop
  exits "private: the run stops" "$EXIT_STOPPED"
  matches "private: it gives the reason" "$MARK" "$out"
  yes_ "private: the adapter stays" test -f "$P/private/agent-kit.json"
  yes_ "private: the check's folder stays" test -f "$P/private/scripts/lint/code-checks.mjs"
  for path in private/agent-kit.json private/scripts/lint/code-checks.mjs CLAUDE.local.md; do
    listed "$path" || fail "private: the list lacks $path"
  done
  while IFS= read -r path; do
    path="${path#./}"
    case "$path" in private/scaffold-*) continue ;; esac
    no_ "private: the list names $path, which the run did not write" listed "$path"
  done <<<"$before"
  adapt
  exits "private: the same command finishes" "$EXIT_DONE"
}

later meanwhile meanwhile
later linked linked
later staged staged_then_fails
later before-commit staged_before_commit
later goes-on goes_on
later edited edited
later half half_done
later private private_layout
gather
exit "$fails"
