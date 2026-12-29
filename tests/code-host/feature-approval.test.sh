#!/usr/bin/env bash
# kit/bin/host/feature-approval: a real remote with a docs request, and host answers from fake gh and glab.
source "$(dirname "$0")/../lib/lib.sh"
readonly REFUSED=1 USAGE=2 OK=0 LABEL_AND_WANT=2 NO_LIST='[]' TEXT_LIST='["1234"]' FLAG_LIST='[true]' NULL_LIST=null
readonly AFTER_PUSH_ELSEWHERE="2027-01-02T12:30:00.000+02:00"   # another time zone
readonly ITEM=ABC-17 NUMBER=81 APPROVER=1234 OTHER=9999
readonly DIR="docs/features/ABC-17-search"
readonly GITHUB=https://github.example.invalid/owner/repo GITLAB=https://gitlab.example.invalid/group/sub/project
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=test@example.invalid
unset AGENT_KIT_PROJECT
mkdir -p "$HOME" "$tmp/kit/"{host,stages,gates} "$tmp/path"
cp "$src/kit/bin/lib.sh" "$tmp/kit/"
cp "$src/kit/bin/host/feature-approval" "$tmp/kit/host/"
cp "$src/kit/bin/stages/"{feature-files,project-config} "$tmp/kit/stages/"
cp "$src/kit/bin/gates/playtest-verdict" "$tmp/kit/gates/"
tool="$tmp/kit/host/feature-approval"
export ANSWERS="$tmp/answers"; mkdir -p "$ANSWERS"
cat >"$tmp/kit/host/code-host" <<'HOST'
#!/usr/bin/env bash
cat "$ANSWERS/snapshot"
HOST
cat >"$tmp/path/gh" <<'HOST'
#!/usr/bin/env bash
# The real gh turns the review list into one object per line, as --jq asks.
case "$*" in
  *"/reviews"*) jq -c '.[] | {state, commit: .commit_id, user: .user.id}' "$ANSWERS/reviews" ;;
  *"/contents/"*) echo "{\"sha\": \"$(cat "$ANSWERS/blob")\"}" ;;
  *"/pulls/"*) echo "{\"user\": {\"id\": $(cat "$ANSWERS/author")}}" ;;
  *) exit 1 ;;
esac
HOST
cat >"$tmp/path/glab" <<'HOST'
#!/usr/bin/env bash
case "$*" in
  *"group%2Fsub%2Fproject/merge_requests/"*"/approvals") cat "$ANSWERS/approvals" ;;
  *"/versions") cat "$ANSWERS/versions" ;;
  *"/repository/files/"*plan.md*) echo "{\"blob_id\": \"$(cat "$ANSWERS/plan-blob")\"}" ;;
  *"/repository/files/"*) echo "{\"blob_id\": \"$(cat "$ANSWERS/blob")\"}" ;;
  *"/merge_requests/"*) echo "{\"author\": {\"id\": $(cat "$ANSWERS/author")}}" ;;
  *) exit 1 ;;
esac
HOST
chmod +x "$tmp/kit/host/code-host" "$tmp/path/"*
export PATH="$tmp/path:$PATH"

git init -q --bare -b main "$tmp/remote"
git clone -q "$tmp/remote" "$tmp/repo" 2>/dev/null
cd "$tmp/repo" || exit 1
adapter() { printf '{"feature_docs":"shared","feature_docs_approvers":%s,"environments":{"dev":{"branch":"main"}}}\n' "$1"; }
adapter "[$APPROVER]" >agent-kit.json
git add -A; git commit -qm setup; git push -q origin main
git switch -qc docs/ABC-17-first
mkdir -p "$DIR"
cp "$src/tests/fixtures/shared-spec.md" "$DIR/spec.md"; cp "$src/tests/fixtures/shared-plan.md" "$DIR/plan.md"
git add -A; git commit -qm 'docs: draft'
head="$(git rev-parse HEAD)"
git push -q origin "HEAD:refs/pull/$NUMBER/head" "HEAD:refs/merge-requests/$NUMBER/head"
git switch -q main; git merge -q --squash docs/ABC-17-first >/dev/null; git commit -qm 'docs: publish'
git push -q origin main 2>/dev/null
merged="$(git rev-parse HEAD)"
git rev-parse "$merged:$DIR/spec.md" >"$ANSWERS/blob"

