#!/usr/bin/env bash
# kit/bin/landing/landing-message CR --item N [--body-only] [--allow-empty-body]: the squash commit message of a landing, composed
# from the change request's title and description, never from the code host's default. A project's own driver stands in for
# the host: its snapshot prints the title and body kept in a file per change request. Every name is made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_REFUSED=1
readonly EXIT_USAGE=2
readonly CR_BOTH=1
readonly CR_NEITHER=2
readonly CR_EMPTY=3
readonly CR_BAD_TITLE=4
readonly CR_REFS=5
readonly CR_LONG=6
readonly CR_OTHER_REFS=7
readonly CR_STOP_AT_NEXT=8
readonly ITEM=751
readonly ITEM_KEY=ABC-12
readonly OTHER_ITEM=12
readonly CR_MISSING=99
readonly LINE_CAP=40
readonly LONG_LINES=60
readonly SFX="(#$ITEM)"   # the landing title ends with the task id
readonly SFX_KEY="($ITEM_KEY)"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset AGENT_KIT_PROJECT
lm="$src/kit/bin/landing/landing-message"
repo="$tmp/repo"; mkdir -p "$repo/crs"
git init -q -b main "$repo"
git -C "$repo" config user.email t@example.com; git -C "$repo" config user.name t
cat >"$repo/driver.sh" <<'DRV'
#!/bin/sh
[ "$1" = snapshot ] && [ -f "crs/$2.json" ] && { cat "crs/$2.json"; exit 0; }
echo "no such change request" >&2; exit 2
DRV
printf '{"code_host": {"driver": "sh driver.sh"}}\n' >"$repo/agent-kit.json"
git -C "$repo" add -A; git -C "$repo" commit -q -m base
cr() {   # cr NUMBER TITLE DESCRIPTION
  jq -nc --arg t "$2" --arg b "$3" '{title: $t, body: $b, head: "x", base: "main"}' >"$repo/crs/$1.json"
}
run() { ( cd "$repo" && "$lm" "$@" 2>&1 ); }

cr "$CR_BOTH" "feat: add the login page" $'## Why\n\nPeople cannot sign in without the page.\n\n## What changes\n\n- The login page exists.\n- It shows an error.\n\n## Can it be undone\n\nTwo-way\n\n## How to check it\n\nOpen /login.'
out="$(run "$CR_BOTH" --item "$ITEM")"; rc=$?; check "both sections" 0 "$rc"
check "title, Why and What changes text, trailer" $'feat: add the login page '"$SFX"$'\n\nPeople cannot sign in without the page.\n\n- The login page exists.\n- It shows an error.\n\nRefs: #'"$ITEM" "$out"
lacks "headings are not in the body" "## " "$out"
lacks "other sections are left out" "Open /login" "$out"
out="$(run "$CR_BOTH" --item "$ITEM_KEY")"; check "an id that is not all digits has no #" $'feat: add the login page '"$SFX_KEY"$'\n\nPeople cannot sign in without the page.\n\n- The login page exists.\n- It shows an error.\n\nRefs: '"$ITEM_KEY" "$out"
out="$(run "$CR_BOTH" --item "#$ITEM" --body-only)"; rc=$?; check "--body-only" 0 "$rc"
check "--body-only has no title" $'People cannot sign in without the page.\n\n- The login page exists.\n- It shows an error.\n\nRefs: #'"$ITEM" "$out"

cr "$CR_NEITHER" "fix: stop the crash" $'The parser crashed on empty input.\nNow it returns an empty list.'
out="$(run "$CR_NEITHER" --item "$ITEM")"; rc=$?; check "no known sections: the whole description" 0 "$rc"
check "whole description as the body" $'fix: stop the crash '"$SFX"$'\n\nThe parser crashed on empty input.\nNow it returns an empty list.\n\nRefs: #'"$ITEM" "$out"

