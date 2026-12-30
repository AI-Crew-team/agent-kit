#!/usr/bin/env bash
# The published commit travels between clones. Private evidence never does.
source "$(dirname "$0")/../lib/lib.sh"
set -e
readonly ITEM=ABC-17 PUBLICATION=81 IMPLEMENTATION=82 LATE_CLEANUP=83 NO_COMMAND=3
DIR="docs/features/$ITEM-search"
readonly LOCAL="private/features/$ITEM-search"
readonly BRANCH="feat/$ITEM-search"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
unset AGENT_KIT_PROJECT AGENT_KIT_OWNER_HEAD
mkdir -p "$HOME" "$tmp/bin/"{stages,host,gates,checks,landing}
cp "$src/kit/bin/lib.sh" "$tmp/bin/"
cp "$src/kit/bin/stages/"{feature-docs,feature-files,project-config} "$tmp/bin/stages/"
cp "$src/kit/bin/gates/"{spec-approved,playtest-verdict} "$tmp/bin/gates/"
cp "$src/kit/bin/checks/"{scan-text,check-ledger} "$tmp/bin/checks/"
cp "$src/kit/bin/landing/"{landed-refs,landing-message} "$tmp/bin/landing/"
tool="$tmp/bin/stages/feature-docs"
gate="$tmp/bin/gates/spec-approved"
cat >"$tmp/bin/host/feature-approval" <<'HOST'
#!/usr/bin/env bash
set -eu
[ "$2" = "$PUBLICATION" ] && [ -z "${REVOKED:-}" ] || exit 1
git fetch -q origin main
if [[ " $* " != *' --historical '* ]]; then
  git diff --quiet "$PUBLISHED" origin/main -- "$DIR"
fi
jq -n --arg sha "$PUBLISHED" --arg url "$CARD_URL" '{sha:$sha,url:$url}'
HOST
cat >"$tmp/bin/host/feature-link" <<'HOST'
#!/usr/bin/env bash
set -eu
if [ "${3:-}" = --check ]; then
  [ -z "${UNREADABLE:-}" ] || exit "$UNREADABLE"
  [ "$(cat "$CARD")" = "$2" ]
else
  echo "$2" >"$CARD"
