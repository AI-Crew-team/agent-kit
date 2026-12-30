#!/usr/bin/env bash
# /scaffold, adapt mode: an existing project gets the checks, in the committed or the private layout. Its own check command
# stays behind the new calls, once; a profile it already names stays; a file it already has stays.
# reads: kit/skills/scaffold kit/templates/project kit/project-checks
# shellcheck source=lib/adapt.sh
source "$(dirname "$0")/lib/adapt.sh"

# --- committed layout --------------------------------------------------------------------------------------------------------
repo committed; put src/app.sh "echo $MAGIC"; put requirements.txt 'requests'; commit; adapt_answers committed
adapt
exits "committed" "$EXIT_DONE"
on_kit_branch committed
same_folder committed structure "$P/scripts/structure"
same_folder committed lint "$P/scripts/lint"
is "committed: the derived profile" scripts "$(key .layout.profile)"
matches "committed: the choice is printed" '(^|[^a-z-])scripts([^a-z/-]|$)' "$out"
chk="$(check_line)"
starts "committed: the check starts with the structure check" "$chk" "$STRUCTURE_CALL"
matches "committed: the literals check" "$LITERALS_CALL" "$chk"
ordered "committed: the project's check stays behind the new calls" "$chk" 'code-checks.mjs literals' "$OWN_CHECK"
is "committed: the project's check is there once" 1 "$(times "$chk" "$OWN_CHECK")"
for file in "$STRUCTURE_BASELINE" "$LITERALS_BASELINE"; do yes_ "committed: $file is in the kit's commit" in_head "$P" "$file"; done
matches "committed: the value is in the literals baseline" "$MAGIC" "$(cat "$P/$LITERALS_BASELINE" 2>&1)"
is "committed: clean tree" "" "$(git -C "$P" status --porcelain 2>&1)"
check_passes committed
all_checks_pass committed "$P"

# adapted again after the merge: nothing changes, and no call is there twice
git -C "$P" checkout -q main; git -C "$P" merge -q kit-setup; git -C "$P" branch -q -D kit-setup
rm -rf "${P:?}/private"
head="$(git -C "$P" rev-parse HEAD)"
adapt
exits "adapted again" "$EXIT_DONE"
is "adapted again: no new commit" "$head" "$(git -C "$P" rev-parse HEAD)"
no_ "adapted again: no kit-setup branch" git -C "$P" rev-parse -q --verify refs/heads/kit-setup
is "adapted again: the structure check is called once" 1 "$(times "$(check_line)" check-structure.sh)"
is "adapted again: the literals check is called once" 1 "$(times "$(check_line)" 'code-checks.mjs literals')"

# the answers' check already holds the call: it is not added a second time
repo once; put src/app.sh 'echo hello'; commit; adapt_answers committed ".check = \"$STRUCTURE_CALL && $OWN_CHECK\""
adapt
exits "a check that already calls it" "$EXIT_DONE"
on_kit_branch "a check that already calls it"
is "a check that already calls it: called once" 1 "$(times "$(check_line)" check-structure.sh)"

# --- private layout ----------------------------------------------------------------------------------------------------------
repo private; put src/app.sh "echo $MAGIC"; put requirements.txt 'requests'; commit; adapt_answers private
head="$(git -C "$P" rev-parse HEAD)"
adapt
exits "private" "$EXIT_DONE"
same_folder private structure "$P/private/scripts/structure"
same_folder private lint "$P/private/scripts/lint"
for path in scripts lint agent-kit.json "$STRUCTURE_BASELINE" "$LITERALS_BASELINE"; do
  no_ "private: no $path at the top" test -e "$P/$path"