cr "$CR_LONG" "chore: tidy" "$(for i in $(seq 1 "$LONG_LINES"); do echo "line $i"; done)"
out="$(run "$CR_LONG" --item "$ITEM")"; rc=$?; check "a long description without sections" 0 "$rc"
contains "the cap keeps the first lines" "line $LINE_CAP" "$out"
lacks "the cap drops the rest" "line $((LINE_CAP + 1))" "$out"

cr "$CR_EMPTY" "docs: reword the readme" ""
out="$(run "$CR_EMPTY" --item "$ITEM")"; rc=$?; check "empty description is refused" "$EXIT_REFUSED" "$rc"
contains "the refusal names the rule" "change-requests.md" "$out"
out="$(run "$CR_EMPTY" --item "$ITEM" --allow-empty-body)"; rc=$?; check "empty description with the flag" 0 "$rc"
check "title and trailer only" $'docs: reword the readme '"$SFX"$'\n\nRefs: #'"$ITEM" "$out"
out="$(run "$CR_EMPTY" --item "$ITEM" --allow-empty-body --body-only)"; check "flag and --body-only: the trailer alone" "Refs: #$ITEM" "$out"
cr "$CR_STOP_AT_NEXT" "docs: x" $'## Why\n\n## What changes\n\n## How to check it\n\nSteps.'
out="$(run "$CR_STOP_AT_NEXT" --item "$ITEM")"; rc=$?; check "both sections empty is an empty description" "$EXIT_REFUSED" "$rc"

cr "$CR_BAD_TITLE" "Added the login page" $'## Why\n\nBecause.'
out="$(run "$CR_BAD_TITLE" --item "$ITEM")"; rc=$?; check "a title that is not a Conventional Commits header" "$EXIT_REFUSED" "$rc"
contains "the refusal names the title" "Added the login page" "$out"

cr "$CR_REFS" "feat: add export" $'## What changes\n\n- Export exists.\n\nRefs: #'"$ITEM"
out="$(run "$CR_REFS" --item "$ITEM")"; rc=$?; check "description that ends with Refs" 0 "$rc"
check "the trailer is not written twice" 1 "$(grep -c '^Refs:' <<<"$out" | tr -d ' ')"
cr "$CR_OTHER_REFS" "feat: add import" $'## What changes\n\n- Import exists.\n\nRefs: #'"$OTHER_ITEM"
out="$(run "$CR_OTHER_REFS" --item "$ITEM")"; check "a Refs line for another item does not stand in" $'feat: add import '"$SFX"$'\n\n- Import exists.\n\nRefs: #'"$OTHER_ITEM"$'\nRefs: #'"$ITEM" "$out"

# Ids are compared as text: with no `#`, 30.10 and 30.1 are equal as numbers.
readonly CR_NEAR_ID_REFS=19
readonly SLICE_ITEM=30.1
readonly SLICE_PARENT=30
readonly NEAR_ID_LIST="5,30.10"
cr "$CR_NEAR_ID_REFS" "feat: add sort" $'## What changes\n\n- Sort exists.\n\nRefs: '"$NEAR_ID_LIST"
out="$(run "$CR_NEAR_ID_REFS" --item "$SLICE_ITEM")"; rc=$?; check "a Refs trailer with 30.10, item 30.1: exit" 0 "$rc"
check "a Refs trailer with 30.10 does not list item 30.1" $'feat: add sort (#'"$SLICE_PARENT"$')\n\n- Sort exists.\n\nRefs: '"$NEAR_ID_LIST"$'\nRefs: '"$SLICE_ITEM" "$out"