fi
HOST
cat >"$tmp/bin/host/feature-slices" <<'HOST'
#!/usr/bin/env bash
[ -z "${PENDING:-}" ]
HOST
cat >"$tmp/bin/host/code-host" <<'HOST'
#!/usr/bin/env bash
set -eu
[ "$1" = snapshot ] && [ "$2" = "$IMPLEMENTATION" ] || exit 1
jq -n --arg branch "$BRANCH" --arg sha "$LANDED" '{state:"merged",base:"main",branch:$branch,merge_commit:$sha}'
HOST
chmod +x "$tmp/bin/host/"*
# landing REQUEST BASE BODY [FILTER]: asks the check both landing paths ask, about the current head
landing() {
  jq -n --arg n "$1" --arg base "$2" --arg body "$3" --arg head "$(git rev-parse HEAD)" --arg branch "$(git branch --show-current)" \
    '{url: ("https://example.invalid/project/pull/" + $n), title: "feat: deliver search", base: $base, body: $body, head: $head, branch: $branch}' \
    | jq "${4:-.}" >"$tmp/snapshot"
  "$tool" landing "$ITEM" <"$tmp/snapshot"
}
refuses() {
  if "$@" >"$tmp/out" 2>&1; then echo "unexpected success: $*"; exit 1; fi
}
export PUBLICATION IMPLEMENTATION BRANCH DIR CARD="$tmp/card"
git init -q --bare -b main "$tmp/remote"
git clone -q "$tmp/remote" "$tmp/planner"
cd "$tmp/planner"
echo '{"feature_docs":"shared","environments":{"dev":{"branch":"main"}}}' >agent-kit.json
echo private/ >.gitignore
git add agent-kit.json .gitignore
git commit -qm setup
git push -q origin main
git switch -qc "docs/$ITEM-first"
mkdir -p "$DIR"
cp "$src/tests/fixtures/shared-spec.md" "$DIR/spec.md"
cp "$src/tests/fixtures/shared-plan.md" "$DIR/plan.md"
git add "$DIR"
refuses "$tool" stage ../unsafe
echo 'private/notes' >docs/notes.md
git add docs/notes.md
refuses "$tool" stage "$ITEM"
echo 'Permanent decision' >docs/notes.md
git add docs/notes.md
"$tool" stage "$ITEM" >"$tmp/body"
grep -Fx "Feature: $ITEM" "$tmp/body"
git commit -qm publication
git switch -q main
git merge -q --squash "docs/$ITEM-first"
git commit -qm "docs: publish search" -m "Part-of: $ITEM"
git push -q origin main
PUBLISHED="$(git rev-parse HEAD)"
export PUBLISHED CARD_URL="https://example.invalid/project/blob/$PUBLISHED/$DIR/spec.md"
"$tool" link "$ITEM" "$PUBLICATION"
git clone -q "$tmp/remote" "$tmp/builder"
cd "$tmp/builder"
mkdir -p "$LOCAL"
echo 'Spec: approved' >"$LOCAL/planning-handoff.md"
refuses "$gate" "$ITEM"
REVOKED=1 refuses "$tool" start "$ITEM" "$PUBLICATION"
"$tool" start "$ITEM" "$PUBLICATION"
"$gate" "$ITEM"
REVOKED=1 refuses "$gate" "$ITEM"
sed 's/^Door: .*/Door: two-way (playtest, 2027-01-02)/' "$LOCAL/item.md" >"$tmp/item" && cp "$tmp/item" "$LOCAL/item.md"
"$gate" "$ITEM"
echo 'extra scope' >>"$LOCAL/item.md"
refuses "$gate" "$ITEM"
"$tool" start "$ITEM" "$PUBLICATION"
git switch -qc "$BRANCH"
# A card no command can read needs the owner's look; a card that lacks the link is refused even then.
UNREADABLE="$NO_COMMAND" refuses "$tool" cleanup "$ITEM" "$PUBLICATION"
grep -F -- '--card-checked' "$tmp/out"
echo other >"$tmp/other-card"
CARD="$tmp/other-card" refuses "$tool" cleanup "$ITEM" "$PUBLICATION" --card-checked
UNREADABLE="$NO_COMMAND" "$tool" link "$ITEM" "$PUBLICATION" --card-checked
UNREADABLE="$NO_COMMAND" "$tool" cleanup "$ITEM" "$PUBLICATION" --card-checked
git reset -q --hard
PENDING=1 refuses "$tool" cleanup "$ITEM" "$PUBLICATION"
test -f "$DIR/spec.md"
# Deleting the two files by hand is no cleanup: it asks neither the card nor the slices.
readonly CLEANED="$LOCAL/cleanup.json"
rm -f "$CLEANED"
git rm -q "$DIR/spec.md" "$DIR/plan.md"
git commit -qm 'feat: remove by hand'
by_hand="Publication: $ITEM $PUBLICATION $PUBLISHED
Slice outcomes: ABC-18 and ABC-19 passed
Late checks: none"
refuses landing "$IMPLEMENTATION" main "$by_hand"
grep -F 'Run feature-docs cleanup' "$tmp/out"
# On another machine the files are gone from the branch already: a repeated cleanup proves the card and the slices there.
"$tool" cleanup "$ITEM" "$PUBLICATION"
git diff --cached --quiet
landing "$IMPLEMENTATION" main "$by_hand"
jq '.sha = "other"' "$CLEANED" >"$tmp/cleaned" && cp "$tmp/cleaned" "$CLEANED"
refuses landing "$IMPLEMENTATION" main "$by_hand"
git reset -q --hard HEAD~1
"$tool" cleanup "$ITEM" "$PUBLICATION"
test ! -e "$DIR/spec.md" && test ! -e "$DIR/plan.md"
test -f docs/notes.md
git commit -qm 'feat: deliver search' -m "Publication: $ITEM $PUBLICATION $PUBLISHED
Slice outcomes: ABC-18 and ABC-19 passed
Late checks: none" -m "Refs: $ITEM"
good="$(git show -s --format=%B)"
landing "$IMPLEMENTATION" main "$good"
landing "$IMPLEMENTATION" other 'no lines'
# Only the plan's own branch can be released, so no other one lands.
refuses landing "$IMPLEMENTATION" main "$good" '.branch = "feat/ABC-17-other"'
grep -F "$BRANCH" "$tmp/out"
# The squash keeps the text under Why and What changes. Lines under another heading would be lost.
headed=$'## Why\n\nPeople search.\n\n## What changes\n\nSearch works.\n'
lines="$(sed '1,/^$/d; /^Refs:/d' <<<"$good")"
landing "$IMPLEMENTATION" main "$headed"$'\n'"$lines"
refuses landing "$IMPLEMENTATION" main "$headed"$'\n## Release\n\n'"$lines"$'\n\nMore text.'
# A merge by hand commits the message it was given, whatever the description says.
refuses landing "$IMPLEMENTATION" main "$good" '.message = "Refs: ABC-17"'
refuses landing "$IMPLEMENTATION" main "$good" '.message = ""'
landing "$IMPLEMENTATION" main 'no lines' ".message = $(jq -Rs . <<<"$good")"
# A switch to private leaves a published item shared, on this machine and on one that never started it.
echo '{"feature_docs":"private","environments":{"dev":{"branch":"main"}}}' >"$tmp/private.json"
AGENT_KIT_PROJECT="$tmp/private.json" "$tool" gate "$ITEM"
AGENT_KIT_PROJECT="$tmp/private.json" refuses landing "$IMPLEMENTATION" main 'no lines'
AGENT_KIT_PROJECT="$tmp/private.json" "$tool" gate ABC-99
unpublished=${good/"$PUBLISHED"/"${PUBLISHED//[0-9]/0}"}
refuses landing "$IMPLEMENTATION" main "$unpublished"
refuses landing "$IMPLEMENTATION" main "${good/ABC-19/ABC-20}"
refuses landing "$IMPLEMENTATION" main "${good/Late checks/Later}"
REVOKED=1 refuses landing "$IMPLEMENTATION" main "$good"
git reset -q --hard HEAD~1
refuses landing "$IMPLEMENTATION" main "$good"
git reset -q --hard ORIG_HEAD
git switch -q main
git switch -qc "fix/$ITEM-shortcut"
git commit -q --allow-empty -m 'fix: skip the plan'
refuses landing "$IMPLEMENTATION" main 'no lines'
git switch -q "$BRANCH"
git push -q origin HEAD:main
LANDED="$(git rev-parse HEAD)"; export LANDED
cd "$tmp/planner"
git pull -q --ff-only
refuses "$tool" start "$ITEM" "$PUBLICATION"
"$tool" release "$ITEM" "$PUBLICATION" "$IMPLEMENTATION" >"$tmp/release"
grep -F 'Proof:' "$tmp/release"
test "$(cat "$CARD")" = "$CARD_URL"
# A host that puts a merge commit on top of the squash: only the squash holds the lines.
git switch -q --detach "$LANDED^"
git merge -q --no-ff -m "Merge branch '$BRANCH' into 'main'" "$LANDED"
git push -q --force origin HEAD:main
squash="$LANDED"; LANDED="$(git rev-parse HEAD)"
"$tool" release "$ITEM" "$PUBLICATION" "$IMPLEMENTATION" | grep -F "Publication: $ITEM"
LANDED="$squash"
git switch -q main; git reset -q --hard origin/main
git cat-file -e "$PUBLISHED:$DIR/spec.md"
test ! -e "$LOCAL"
refuses "$tool" private "$ITEM"

