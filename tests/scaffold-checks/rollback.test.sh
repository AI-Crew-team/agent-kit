#!/usr/bin/env bash
# The rollback of adapt mode, after a step failed, touches only what the run made: a file git ignores and the run did not
# write stays, one the run changed gets its old content back or stays and is named, and an owner's empty folder stays.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=lib/adapt.sh
source "$(dirname "$0")/lib/adapt.sh"
readonly EXIT_STEP_FAILED=1
readonly OWN_IGNORE_LINE='own/**' OWN_SCRIPT_LINE='echo the owner script' OWN_NOTE='the owner notes'
# a mutation tool whose install fails, after the kit's files are in the tree
readonly FAILING_MUTATION='.mutation = "on" | .mutation_tool = "fixture-mutator" | .mutation_reader = "stryker"
  | .mutation_test = "true" | .mutation_install = "false" | .mutation_install_ok = "yes"'

# same_text LABEL FILE TEXT: FILE is there and holds exactly TEXT
same_text() {
  if [ -f "$P/$2" ]; then is "$1: $2 keeps its text" "$3" "$(<"$P/$2")"; else fail "$1: $2 is gone"; fi
}

repo ignored; put src/app.sh 'echo hello'; commit
printf '%s\n' .prettierignore scripts/land.sh NOTES.md >>"$P/.git/info/exclude"
put .prettierignore "$OWN_IGNORE_LINE"
put scripts/land.sh "$OWN_SCRIPT_LINE"
put NOTES.md "$OWN_NOTE"
mkdir -p "$P/scripts/structure"
adapt_answers committed "$FAILING_MUTATION"
adapt
exits "failing mutation tool" "$EXIT_STEP_FAILED"
matches "it says the install failed" 'mutation testing tool failed' "$out"
same_text "git-ignored own file" .prettierignore "$OWN_IGNORE_LINE"
same_text "git-ignored own file where a script would go" scripts/land.sh "$OWN_SCRIPT_LINE"
same_text "git-ignored own file that adapt never writes" NOTES.md "$OWN_NOTE"
yes_ "the owner's empty folder scripts/structure stays" test -d "$P/scripts/structure"
# what the run made is still undone
no_ "a copied script is removed" test -e "$P/scripts/code-host.sh"
no_ "a copied check is removed" test -e "$P/scripts/structure/check-structure.sh"
no_ "the run's own folder is removed" test -e "$P/scripts/lint"
no_ "the kit-setup branch is gone" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
is "the tree is clean" "" "$(git -C "$P" status --porcelain 2>&1)"

# a git-ignored file that the run does change: its old content comes back, or it stays and the run names it
readonly OWN_SETTING='keep-this-owner-value'
repo changed; put src/app.sh 'echo hello'; commit
printf '%s\n' agent-kit.json >>"$P/.git/info/exclude"
put agent-kit.json "{\"owner_note\": \"$OWN_SETTING\"}"
before="$(<"$P/agent-kit.json")"
adapt_answers committed "$FAILING_MUTATION"
adapt
exits "failing mutation tool, ignored agent-kit.json" "$EXIT_STEP_FAILED"
if [ ! -f "$P/agent-kit.json" ]; then fail "the git-ignored agent-kit.json is gone"
elif [ "$(<"$P/agent-kit.json")" != "$before" ]; then matches "the changed agent-kit.json is named" 'Left alone[^.]*agent-kit\.json' "$out"
fi
exit "$fails"