# The message always ends with one trailer paragraph that git reads.
readonly CR_LIST_REFS=9
readonly CR_RUNNING_REFS=10
readonly CR_OTHER_TRAILERS=11
readonly CR_SAME_ITEM_TRAILER=12
refs_read() { git interpret-trailers --parse <<<"$1" | grep -c "^Refs: #$ITEM\$"; }   # how many Refs trailers git reads for the item
cr "$CR_LIST_REFS" "feat: add a list" $'## What changes\n\n- one\n- two\nRefs: #'"$ITEM"
out="$(run "$CR_LIST_REFS" --item "$ITEM")"; rc=$?; check "a list line directly above Refs: exit" 0 "$rc"
check "git reads no trailer in that paragraph, so the line stays and a trailer paragraph follows" $'feat: add a list '"$SFX"$'\n\n- one\n- two\nRefs: #'"$ITEM"$'\n\nRefs: #'"$ITEM" "$out"
check "git reads that trailer" 1 "$(refs_read "$out")"
cr "$CR_RUNNING_REFS" "feat: add text" $'## Why\n\nRefs: #'"$ITEM"$' explains it.\n\n## What changes\n\n- Text exists.'
out="$(run "$CR_RUNNING_REFS" --item "$ITEM")"; rc=$?; check "Refs: in running text under Why: exit" 0 "$rc"
check "the trailer is added anyway" $'feat: add text '"$SFX"$'\n\nRefs: #'"$ITEM"$' explains it.\n\n- Text exists.\n\nRefs: #'"$ITEM" "$out"
check "git reads the trailer" 1 "$(refs_read "$out")"
cr "$CR_OTHER_TRAILERS" "feat: add credit" $'## What changes\n\n- Credit exists.\n\nSigned-off-by: A <a@example.org>\nCo-authored-by: B <b@example.org>'
out="$(run "$CR_OTHER_TRAILERS" --item "$ITEM")"; rc=$?; check "a trailer block that does not end with Refs: exit" 0 "$rc"
check "its lines stay in order and Refs joins them" $'feat: add credit '"$SFX"$'\n\n- Credit exists.\n\nSigned-off-by: A <a@example.org>\nCo-authored-by: B <b@example.org>\nRefs: #'"$ITEM" "$out"
check "git reads the trailer block" 1 "$(refs_read "$out")"
cr "$CR_SAME_ITEM_TRAILER" "feat: add keep" $'## What changes\n\n- Keep exists.\n\nRefs: #1, #'"$ITEM"$'\nSigned-off-by: A <a@example.org>'
out="$(run "$CR_SAME_ITEM_TRAILER" --item "$ITEM")"
check "a Refs trailer that already lists the item is not repeated" $'feat: add keep '"$SFX"$'\n\n- Keep exists.\n\nRefs: #1, #'"$ITEM"$'\nSigned-off-by: A <a@example.org>' "$out"
out="$(run "$CR_BOTH" --item "$ITEM" --body-only)"; check "--body-only ends with the trailer paragraph as well" 1 "$(refs_read "x

$out")"