# A second item lands with its files still on development, then a request of its own removes them.
other=ABC-30
other_dir="docs/features/$other-export"
git fetch -q origin
git switch -qc "docs/$other-first" origin/main
mkdir -p "$other_dir"
cp "$src/tests/fixtures/shared-spec.md" "$other_dir/spec.md"
sed "s/$ITEM-search/$other-export/; s/^Item: .*/Item: $other/" "$src/tests/fixtures/shared-plan.md" >"$other_dir/plan.md"
git add "$other_dir"
"$tool" stage "$other" >"$tmp/body"
git commit -qm 'docs: publish export' -m "Part-of: $other"
git push -q origin HEAD:main
PUBLISHED="$(git rev-parse HEAD)"; CARD_URL="https://example.invalid/project/blob/$PUBLISHED/$other_dir/spec.md"; echo "$CARD_URL" >"$CARD"
DIR="$other_dir"
export PUBLISHED CARD_URL DIR
git switch -qc "docs/$other-early"
refuses "$tool" sweep "$other" "$PUBLICATION"
git commit -q --allow-empty -m 'feat: match' -m 'Refs: ABC-18'
git commit -q --allow-empty -m 'feat: display' -m 'Refs: ABC-19'
git push -q origin HEAD:main
git switch -qc "docs/$other-cleanup"
"$tool" sweep "$other" "$PUBLICATION" >"$tmp/sweep"
grep -Fx "Cleanup: $other $PUBLICATION $PUBLISHED" "$tmp/sweep"
git commit -qm 'docs: remove the export plan'
sweep_landing() {
  jq -n --arg n "$LATE_CLEANUP" --arg body "$(cat "$tmp/sweep")" --arg head "$(git rev-parse HEAD)" \
    '{url: ("https://example.invalid/project/pull/" + $n), base: "main", body: $body, head: $head, branch: "docs/x"}' >"$tmp/snapshot"
  "$tool" landing "$other" <"$tmp/snapshot"
}
sweep_landing
echo more >docs/notes.md; git commit -qam 'docs: also this'
refuses sweep_landing

