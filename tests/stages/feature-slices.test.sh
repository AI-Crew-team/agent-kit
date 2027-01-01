#!/usr/bin/env bash
# kit/bin/stages/feature-slices: the coordinator checks each slice request before the shared files go.
source "$(dirname "$0")/../lib/lib.sh"
readonly OK=0 REFUSED=1 USAGE=2 LABEL_AND_WANT=2
# The whole suite runs twice: with tracker IDs, and with the IDs of local children. The IDs are an argument of the second call, not
# a variable: one left in the environment would skip a run.
readonly IDS_FLAG=--ids
if [ "${1:-}" != "$IDS_FLAG" ]; then
  readonly TRACKER_IDS="ABC-17 ABC-18 ABC-19" LOCAL_IDS="12 12.1 12.2"
  rc=0
  for ids in "$TRACKER_IDS" "$LOCAL_IDS"; do
    bash "$0" "$IDS_FLAG" "$ids" || { echo "  failed with the IDs $ids"; rc=1; }
  done
  exit "$rc"
fi
read -r ITEM FIRST SECOND <<<"${2:?}"
readonly ITEM FIRST SECOND BRANCH="feat/$ITEM-search" DIR="docs/features/$ITEM-search" LOCAL="private/features/$ITEM-search"
readonly FIRST_REQUEST=91 SECOND_REQUEST=92
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home" GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
export GIT_AUTHOR_NAME=fixture GIT_AUTHOR_EMAIL=test@example.invalid GIT_COMMITTER_NAME=fixture GIT_COMMITTER_EMAIL=test@example.invalid
unset AGENT_KIT_PROJECT
mkdir -p "$HOME" "$tmp/kit/"{host,stages,gates,checks}
cp "$src/kit/bin/lib.sh" "$tmp/kit/"
cp "$src/kit/bin/stages/"{feature-slices,feature-files,project-config} "$tmp/kit/stages/"
cp "$src/kit/bin/gates/playtest-verdict" "$tmp/kit/gates/"
cp "$src/kit/bin/checks/check-ledger" "$tmp/kit/checks/"
export ANSWERS="$tmp/answers"; mkdir -p "$ANSWERS"
printf '#!/usr/bin/env bash\ncat "$ANSWERS/$2"\n' >"$tmp/kit/host/code-host"; chmod +x "$tmp/kit/host/code-host"
tool="$tmp/kit/stages/feature-slices"
git init -q -b main "$tmp/repo"; cd "$tmp/repo" || exit 1
echo '{"feature_docs":"shared"}' >agent-kit.json; echo private/ >.gitignore
mkdir -p "$DIR"; for file in spec plan; do
  sed "s/ABC-17/$ITEM/g; s/ABC-18/$FIRST/g; s/ABC-19/$SECOND/g" "$src/tests/fixtures/shared-$file.md" >"$DIR/$file.md"
done
git add -A; git commit -qm 'docs: publish'; published="$(git rev-parse HEAD)"
git switch -qc "$BRANCH"
slice() {   # slice ID FILE: a reviewed branch merged into the integration branch; sets HEAD_OF and MERGE_OF
  git switch -qc "slice/$1"; echo "$1" >"$2"; git add "$2"; git commit -qm "feat: $1"; HEAD_OF="$(git rev-parse HEAD)"
  git switch -q "$BRANCH"; git merge -q --no-ff -m "merge $1" "slice/$1"; MERGE_OF="$(git rev-parse HEAD)"
}
request() {   # request NUMBER SLICE HEAD MERGE [JQ-EDIT]
  jq -n --arg slice "$2" --arg head "$3" --arg merged "$4" --arg base "$BRANCH" '{state: "merged", base: $base, head: $head, merge_commit: $merged,
    decision: "none", unresolved: [], checks: [{name: "test", bucket: "pass"}],
    body: "Slice: \($slice)\nReviewed head: \($head)\nDoor candidates: none\nDoor: two-way\nVerdict: merge\n"}' | jq "${5:-.}" >"$ANSWERS/$1"
}
run() { local label="$1" want="$2"; shift "$LABEL_AND_WANT"; out="$("$tool" "$@" 2>&1)"; check "$label: $out" "$want" $?; }
slice "$FIRST" one; first_head="$HEAD_OF" first_merge="$MERGE_OF"
slice "$SECOND" two; second_head="$HEAD_OF" second_merge="$MERGE_OF"
first() { request "$FIRST_REQUEST" "$FIRST" "$first_head" "$first_merge" "${1:-.}"; }
first; request "$SECOND_REQUEST" "$SECOND" "$second_head" "$second_merge"
both=("$ITEM" "$published" "$FIRST=$FIRST_REQUEST" "$SECOND=$SECOND_REQUEST")