# --check COMMIT --item N: the commit has a Refs trailer listing N and a body that is more than the trailers.
readonly CHECK_FULL=full
readonly CHECK_TRAILER_ONLY=trailer-only
readonly CHECK_NO_TRAILER=no-trailer
readonly CHECK_OTHER_ITEM=other-item
chk() { git -C "$repo" commit -q --allow-empty -m "$1 ${4:-$SFX}" -m "$2"; git -C "$repo" tag "$3"; }   # chk SUBJECT BODY TAG [SUFFIX]: the subject gets the task id suffix
chk "feat: full" $'What was done.\n\nRefs: #'"$ITEM" "$CHECK_FULL"
chk "feat: only the trailer" "Refs: #$ITEM" "$CHECK_TRAILER_ONLY"
chk "feat: no trailer" "What was done, nothing else." "$CHECK_NO_TRAILER"
chk "feat: other item" $'What was done.\n\nRefs: #'"$OTHER_ITEM" "$CHECK_OTHER_ITEM"
git -C "$repo" commit -q --allow-empty -m "feat: no body $SFX"; git -C "$repo" tag no-body
out="$(run --check "$CHECK_FULL" --item "$ITEM")"; rc=$?; check "--check: a full message" 0 "$rc"
out="$(run --check "$CHECK_TRAILER_ONLY" --item "$ITEM")"; rc=$?; check "--check: a body that is only the trailer" "$EXIT_REFUSED" "$rc"
check "--check names what is missing on one line" 1 "$(grep -c . <<<"$out" | tr -d ' ')"; contains "--check: the line says the body" "body" "$out"
out="$(run --check "$CHECK_NO_TRAILER" --item "$ITEM")"; rc=$?; check "--check: a body without the trailer" "$EXIT_REFUSED" "$rc"; contains "--check: the line says the trailer" "Refs" "$out"
out="$(run --check "$CHECK_OTHER_ITEM" --item "$ITEM")"; rc=$?; check "--check: a trailer for another item" "$EXIT_REFUSED" "$rc"
out="$(run --check no-body --item "$ITEM")"; rc=$?; check "--check: no body, no trailer" "$EXIT_REFUSED" "$rc"
chk "WIP stuff" $'What was done.\n\nRefs: #'"$ITEM" wip-subject
out="$(run --check wip-subject --item "$ITEM")"; rc=$?; check "--check: a subject that is not a Conventional Commits header" "$EXIT_REFUSED" "$rc"
contains "--check: the line names the subject" "WIP stuff" "$out"; contains "--check: the line says Conventional Commits" "Conventional Commits" "$out"
chk "feat:  " $'What was done.\n\nRefs: #'"$ITEM" empty-subject-text
out="$(run --check empty-subject-text --item "$ITEM")"; rc=$?; check "--check: a header with no text" "$EXIT_REFUSED" "$rc"
chk "fix(parser)!: stop the crash" $'What was done.\n\nRefs: #'"$ITEM" scoped-subject
out="$(run --check scoped-subject --item "$ITEM")"; rc=$?; check "--check: a scoped breaking header" 0 "$rc"
out="$(run --check "$CHECK_FULL")"; rc=$?; check "--check without --item" "$EXIT_USAGE" "$rc"
out="$(run --check nosuchcommit --item "$ITEM")"; rc=$?; check "--check: not a commit" "$EXIT_REFUSED" "$rc"

# Two or more trailers: the --check awk must not choke on a multi-line value, and the composed message passes --check.
readonly CHECK_TWO_TRAILERS=two-trailers
readonly CHECK_TWO_NO_BODY=two-no-body
readonly CR_SEVERAL=13
readonly CR_PROSE_NOTE=14
readonly CR_URL_LAST=15
readonly CR_URL_AFTER_PROSE=16
readonly CR_TEST_PLAN=17
readonly COAUTHOR='Co-authored-by: A <a@example.com>'
chk "feat: a" $'Real body.\n\nRefs: #'"$ITEM"$'\n'"$COAUTHOR" "$CHECK_TWO_TRAILERS"
chk "feat: a" $'Refs: #'"$ITEM"$'\n'"$COAUTHOR" "$CHECK_TWO_NO_BODY"
out="$(run --check "$CHECK_TWO_TRAILERS" --item "$ITEM")"; rc=$?; check "--check: two trailers and a body" 0 "$rc"
out="$(run --check "$CHECK_TWO_NO_BODY" --item "$ITEM")"; rc=$?; check "--check: two trailers and no other body" "$EXIT_REFUSED" "$rc"
cr "$CR_SEVERAL" "feat: add credit lines" $'## What changes\n\n- Credit exists.\n\nSigned-off-by: A <a@example.org>\n'"$COAUTHOR"
composed="$(run "$CR_SEVERAL" --item "$ITEM")"
printf '%s\n' "$composed" >"$tmp/composed.txt"
git -C "$repo" commit -q --allow-empty -F "$tmp/composed.txt"; git -C "$repo" tag composed
out="$(run --check composed --item "$ITEM")"; rc=$?; check "--check: the message the tool composed, several trailers" 0 "$rc"