# An item that started before the switch finishes in private mode, and a project without the key asks nothing.
mkdir -p private/features/ABC-40-old
echo 'Spec: approved' >private/features/ABC-40-old/planning-handoff.md
refuses "$gate" ABC-40
"$tool" private ABC-40
"$gate" ABC-40
refuses "$tool" stage ABC-40.1
# Prose that starts with the same words is no docs request, and shared files need one.
git switch -q --detach origin/main
git switch -qc fix/ABC-41-prose
git commit -q --allow-empty -m 'fix: prose'
prose=$'Feature: dark mode for settings.\nCleanup: removed old code'
prose_landing() { jq -n --arg body "$prose" --arg head "$(git rev-parse HEAD)" \
  '{url: "https://example.invalid/project/pull/90", base: "main", body: $body, head: $head, branch: "fix/ABC-41-prose"}' | "$tool" landing ABC-41; }
prose_landing
mkdir -p docs/features/ABC-41-prose; echo Spec >docs/features/ABC-41-prose/spec.md
git add docs; git commit -qm 'docs: sneak a spec in'
refuses prose_landing
# The same for a request without an item, and for an item that stays private. An ordinary change passes both.
no_item() { jq -n --arg head "$1" '{url: "https://example.invalid/project/pull/91", base: "main", body: "x", head: $head, branch: "fix/typo"}' | "$tool" landing -; }
as_private() { jq -n --arg head "$1" '{url: "https://example.invalid/project/pull/92", base: "main", body: "x", head: $head, branch: "feat/ABC-40-old"}' | "$tool" landing ABC-40; }
printf 'Integration branch: feat/ABC-40-old\n' >private/features/ABC-40-old/playtest-handoff.md
sneak="$(git rev-parse HEAD)"; ordinary="$(git rev-parse HEAD~1)"
for ask in no_item as_private; do
  "$ask" "$ordinary"
  refuses "$ask" "$sneak"
  grep -F 'docs/features/ABC-41-prose/spec.md' "$tmp/out"
  refuses "$ask" "${sneak//[0-9]/0}"   # a diff that cannot be read is no clean diff
done
AGENT_KIT_PROJECT="$tmp/private.json" no_item "$sneak"
git reset -q --hard "$ordinary"
mkdir -p "$other_dir"; echo note >"$other_dir/note.md"
git add docs; git commit -qm 'docs: a third file'
refuses no_item "$(git rev-parse HEAD)"
echo '{}' >"$tmp/plain.json"
AGENT_KIT_PROJECT="$tmp/plain.json" "$tool" gate ABC-99
echo 'feature-docs: all tests pass'
