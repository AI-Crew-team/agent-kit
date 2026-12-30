#!/usr/bin/env bash
# Adapt mode never removes or rewrites what is the owner's when it cannot finish: a file git ignores and the run does not
# write stays, so does an owner's empty folder, and an adapter that git ignores is refused before anything is written. The
# run does not clean up after itself.
# reads: kit/skills/scaffold kit/templates/project
# shellcheck source=../scaffold-checks/lib/adapt.sh
source "$(dirname "$0")/../scaffold-checks/lib/adapt.sh"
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
printf '%s\n' .prettierignore NOTES.md >>"$P/.git/info/exclude"
put .prettierignore "$OWN_IGNORE_LINE"
put NOTES.md "$OWN_NOTE"
mkdir -p "$P/scripts/structure"
adapt_answers committed "$FAILING_MUTATION"
adapt
exits "failing mutation tool" "$EXIT_STEP_FAILED"
matches "it says the install failed" 'mutation testing tool failed' "$out"
same_text "git-ignored own file" .prettierignore "$OWN_IGNORE_LINE"
same_text "git-ignored own file that adapt never writes" NOTES.md "$OWN_NOTE"
yes_ "the owner's empty folder scripts/structure stays" test -d "$P/scripts/structure"
# nothing is undone: the run's files stay where the stop left them
yes_ "a copied script stays" test -f "$P/scripts/code-host.sh"
yes_ "the kit-setup branch stays" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
no_ "the owner's file is not listed as the run's" grep -qE '^[[:space:]]*([-*][[:space:]]+)?NOTES\.md[[:space:]]*$' <<<"$out"

# an own file git ignores, where a script of the kit would go: it keeps its text, however the run ends
repo script; put src/app.sh 'echo hello'; commit
printf '%s\n' scripts/land.sh >>"$P/.git/info/exclude"
put scripts/land.sh "$OWN_SCRIPT_LINE"
adapt_answers committed "$FAILING_MUTATION"
adapt
[ "$rc" != "$EXIT_DONE" ] || fail "an ignored script, failing mutation tool: exit 0"
same_text "git-ignored own file where a script would go" scripts/land.sh "$OWN_SCRIPT_LINE"

# an adapter that git ignores would be changed and never committed: refused before anything is written
repo adapter; put src/app.sh 'echo hello'; commit
printf '%s\n' agent-kit.json >>"$P/.git/info/exclude"
put agent-kit.json '{"owner_note": "keep-this-owner-value"}'
before="$(<"$P/agent-kit.json")"
adapt_answers committed "$FAILING_MUTATION"
adapt
exits "an ignored adapter" "$EXIT_REFUSED"
matches "an ignored adapter is named" 'agent-kit\.json' "$out"
same_text "an ignored adapter" agent-kit.json "$before"
nothing_written "an ignored adapter"
exit "$fails"