body="Feature: $ITEM
Spec: $DIR/spec.md
Plan: $DIR/plan.md"
snapshot() {   # snapshot URL [JQ-EDIT]
  jq -n --arg url "$1" --arg body "$body" --arg head "$head" --arg merged "$merged" \
    '{url: $url, state: "merged", base: "main", body: $body, head: $head, merge_commit: $merged}' | jq "${2:-.}" >"$ANSWERS/snapshot"
}
review() { jq -n --arg s "$1" --arg c "$2" --argjson u "$3" '{state: $s, commit_id: $c, user: {id: $u}}'; }
reviews() { jq -s . >"$ANSWERS/reviews"; }
run() {   # run LABEL WANT ARGS...
  local label="$1" want="$2"; shift "$LABEL_AND_WANT"
  out="$("$tool" "$@" 2>&1)"; check "$label: $out" "$want" $?
}
github() { snapshot "$GITHUB/pull/$NUMBER" "${1:-.}"; }
gitlab() { snapshot "$GITLAB/-/merge_requests/$NUMBER" "${1:-.}"; }
echo "$OTHER" >"$ANSWERS/author"

github; review APPROVED "$head" "$APPROVER" | reviews
run "an approver accepted the head" "$OK" "$ITEM" "$NUMBER"
[ "$(jq -r .url <<<"$out")" = "$GITHUB/blob/$merged/$DIR/spec.md" ] || { echo "  link: $out"; fails=$((fails+1)); }
[ "$(jq -r .head <<<"$out")" = "$head" ] || { echo "  head: $out"; fails=$((fails+1)); }

echo '[]' >"$ANSWERS/reviews"; run "no review" "$REFUSED" "$ITEM" "$NUMBER"
review APPROVED "$head" "$OTHER" | reviews; run "someone else approved" "$REFUSED" "$ITEM" "$NUMBER"
review APPROVED "$merged" "$APPROVER" | reviews; run "an older head was approved" "$REFUSED" "$ITEM" "$NUMBER"
{ review APPROVED "$head" "$APPROVER"; review DISMISSED "$head" "$APPROVER"; } | reviews; run "a dismissed approval" "$REFUSED" "$ITEM" "$NUMBER"
{ review APPROVED "$head" "$APPROVER"; review CHANGES_REQUESTED "$head" "$APPROVER"; } | reviews
run "changes requested later" "$REFUSED" "$ITEM" "$NUMBER"
run "chat approval cannot override that" "$REFUSED" "$ITEM" "$NUMBER" --owner-head "$head"
{ review APPROVED "$head" "$APPROVER"; review COMMENTED "$head" "$APPROVER"; } | reviews; run "a later comment keeps the approval" "$OK" "$ITEM" "$NUMBER"

echo '[]' >"$ANSWERS/reviews"
run "chat approval of someone else's request" "$REFUSED" "$ITEM" "$NUMBER" --owner-head "$head"
echo "$APPROVER" >"$ANSWERS/author"
run "the approver's own request needs a yes in chat" "$REFUSED" "$ITEM" "$NUMBER"
run "the approver's own request with that yes" "$OK" "$ITEM" "$NUMBER" --owner-head "$head"
run "a yes for another head" "$REFUSED" "$ITEM" "$NUMBER" --owner-head "$merged"
echo "$OTHER" >"$ANSWERS/author"

review APPROVED "$head" "$APPROVER" | reviews
for edit in '.state = "open"' '.base = "other"' '.merge_commit = null' '.body = "Feature: ABC-18"' '.body += "\nFeature: ABC-17"' \
  '.body |= sub("spec.md"; "other.md")' '.url = "https://example.invalid/elsewhere"' '.head = .merge_commit'; do
  github "$edit"; run "refuses $edit" "$REFUSED" "$ITEM" "$NUMBER"
done
github; echo 0000 >"$ANSWERS/blob"; run "the host shows another file" "$REFUSED" "$ITEM" "$NUMBER"
git rev-parse "$merged:$DIR/spec.md" >"$ANSWERS/blob"
run "another item" "$REFUSED" ABC-18 "$NUMBER"
run "an unsafe ID" "$USAGE" ../ABC "$NUMBER"
run "a request that is no number" "$USAGE" "$ITEM" 81x
github '.state = "open" | .merge_commit = null'
run "an open request before it lands" "$OK" "$ITEM" "$NUMBER" --open
[ "$(jq -r .sha <<<"$out")" = "$head" ] || { echo "  open sha: $out"; fails=$((fails+1)); }

