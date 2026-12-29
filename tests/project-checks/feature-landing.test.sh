#!/usr/bin/env bash
# kit/project-checks/feature-landing.sh: what an older kit let through is found from Git alone.
source "$(dirname "$0")/../lib/lib.sh"
readonly PASS=0 FAIL=1 SKIP=2
readonly ITEM=ABC-17 DIR=docs/features/ABC-17-search REQUEST=81
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=test@example.invalid
git init -q -b main "$tmp/repo"; cd "$tmp/repo" || exit 1
run() { out="$(bash "$src/kit/project-checks/feature-landing.sh" "$tmp/repo" 2>&1)"; check "$1: $out" "$2" $?; }
commit() { git add -A; git commit -q --allow-empty -m "$1" -m "${2:-more}"; }
run "no adapter" "$SKIP"
echo '{}' >agent-kit.json; run "no key" "$SKIP"
echo '{"feature_docs":"private"}' >agent-kit.json; run "private" "$SKIP"
echo '{"feature_docs":"shared"}' >agent-kit.json; commit setup; setup="$(git rev-parse HEAD)"; run "nothing published" "$PASS"
mkdir -p "$DIR"; cp "$src/tests/fixtures/shared-spec.md" "$DIR/spec.md"; cp "$src/tests/fixtures/shared-plan.md" "$DIR/plan.md"
commit 'docs: publish' "Part-of: $ITEM"; published="$(git rev-parse HEAD)"; run "published" "$PASS"
echo 'See private/features/x' >>"$DIR/plan.md"; run "a local path" "$FAIL"; contains "a local path" "$DIR/plan.md" "$out"; git checkout -q .
git rm -q --cached "$DIR/plan.md"; run "one file" "$FAIL"; git reset -q --hard
commit 'fix: other work' 'Refs: ABC-170'; run "another item" "$PASS"
land() {   # land BODY: the squash that removes the files; undone by the caller
  git rm -q "$DIR/spec.md" "$DIR/plan.md"; commit 'feat: search' "$1"
}
before="$(git rev-parse HEAD)"
land "Refs: $ITEM"; run "a landing from an older kit" "$FAIL"; contains "it names the item" "lands $ITEM" "$out"; git reset -q --hard "$before"
land "Publication: $ITEM $REQUEST $setup"$'\n\n'"Refs: $ITEM"; run "a commit without the plan" "$FAIL"; git reset -q --hard "$before"
land "Publication: ABC-18 $REQUEST $published"$'\n\n'"Refs: $ITEM"; run "another item's publication" "$FAIL"; git reset -q --hard "$before"
git switch -qc feat/ABC-17-search; land "Publication: $ITEM $REQUEST $published"$'\n\n'"Refs: $ITEM"
git switch -q main; git merge -q --no-ff -m 'merge the request' feat/ABC-17-search; run "a merge on top of the squash" "$PASS"
commit 'fix: a later repair' "Refs: $ITEM"; run "work after the cleanup" "$PASS"
[ "$fails" -eq 0 ] || exit 1