# A `---` line (a Markdown rule) is not a patch divider: git reads trailers below it, in compose and in --check.
readonly CR_RULE=18
readonly ITEM_RULE=21
readonly ITEM_PROSE_TRAILER=22
readonly ITEM_ONLY_TRAILERS=23
readonly ITEM_TWO_PARAS=24
cr "$CR_RULE" "docs: add a rule" $'Did the thing.\n\n---\n\nMore text.'
out="$(run "$CR_RULE" --item "$ITEM_RULE")"; rc=$?; check "a --- line in the description: compose exit" 0 "$rc"
printf '%s\n' "$out" >"$tmp/rule.txt"
git -C "$repo" commit -q --allow-empty -F "$tmp/rule.txt"; git -C "$repo" tag composed-rule
out="$(run --check composed-rule --item "$ITEM_RULE")"; rc=$?; check "--check: the message composed from a --- description" 0 "$rc"
chk "feat: rule" $'Did it.\n\n---\n\nMore.\n\nRefs: #'"$ITEM_RULE" rule-body "(#$ITEM_RULE)"
out="$(run --check rule-body --item "$ITEM_RULE")"; rc=$?; check "--check: a --- line in the body" 0 "$rc"

# Git decides what is a trailer: the body is the message minus the lines git reports as trailers.
chk "feat: prose and trailers" $'Did it.\nSigned-off-by: A <a@example.com>\nRefs: #'"$ITEM_PROSE_TRAILER" prose-trailer "(#$ITEM_PROSE_TRAILER)"
out="$(run --check prose-trailer --item "$ITEM_PROSE_TRAILER")"; rc=$?; check "--check: prose above trailers in one paragraph" 0 "$rc"
chk "feat: only trailers" $'Signed-off-by: A <a@example.com>\nRefs: #'"$ITEM_ONLY_TRAILERS" only-trailers "(#$ITEM_ONLY_TRAILERS)"
out="$(run --check only-trailers --item "$ITEM_ONLY_TRAILERS")"; rc=$?; check "--check: a paragraph of only trailers" "$EXIT_REFUSED" "$rc"
chk "feat: folded only" $'Signed-off-by: A <a@example.com>\nRefs: #'"$ITEM_ONLY_TRAILERS"$'\nCo-authored-by: B\n <b@example.com>' folded-only "(#$ITEM_ONLY_TRAILERS)"
out="$(run --check folded-only --item "$ITEM_ONLY_TRAILERS")"; rc=$?; check "--check: only trailers, one folded over two lines" "$EXIT_REFUSED" "$rc"
chk "feat: two paras" $'Real body.\n\nSigned-off-by: A <a@example.com>\nRefs: #'"$ITEM_TWO_PARAS" two-paras "(#$ITEM_TWO_PARAS)"
out="$(run --check two-paras --item "$ITEM_TWO_PARAS")"; rc=$?; check "--check: two trailers and a separate body paragraph" 0 "$rc"

# Git decides which lines are trailers; no pattern of the tool's own does.
cr "$CR_PROSE_NOTE" "docs: add a note" $'## What changes\n\nSome prose here.\nNote: see below'
out="$(run "$CR_PROSE_NOTE" --item "$ITEM")"; rc=$?; check "prose then a Note: line: exit" 0 "$rc"
check "git reads no trailer there, so the line stays in the body" $'docs: add a note '"$SFX"$'\n\nSome prose here.\nNote: see below\n\nRefs: #'"$ITEM" "$out"
cr "$CR_URL_LAST" "docs: add a link" $'## What changes\n\n- A link.\n\nhttps://example.com/x'
out="$(run "$CR_URL_LAST" --item "$ITEM")"; rc=$?; check "a last paragraph that is only a URL: exit" 0 "$rc"
# This depends on git: an older one reads the URL line as a trailer, a newer one does not. The tool follows the git it runs with.
url_gap=$'\n'; [ -z "$(printf 't\n\nhttps://example.com/x\n' | git interpret-trailers --no-divider --parse)" ] || url_gap=""
check "a URL line moves to the trailers only when git reads it as one" $'docs: add a link '"$SFX"$'\n\n- A link.\n\nhttps://example.com/x\n'"$url_gap"'Refs: #'"$ITEM" "$out"
cr "$CR_URL_AFTER_PROSE" "docs: add a link" $'## What changes\n\nSee below.\nhttps://example.com/x'
out="$(run "$CR_URL_AFTER_PROSE" --item "$ITEM")"
check "a URL line under prose is not a trailer to git, so it stays" $'docs: add a link '"$SFX"$'\n\nSee below.\nhttps://example.com/x\n\nRefs: #'"$ITEM" "$out"