run "no local folder" "$REFUSED" "${both[@]}"
mkdir -p "$LOCAL"
mv "$ANSWERS/$SECOND_REQUEST" "$tmp/second"
run "a slice with neither request nor review" "$REFUSED" "$ITEM" "$published" "$FIRST=$FIRST_REQUEST"
mv "$tmp/second" "$ANSWERS/$SECOND_REQUEST"
run "both slices" "$OK" "${both[@]}"
[ "$(tail -1 "$LOCAL/$FIRST/review-1.md")" = 'Verdict: merge' ] || { echo "  no review file for $FIRST"; fails=$((fails+1)); }
echo 'kept' >"$LOCAL/$FIRST/review-1.md"; run "again" "$OK" "${both[@]}"
[ "$(cat "$LOCAL/$FIRST/review-1.md")" = kept ] || { echo "  overwrote a local review"; fails=$((fails+1)); }
for edit in '.state = "open"' '.base = "main"' '.decision = "changes_requested"' '.unresolved = [{}]' '.checks[0].bucket = "fail"' \
  '.checks[0].bucket = "pending"' '.checks = []' ".body |= sub(\"Slice: $FIRST\"; \"Slice: $SECOND\")" '.body |= sub("Verdict: merge"; "Verdict: fix first")' \
  '.body |= sub("Reviewed head: ...."; "Reviewed head: zzzz")' '.body |= sub("Door: two-way\n"; "")' '.body |= sub("Door candidates: none"; "Door candidates: db/1.sql")' \
  '.body += "Verdict: merge\n"' '.merge_commit = null'; do
  first "$edit"; run "refuses $edit" "$REFUSED" "${both[@]}"
done
first '.body |= sub("Door candidates: none\nDoor: two-way"; "Door candidates: db/1.sql\nDoor: two-way (reason: adds an unused column)")'
run "a door with its reason" "$OK" "${both[@]}"
request "$FIRST_REQUEST" "$FIRST" "$second_head" "$second_merge"; request "$SECOND_REQUEST" "$SECOND" "$first_head" "$first_merge"
run "the wrong order" "$REFUSED" "${both[@]}"
first; request "$SECOND_REQUEST" "$SECOND" "$second_head" "$second_merge"
run "a slice reviewed here" "$OK" "$ITEM" "$published" "$FIRST=$FIRST_REQUEST"
printf 'Verdict: fix first\n' >"$LOCAL/$SECOND/review-10.md"; printf 'Verdict: merge\n' >"$LOCAL/$SECOND/review-2.md"
run "its last review counts" "$REFUSED" "$ITEM" "$published" "$FIRST=$FIRST_REQUEST"
run "an unknown slice" "$REFUSED" "$ITEM" "$published" "ABC-99=$FIRST_REQUEST"
run "a slice twice" "$REFUSED" "${both[@]}" "$FIRST=$SECOND_REQUEST"
run "a bare number" "$REFUSED" "$ITEM" "$published" "$FIRST_REQUEST"
run "a short commit" "$USAGE" "$ITEM" abc123
# The plan is corrected after the first slice is in, and the branch takes the correction over.
git switch -q main; echo 'A correction.' >>"$DIR/spec.md"; git commit -qam 'docs: correct'; corrected="$(git rev-parse HEAD)"
git switch -q "$BRANCH"; git merge -q -m 'merge main' main
rm -r "${LOCAL:?}/$SECOND"
run "slices from before a correction" "$OK" "$ITEM" "$corrected" "$FIRST=$FIRST_REQUEST" "$SECOND=$SECOND_REQUEST"
gone="${first_head//[0-9]/e}"; first ".head = \"$gone\" | .body |= sub(\"Reviewed head: .*\"; \"Reviewed head: $gone\")"
run "a reviewed head the host lost needs a check of the merge" "$REFUSED" "${both[@]}"
contains "it names the check" "check-commit $first_merge" "$out"; first
git switch -q main; run "another branch" "$REFUSED" "${both[@]}"
# Slices that slices/slice-run built and merged: no request; the slice folder holds its brief, numbered reviews and result.
git switch -q "$BRANCH"
mkdir -p "$LOCAL/slice-run"
for one in "$FIRST:$first_head:$first_merge" "$SECOND:$second_head:$second_merge"; do
  IFS=: read -r id head merge <<<"$one"
  rm -rf "${LOCAL:?}/$id"; mkdir -p "$LOCAL/$id"
  echo brief >"$LOCAL/$id/brief.md"
  printf 'Verdict: fix first\n' >"$LOCAL/$id/review-1.md"; printf 'Verdict: merge\n' >"$LOCAL/$id/review-2.md"
  printf 'Result: done\nAttempt: %s-%s-a1-0123abcd\nHead: %s\nQuestion: \n' "$ITEM" "$id" "$head" >"$LOCAL/$id/result.md"
  jq -n --arg s "$id" --arg h "$head" --arg m "$merge" '{slice: $s, state: "merged", runner: "claude", head: $h, merge: $m, check: "2026-12-31T00:00:00Z"}' >"$LOCAL/slice-run/$id.json"
done
run "slices that slice-run built" "$OK" "$ITEM" "$corrected"
[ "$fails" -eq 0 ] || exit 1