gitlab
approved_at() { jq -n --argjson u "$APPROVER" --arg at "$1" '{approved_by: [{user: {id: $u}, approved_at: $at} | if $at == "" then del(.approved_at) else . end]}' >"$ANSWERS/approvals"; }
versions() { jq -n --arg head "$1" --arg old "$merged" '[{head_commit_sha: $head, created_at: "2027-01-02T10:00:00.000Z"}, {head_commit_sha: $old, created_at: "2027-01-01T10:00:00.000Z"}]' >"$ANSWERS/versions"; }
versions "$head"; approved_at "$AFTER_PUSH_ELSEWHERE"
run "GitLab does not attest the head" "$REFUSED" "$ITEM" "$NUMBER"
contains "GitLab names the head to show" "$head" "$out"
run "GitLab with a yes in chat" "$OK" "$ITEM" "$NUMBER" --owner-head "$head"
[ "$(jq -r .url <<<"$out")" = "$GITLAB/-/blob/$merged/$DIR/spec.md" ] || { echo "  GitLab link: $out"; fails=$((fails+1)); }
git rev-parse "$merged:$DIR/plan.md" >"$ANSWERS/plan-blob"
approved_at 2027-01-01T11:00:00.000Z; run "GitLab approval of an older head" "$REFUSED" "$ITEM" "$NUMBER" --owner-head "$head"
approved_at 2027-01-02T10:00:00.000Z; run "GitLab approval at the moment of the push" "$REFUSED" "$ITEM" "$NUMBER" --owner-head "$head"
approved_at ""; run "GitLab without approval times" "$REFUSED" "$ITEM" "$NUMBER" --owner-head "$head"
approved_at 2027-01-02T11:00:00.000Z
versions "$merged"; run "GitLab without a version for the head" "$REFUSED" "$ITEM" "$NUMBER" --owner-head "$head"
# GitLab deletes the ref of a merged request later. A fresh clone never had its head.
versions "$head"
git push -q origin ":refs/merge-requests/$NUMBER/head" ":refs/pull/$NUMBER/head"
git clone -q --no-local --single-branch "file://$tmp/remote" "$tmp/late" 2>/dev/null
if git -C "$tmp/late" cat-file -e "$head" 2>/dev/null; then echo "  the late clone has the head"; fails=$((fails+1)); fi
cd "$tmp/late" || exit 1
run "GitLab after the ref is gone" "$OK" "$ITEM" "$NUMBER" --owner-head "$head"
echo 0000 >"$ANSWERS/plan-blob"; run "and the host shows another plan at the head" "$REFUSED" "$ITEM" "$NUMBER" --owner-head "$head"
run "an open request needs its head" "$REFUSED" "$ITEM" "$NUMBER" --open --owner-head "$head"
cd "$tmp/repo" || exit 1
git push -q origin "$head:refs/merge-requests/$NUMBER/head" "$head:refs/pull/$NUMBER/head"
echo '{"approved_by": []}' >"$ANSWERS/approvals"
run "GitLab approval withdrawn" "$REFUSED" "$ITEM" "$NUMBER" --owner-head "$head"

github
adapter "[$OTHER, $APPROVER]" >agent-kit.json; review APPROVED "$head" "$OTHER" | reviews
run "an approver added only in this clone" "$REFUSED" "$ITEM" "$NUMBER"
git checkout -q agent-kit.json; review APPROVED "$head" "$APPROVER" | reviews
echo 'A later edit.' >>"$DIR/plan.md"; git commit -qam 'docs: newer plan'; git push -q origin main 2>/dev/null
run "a newer plan on development" "$REFUSED" "$ITEM" "$NUMBER"
git rm -q "$DIR/spec.md" "$DIR/plan.md"; git commit -qm 'feat: done'; git push -q origin main 2>/dev/null
run "the files left development" "$REFUSED" "$ITEM" "$NUMBER"
run "the release still reads it" "$OK" "$ITEM" "$NUMBER" --historical
# A switch to private drops the list, and what was published before keeps the one it was merged under.
echo '{"feature_docs":"private","environments":{"dev":{"branch":"main"}}}' >agent-kit.json; git commit -qam 'chore: go private'; git push -q origin main 2>/dev/null
run "after a switch to private" "$OK" "$ITEM" "$NUMBER" --historical
for list in "$NO_LIST" "$TEXT_LIST" "$FLAG_LIST" "$NULL_LIST"; do
  adapter "$list" >agent-kit.json; git commit -qam "chore: approvers"; git push -q origin main 2>/dev/null
  run "approvers $list" "$REFUSED" "$ITEM" "$NUMBER" --historical
done
[ "$fails" -eq 0 ] || exit 1