# The trailers come from the last paragraph of the whole description, whatever sections follow Why and What changes.
cr "$CR_TEST_PLAN" "feat: add plan" $'## Why\n\nBecause.\n\n## What changes\n\n- It exists.\n\n## Test plan\n\nRun the suite.\n\n'"$COAUTHOR"
out="$(run "$CR_TEST_PLAN" --item "$ITEM")"; rc=$?; check "a trailer after a Test plan section: exit" 0 "$rc"
check "the trailer joins Refs, the Test plan text stays out" $'feat: add plan '"$SFX"$'\n\nBecause.\n\n- It exists.\n\n'"$COAUTHOR"$'\nRefs: #'"$ITEM" "$out"

# landing-message reads `body` from the snapshot, so the driver doc's snapshot schema must list it.
contains "the driver doc's snapshot schema lists body" '"title": "", "body": ""' "$(cat "$src/kit/docs/code-host-driver.md")"
out="$(run $CR_MISSING --item "$ITEM")"; rc=$?; check "a change request the host cannot find" "$EXIT_REFUSED" "$rc"
out="$(run "$CR_BOTH")"; rc=$?; check "no --item" "$EXIT_USAGE" "$rc"
out="$(run --item "$ITEM")"; rc=$?; check "no change request" "$EXIT_USAGE" "$rc"
out="$(run "$CR_BOTH" --item 'a b')"; rc=$?; check "a bad item id" "$EXIT_USAGE" "$rc"
out="$(run "$CR_BOTH" --item "$ITEM" --bogus)"; rc=$?; check "unknown flag" "$EXIT_USAGE" "$rc"
# --file: the same message from a text file (the title on line 1, a blank line, the description), for a host with no change requests
printf 'feat: add the login page\n\n## Why\n\nPeople cannot sign in without the page.\n\n## What changes\n\n- The login page exists.\n- It shows an error.\n\n## Can it be undone\n\nTwo-way\n' >"$tmp/cr.txt"
out="$(run --file "$tmp/cr.txt" --item "$ITEM")"; rc=$?; check "--file" 0 "$rc"
check "--file gives the message a change request gives" "$(run "$CR_BOTH" --item "$ITEM")" "$out"
out="$(run --file "$tmp/no-such.txt" --item "$ITEM")"; rc=$?; check "--file: no such file" "$EXIT_REFUSED" "$rc"
: >"$tmp/empty.txt"; out="$(run --file "$tmp/empty.txt" --item "$ITEM")"; rc=$?; check "--file: an empty file" "$EXIT_REFUSED" "$rc"
printf 'add the login page\n\n## Why\n\nBecause.\n' >"$tmp/bad.txt"; out="$(run --file "$tmp/bad.txt" --item "$ITEM")"; rc=$?; check "--file: a title that is not Conventional Commits" "$EXIT_REFUSED" "$rc"
printf 'feat: a title only\n' >"$tmp/nobody.txt"; out="$(run --file "$tmp/nobody.txt" --item "$ITEM")"; rc=$?; check "--file: no description" "$EXIT_REFUSED" "$rc"
out="$(run --file "$tmp/cr.txt" "$CR_BOTH" --item "$ITEM")"; rc=$?; check "--file and a change request together" "$EXIT_USAGE" "$rc"
out="$(run --file "$tmp/cr.txt")"; rc=$?; check "--file without --item" "$EXIT_USAGE" "$rc"
out="$(run --help)"; rc=$?; check "--help" 0 "$rc"; contains "--help shows usage" "Usage: kit/bin/landing/landing-message CR --item N" "$out"

