#!/usr/bin/env bash
# In a project with shared feature docs, an item whose spec or plan is only in its local handoff folder cannot go on to
# implementation. The setting is the development branch's, as last fetched, so a checkout that is behind cannot skip it.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_BLOCKED=3
readonly EXIT_REFUSED=1
readonly ITEM=ABC-17 SLICE=ABC-19 KEYED=ABC-30 NUMBERED=12 PROSE_NUMBER=31 SMALL=ABC-50
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid
export GIT_COMMITTER_NAME="$GIT_AUTHOR_NAME" GIT_COMMITTER_EMAIL="$GIT_AUTHOR_EMAIL"
unset AGENT_KIT_PROJECT
mkdir -p "$HOME"
tool="$src/kit/bin/stages/feature-docs"
gate="$src/kit/bin/gates/spec-approved"

# adapter JSON_MEMBERS: agent-kit.json with the dev branch and those members.
adapter() { printf '{%s"environments":{"dev":{"branch":"develop"}}}\n' "$1" >agent-kit.json; }
readonly SHARED='"feature_docs":"shared",' PRIVATE='"feature_docs":"private",'
# publish MEMBERS: commits the adapter on the remote's dev branch and fetches it.
publish() {
  git switch -q develop; adapter "$1"; git add agent-kit.json; git commit -qm "chore: setting" -- agent-kit.json; git push -q origin develop
}
# spec ITEM FILE...: writes those files into the item's local folder.
spec() {
  local id="$1" f; shift
  mkdir -p "private/features/$id-thing"
  for f in "$@"; do echo "Spec: approved" >"private/features/$id-thing/$f"; done
}
# The short plan /build and the fast track write into item.md for an XS or S (kit/docs/stages.md, "What done means").
readonly ITEM_FACTS='Title: thing\nSize: S (owner, 2027-01-02)\nDoor: two-way (guess: a label, 2027-01-02)\n'
readonly PLAN_LINES='1. A label shows.\n   Proof: test | open the page | the label\n## Must not break\nnone (one label)\n'
# small TEXT: writes the small item's item.md; TEXT may hold \n and \r.
small() { mkdir -p "private/features/$SMALL-thing"; printf '%b' "$1" >"private/features/$SMALL-thing/item.md"; }
forget() { rm -f "private/features/$1-thing/"*; rmdir "private/features/$1-thing"; }
# verdict BRANCH [SCOPE] [PATH...]: the check's exit code; its output goes to $tmp/out.
verdict() { local b="$1" s="${2:-index}"; shift; [ $# -eq 0 ] || shift; "$tool" check "$b" "$s" "$@" >"$tmp/out" 2>&1; echo $?; }
is() { [ "$2" = "$3" ] || { echo "  $1: expected $2, got $3: $(cat "$tmp/out")"; fails=$((fails+1)); }; }

git init -q --bare -b develop "$tmp/remote"
git clone -q "$tmp/remote" "$tmp/work" 2>/dev/null
cd "$tmp/work" || exit 1
git switch -qc develop
echo private/ >.gitignore
adapter ""
git add .gitignore agent-kit.json; git commit -qm "chore: setup"; git push -q origin develop
old="$(git rev-parse HEAD)"   # a commit from before the project shared its docs
publish "$SHARED"

git switch -qc "feat/$ITEM-thing"
echo code >app.js; git add app.js
is "no spec anywhere" 0 "$(verdict "feat/$ITEM-thing")"
spec "$ITEM" brief.md report.md trial.log session.md item.md
is "trial notes and briefs are no spec" 0 "$(verdict "feat/$ITEM-thing")"
for f in spec.md plan.md planning-handoff.md; do
  spec "$ITEM" "$f"
  is "a local $f blocks" "$EXIT_BLOCKED" "$(verdict "feat/$ITEM-thing")"
  rm "private/features/$ITEM-thing/$f"
done
spec "$ITEM" spec.md plan.md
is "blocked" "$EXIT_BLOCKED" "$(verdict "feat/$ITEM-thing")"
out="$(cat "$tmp/out")"
contains "names the files" "private/features/$ITEM-thing/spec.md" "$out"
contains "names the publishing step" "feature-docs stage $ITEM" "$out"
contains "names the opt-out" "feature-docs private $ITEM" "$out"
is "the current branch when none is named" "$EXIT_BLOCKED" "$(verdict "")"
is "a slice counts for its parent" "$EXIT_BLOCKED" "$(verdict "feat/$ITEM.2-part")"
is "a docs branch passes" 0 "$(verdict "docs/$ITEM-first")"
is "no item in the name passes" 0 "$(verdict "feat/thing")"
is "the dev branch passes" 0 "$(verdict develop)"
spec 0 spec.md
is "id 0 passes" 0 "$(verdict "fix/0-thing")"
spec "$NUMBERED" spec.md
is "a numbered item blocks" "$EXIT_BLOCKED" "$(verdict "feat/$NUMBERED-thing")"

# An XS or S keeps its short plan in item.md: a numbered line under `## Done when` makes the file a plan.
small "$ITEM_FACTS"
is "an item.md with facts only passes" 0 "$(verdict "feat/$SMALL-thing")"
small "$ITEM_FACTS\nAn idea: 1. show a label. The Done when lines come later.\n"
is "an idea in an item.md passes" 0 "$(verdict "feat/$SMALL-thing")"
small "$ITEM_FACTS## Done when\n\n## Notes\n1. ask the owner\n"
is "an empty Done when section passes" 0 "$(verdict "feat/$SMALL-thing")"
small "$ITEM_FACTS## Done when\r\n\r\n1. A label shows.\r\n"
is "a plan with Windows line ends blocks" "$EXIT_BLOCKED" "$(verdict "feat/$SMALL-thing")"
small "$ITEM_FACTS## Done when\n$PLAN_LINES"
is "a plan in item.md blocks" "$EXIT_BLOCKED" "$(verdict "feat/$SMALL-thing")"
out="$(cat "$tmp/out")"
contains "names item.md" "(private/features/$SMALL-thing/item.md)" "$out"
contains "names the publishing step for a small item" "feature-docs stage $SMALL" "$out"
contains "names the opt-out for a small item" "feature-docs private $SMALL" "$out"
is "a small item's docs pass" 0 "$(verdict "feat/$SMALL-thing" paths +docs/notes.md)"
is "a small item's docs branch passes" 0 "$(verdict "docs/$SMALL-first")"
is "another item's commit passes" 0 "$(verdict "feat/ABC-51-thing")"
"$tool" private "$SMALL" >"$tmp/out" 2>&1; is "feature-docs private for a small item" 0 "$?"
is "a small item kept private passes" 0 "$(verdict "feat/$SMALL-thing")"
rm "private/features/$SMALL-thing/feature-docs-private"
git switch -q develop; mkdir -p "docs/features/$SMALL-thing"; echo s >"docs/features/$SMALL-thing/spec.md"
git add docs/features; git commit -qm "docs: publish" -- docs/features; git push -q origin develop; git switch -q "feat/$ITEM-thing"
is "a published small item passes" 0 "$(verdict "feat/$SMALL-thing")"
forget "$SMALL"

# A slice with its own tracker ID: the parent's build order, or a folder inside the parent's, names it.
printf '## Build order\n1. ABC-18\n2. %s\n' "$SLICE" >>"private/features/$ITEM-thing/plan.md"
is "a slice in the parent's build order" "$EXIT_BLOCKED" "$(verdict "feat/$SLICE-part")"
is "another item is not that slice" 0 "$(verdict "feat/ABC-1-part")"
mkdir -p "private/features/$ITEM-thing/$KEYED"
printf '## Slices\n- %s screens in the admin app\n## Build order\n- %s screens\n' "$PROSE_NUMBER" "$PROSE_NUMBER" >>"private/features/$ITEM-thing/plan.md"
is "a number in a plan's prose is no slice" 0 "$(verdict "fix/$PROSE_NUMBER-typo")"
is "a slice with a folder in the parent's" "$EXIT_BLOCKED" "$(verdict "feat/$KEYED-part")"

# Only a change of more than docs.
git reset -q; mkdir -p docs; echo n >docs/notes.md; echo r >README.md; git add docs/notes.md README.md
is "a docs commit passes" 0 "$(verdict "feat/$ITEM-thing")"
is "unstaged code counts once it will be added" "$EXIT_BLOCKED" "$(verdict "feat/$ITEM-thing" all)"
is "a named code file that will be added" "$EXIT_BLOCKED" "$(verdict "feat/$ITEM-thing" index +app.js)"
is "a named docs file that will be added" 0 "$(verdict "feat/$ITEM-thing" index +docs/notes.md)"
git commit -qm "docs: notes"
is "a request of docs only passes" 0 "$(verdict "feat/$ITEM-thing" request)"
git add app.js; git commit -qm "feat: code"
is "a request with code is blocked" "$EXIT_BLOCKED" "$(verdict "feat/$ITEM-thing" request)"
echo more >>app.js; git add app.js

# The opt-out, and a publication.
"$tool" private "$ITEM" >"$tmp/out" 2>&1; is "feature-docs private" 0 "$?"
is "a kept-private item passes" 0 "$(verdict "feat/$ITEM-thing")"
is "and so does its slice" 0 "$(verdict "feat/$SLICE-part")"
rm "private/features/$ITEM-thing/feature-docs-private"
git stash push -q -m check -- app.js
git switch -q develop; mkdir -p "docs/features/$ITEM-thing"; echo s >"docs/features/$ITEM-thing/spec.md"
git add docs/features; git commit -qm "docs: publish"; git push -q origin develop
git switch -q "feat/$ITEM-thing"
is "a published item passes" 0 "$(verdict "feat/$ITEM-thing" request)"
git switch -q develop; git rm -qr "docs/features/$ITEM-thing"; git commit -qm "docs: clean up"; git push -q origin develop
git switch -q "feat/$ITEM-thing"
is "a publication that was cleaned up still counts" 0 "$(verdict "feat/$ITEM-thing" request)"
git stash apply -q

# History still counts when the dev branch was fast-forwarded over a merge whose first parent never held the files.
git stash push -q -m forward -- app.js
git switch -qc other "$old"; git commit -q --allow-empty -m "chore: other"
git switch -q develop; git switch -qc publishing
spec ABC-40 spec.md; mkdir -p docs/features/ABC-40-thing; echo s >docs/features/ABC-40-thing/spec.md; git add docs/features; git commit -qm "docs: publish"
git rm -qr docs/features/ABC-40-thing; git commit -qm "docs: clean up"
git switch -q other; git merge -q --no-ff -s ours publishing -m "merge" ; git switch -q develop; git merge -q --ff-only other; git push -q origin develop
git switch -qc feat/ABC-40-thing; echo code >forty.js; git add forty.js
is "a publication behind a merge still counts" 0 "$(verdict "")"
git reset -q --hard; git switch -q "feat/$ITEM-thing"; git stash apply -q
git switch -q develop 2>/dev/null; git reset -q --hard; publish "$SHARED"; git switch -q "feat/$ITEM-thing" 2>/dev/null

# An old checkout: its own agent-kit.json has no feature_docs.
git reset -q --hard
spec "$KEYED" spec.md
git switch -qc "feat/$KEYED-old" "$old"
echo code >old.js; git add old.js
is "an old checkout is blocked by the dev branch's setting" "$EXIT_BLOCKED" "$(verdict "")"
"$gate" "$KEYED" >"$tmp/out" 2>&1; is "spec-approved in an old checkout" "$EXIT_REFUSED" "$?"

# Offline: the last fetched state, with no fetch.
git remote set-url origin "$tmp/gone"
is "offline it still blocks" "$EXIT_BLOCKED" "$(verdict "")"
git remote set-url origin "$tmp/remote"

# The dev branch's setting counts in both directions, and without a remote the checkout's does.
git reset -q --hard; publish "$PRIVATE"; git switch -q "feat/$KEYED-old"; echo code >old.js; git add old.js
is "private on the dev branch never blocks" 0 "$(verdict "")"
mkdir -p private/features/ABC-52-thing; printf '%b' "$ITEM_FACTS## Done when\n$PLAN_LINES" >private/features/ABC-52-thing/item.md
is "nor for a plan in item.md" 0 "$(verdict feat/ABC-52-thing)"
publish ""; git switch -q "feat/$KEYED-old"; git reset -q; adapter "$SHARED"; git add old.js
is "no key on the dev branch never blocks" 0 "$(verdict "")"
git remote remove origin
is "with no remote the checkout's setting counts" "$EXIT_BLOCKED" "$(verdict "")"
adapter ""
is "with no remote and no key nothing blocks" 0 "$(verdict "")"

# A checkout from before the adapter existed: the remote's default branch says which branch is development.
git remote add origin "$tmp/remote"; git fetch -q origin
git switch -q develop; git reset -q --hard origin/develop; publish "$SHARED"
git push -q origin develop:refs/heads/main; git fetch -q origin; git remote set-head origin main
git switch -q --orphan "feat/$KEYED-bare"; git rm -rfq --cached . >/dev/null 2>&1; rm -f agent-kit.json; echo private/ >.gitignore
echo code >bare.js; git add bare.js .gitignore; spec "$KEYED" spec.md
is "a checkout with no agent-kit.json follows the dev branch" "$EXIT_BLOCKED" "$(verdict "")"
git commit -qm "feat: bare"

# The approvers' file is read also when $AGENT_KIT_PROJECT names one.
echo '{"environments":{"dev":{"branch":"develop"}}}' >"$tmp/named.json"
got="$(AGENT_KIT_PROJECT="$tmp/named.json" bash -c 'source "$1"; committed_dev_adapter | jq -r .feature_docs' _ "$src/kit/bin/lib.sh")"
[ "$got" = shared ] || { echo "  committed_dev_adapter with \$AGENT_KIT_PROJECT: '$got'"; fails=$((fails+1)); }

# A private layout: agent-kit.json is not committed.
git init -q -b main "$tmp/hidden"; cd "$tmp/hidden" || exit 1
echo private/ >.gitignore; git add .gitignore; git commit -qm "chore: setup"
mkdir -p private; echo '{"feature_docs":"shared"}' >private/agent-kit.json
git switch -qc "feat/$ITEM-thing"; echo code >app.js; git add app.js; spec "$ITEM" spec.md
is "a private layout that shares is blocked" "$EXIT_BLOCKED" "$(verdict "")"

# open-request refuses before it pushes anything.
cd "$tmp/work" || exit 1; git reset -q --hard; git fetch -q origin
publish "\"code_host\":{\"open_item\":\"touch $tmp/opened\"},$SHARED"
git switch -qc "feat/$KEYED-request"; echo code >req.js; git add req.js; git commit -qm "feat: req"
printf 'feat: thing\n\nWhy.\n' | "$src/kit/bin/host/open-request" --no-check >"$tmp/out" 2>&1
is "open-request is refused" "$EXIT_REFUSED" "$?"
contains "it says why" "feature-docs private $KEYED" "$(cat "$tmp/out")"
[ ! -e "$tmp/opened" ] || { echo "  the adapter opened the request"; fails=$((fails+1)); }

[ "$fails" -eq 0 ] && echo "feature-docs-check: all tests pass"
exit "$fails"