done
for file in "$STRUCTURE_BASELINE" "$LITERALS_BASELINE"; do yes_ "private: private/$file exists" test -f "$P/private/$file"; done
ak="$P/private/agent-kit.json"
is "private: the derived profile" scripts "$(key .layout.profile "$ak")"
chk="$(check_line "$ak")"
ordered "private: structure before literals" "$chk" "$PRIVATE_STRUCTURE" 'code-checks.mjs'
ordered "private: the new calls before the project's check" "$chk" 'code-checks.mjs' "$OWN_CHECK"
matches "private: the literals check" "$PRIVATE_LITERALS_CALL" "$chk"
is "private: the project's check is there once" 1 "$(times "$chk" "$OWN_CHECK")"
check_passes private "$ak"
is "private: nothing tracked changes" "" "$(git -C "$P" status --porcelain 2>&1)"
is "private: no commit" "$head" "$(git -C "$P" rev-parse HEAD)"
all_checks_pass private "$P"
before="$(cat "$ak" "$P/private/$STRUCTURE_BASELINE" "$P/private/$LITERALS_BASELINE" 2>&1)"
adapt
exits "private: a rerun" "$EXIT_DONE"
is "private: the rerun changed nothing" "$before" "$(cat "$ak" "$P/private/$STRUCTURE_BASELINE" "$P/private/$LITERALS_BASELINE" 2>&1)"

# --- a profile and a file the project already has ----------------------------------------------------------------------------
repo kept; put src/app.sh 'echo hello'; put agent-kit.json '{"layout":{"profile":"js-service"}}'
mkdir -p "$P/scripts/structure"; { cat "$TPL/structure/check-structure.sh"; echo '# our own line'; } >"$P/scripts/structure/check-structure.sh"
cp "$P/scripts/structure/check-structure.sh" "$tmp/own-wrapper"
commit; adapt_answers committed
adapt
exits "kept" "$EXIT_DONE"
matches "kept: the hand-over lists the file it left alone" 'scripts/structure/check-structure\.sh.*left alone' "$out"
on_kit_branch kept
is "kept: the profile that was set" js-service "$(key .layout.profile)"
yes_ "kept: the project's own file is unchanged" cmp -s "$tmp/own-wrapper" "$P/scripts/structure/check-structure.sh"
yes_ "kept: the rest of the folder is copied" cmp -s "$TPL/structure/check-structure.mjs" "$P/scripts/structure/check-structure.mjs"

# --- no one profile fits ------------------------------------------------------------------------------------------------------
repo ambiguous; put go.mod 'module demo'; put main.go 'package main'; commit; adapt_answers committed
adapt
exits "two profiles fit" "$EXIT_REFUSED"
for word in profile go-server go-command; do matches "two profiles fit: names $word" "$word" "$out"; done
nothing_written "two profiles fit"
adapt_answers committed '.profile = "go-server"'
adapt
exits "with the profile" "$EXIT_DONE"
on_kit_branch "with the profile"
is "with the profile: written" go-server "$(key .layout.profile)"

# --- an existing parts map, part by part -------------------------------------------------------------------------------------
PARTS='{"parts":{"web":{"path":"web","profile":"vue"},"server":{"path":"server"}}}'
repo parts; put web/package.json '{"name":"web","private":true}'; put web/src/main.js 'export {};'
put server/pyproject.toml '[project]'; put server/src/demo/app.py 'pass'; put agent-kit.json "$PARTS"; commit; adapt_answers committed
adapt
exits "parts" "$EXIT_DONE"
on_kit_branch parts
is "parts: the profile that was set stays" vue "$(key .parts.web.profile)"
is "parts: the other part's profile is derived" python "$(key .parts.server.profile)"
is "parts: no layout.profile" false "$(key '(.layout // {}) | has("profile")')"
starts "parts: the check starts with the structure check" "$(check_line)" "$STRUCTURE_CALL"
check_passes parts

repo parts-ambiguous; put web/package.json '{"name":"web","private":true}'; put web/src/main.js 'export {};'
put server/go.mod 'module demo'; put server/main.go 'package main'; put agent-kit.json "$PARTS"; commit; adapt_answers committed
adapt
exits "a part two profiles fit" "$EXIT_REFUSED"
for word in server go-server go-command; do matches "a part two profiles fit: names $word" "$word" "$out"; done
nothing_written "a part two profiles fit"
exit "$fails"