# --part: a plan or a first step that does not finish the item: the title as it is, `Part-of:` in place of `Refs:`
readonly PART_DESC=$'## Why\n\nThe plan comes first.\n\n## What changes\n\n- A plan file.'
cr "$CR_BOTH" "docs: plan the login page" "$PART_DESC"
out="$(run "$CR_BOTH" --item "$ITEM" --part)"; rc=$?; check "--part" 0 "$rc"
check "--part: no suffix, Part-of in place of Refs" $'docs: plan the login page\n\nThe plan comes first.\n\n- A plan file.\n\nPart-of: #'"$ITEM" "$out"
lacks "--part: no Refs trailer" "Refs:" "$out"
out="$(run "$CR_BOTH" --item "$ITEM_KEY" --part)"; check "--part: an id that is not all digits" $'docs: plan the login page\n\nThe plan comes first.\n\n- A plan file.\n\nPart-of: '"$ITEM_KEY" "$out"
out="$(run "$CR_BOTH" --item "$ITEM" --part --body-only)"; check "--part --body-only" $'The plan comes first.\n\n- A plan file.\n\nPart-of: #'"$ITEM" "$out"
cr "$CR_BOTH" "docs: plan the login page" "$PART_DESC"$'\n\nReviewed-by: Someone'
out="$(run "$CR_BOTH" --item "$ITEM" --part)"; rc=$?; check "--part with another trailer" 0 "$rc"
contains "--part: the trailer stays" "Reviewed-by: Someone" "$out"
check "--part: Part-of is the last line" "Part-of: #$ITEM" "$(tail -n 1 <<<"$out")"
eq_count="$(grep -c '^Part-of:' <<<"$out")"; check "--part: Part-of once" 1 "$eq_count"
cr "$CR_BOTH" "docs: plan the login page" "$PART_DESC"$'\n\nPart-of: #'"$ITEM"
out="$(run "$CR_BOTH" --item "$ITEM" --part)"; check "--part: a Part-of already there is not doubled" 1 "$(grep -c '^Part-of:' <<<"$out")"
cr "$CR_BOTH" "docs: plan the login page $SFX" "$PART_DESC"
out="$(run "$CR_BOTH" --item "$ITEM" --part)"; rc=$?; check "--part: a title with the suffix" "$EXIT_REFUSED" "$rc"
check "--part: one line" 1 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
cr "$CR_BOTH" "docs: plan the login page" "$PART_DESC"$'\n\nRefs: #'"$ITEM"
out="$(run "$CR_BOTH" --item "$ITEM" --part)"; rc=$?; check "--part: a Refs trailer" "$EXIT_REFUSED" "$rc"
check "--part, Refs: one line" 1 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
cr "$CR_BOTH" "docs: plan the login page" "$PART_DESC"$'\n\nRefs: #'"$OTHER_ITEM"
out="$(run "$CR_BOTH" --item "$ITEM" --part)"; rc=$?; check "--part: a Refs trailer for another item" "$EXIT_REFUSED" "$rc"
out="$(run --file "$tmp/cr.txt" --item "$ITEM" --part)"; rc=$?; check "--part with --file" 0 "$rc"
contains "--part with --file: Part-of" "Part-of: #$ITEM" "$out"
lacks "--part with --file: the title as it is" "(#$ITEM)" "$out"
out="$(run --check HEAD --item "$ITEM" --part)"; rc=$?; check "--part with --check" "$EXIT_USAGE" "$rc"
cr "$CR_BOTH" "feat: add the login page" "$PART_DESC"
out="$(run "$CR_BOTH" --item "$ITEM")"; contains "without --part: Refs as before" "Refs: #$ITEM" "$out"

[ "$fails" = 0 ] && echo "landing-message: all tests pass"
exit "$fails"
