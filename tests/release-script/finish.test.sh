#!/usr/bin/env bash
# bin/release finish vX: what it refuses, the wait for the linux run and the approval, the package tests, the draft, the one
# publish call, and a run stopped after any gh call and started again. Stand-ins: stubs.sh and fake-gh.sh
# beside it.
source "$(dirname "$0")/stubs.sh"
source "$(dirname "$0")/../lib/cases.sh"
readonly PAGE_URL="https://github.com/AI-Crew-team/agent-kit/releases/tag/$VERSION"
readonly PAIR=2   # a name and its content
readonly ERRORS_TOLERATED=9 ERRORS_TO_STOP=10 ERRORS_FOREVER=1000
readonly RUN_READS='run (list|view)|actions/(.*)runs'
readonly NOTES_FILE="$src/packaging/release/windows-notes.md"
readonly UNSEEN_FOREVER=1000 MANY_RELEASES=40
# above the ids of the pages the fixture starts with
readonly FAR_FIRST_ID=2000
readonly STALE_ZIP="the zip of another commit"

# tagged TAG: the state after `check` and the push: the tag on origin at HEAD and the linux run of the push
tagged() {
  g tag -a -m "$1" "$1"; g push -q origin "$1"
  linux_run "$1" '[["completed","success"]]' success success
}
linux_run() {   # linux_run TAG SEQ PUBLISH-CONCLUSION BUILD-CONCLUSION
  state '.runs = [.runs[] | select(.id != ($id | tonumber))] + [{id: ($id | tonumber), workflow: "linux.yml",
    event: "push", headBranch: $tag, headSha: $sha, displayTitle: "linux", seq: $seq, pos: 0,
    createdAt: "2030-01-01T00:00:00Z",
    jobs: [{name: "build", conclusion: $build}, {name: "publish", conclusion: $publish}]}]' \
    --arg id "$LINUX_RUN_ID" --arg tag "$1" --arg sha "$(local_tag "$1")" --argjson seq "$2" --arg publish "$3" --arg build "$4"
}
names_on_page() { state_get ".releases[] | select(.tag == \"$VERSION\") | .assets[].name" | LC_ALL=C sort | tr '\n' ' '; }
expected_names() {
  # shellcheck disable=SC2086
  printf '%s\n' $DEBS_AND_RPMS "$ZIP_NAME" "$SUM_NAME" | LC_ALL=C sort | tr '\n' ' '
}
page() { state_get ".releases[] | select(.tag == \"$VERSION\") | $1"; }
untouched() {   # untouched LABEL: nothing made, published or dispatched
  is "$1: no release made" 0 "$(calls '^gh release (create|upload|edit)')"
  is "$1: no workflow" 0 "$(calls '^dispatched ')"
}
not_published() {
  is "$1: exit code" "$RC_STOP" "$rc"
  is "$1: nothing published" 0 "$(calls '^published-page ')"
}
published_once() {   # published_once LABEL: the whole end state, whatever stopped on the way
  is "$1: exit code" "$RC_DONE" "$rc"
  is "$1: one release of the version" 1 "$(state_get "[.releases[] | select(.tag == \"$VERSION\")] | length")"
  is "$1: published" false "$(page .draft)"
  is "$1: newest" true "$(page .latest)"
  is "$1: the files" "$(expected_names)" "$(names_on_page)"
  is "$1: one publish call" 1 "$(calls '^published-page ')"
  is "$1: one repository test" 1 "$(calls "^dispatched published $VERSION repository$")"
  is "$1: one release test" 1 "$(calls "^dispatched published $VERSION release$")"
  local n
  for n in $DEBS_AND_RPMS; do is "$1: $n uploaded once" 1 "$(calls "^uploaded $n$")"; done
  is "$1: the .sha256 is of the zip" "$(file_sha "$gh_dir/assets/$VERSION/$ZIP_NAME")" \
    "$(cut -d' ' -f1 "$gh_dir/assets/$VERSION/$SUM_NAME" 2>/dev/null)"
}

# --- the whole way, with main already moved on
new_case ok; tagged "$VERSION"
changelog "$repo" "## v0.2.0" "" "- LATER-ON-MAIN" "" "## $VERSION" "" "- CHANGED-ON-MAIN"
printf '#!/bin/sh\nexit 1\n' >"$repo/packaging/build-windows-package"
echo "# changed after the tag" >>"$repo/homebrew/agent-kit.sh"
commit_main "feat: later work" push
refs="$(origin_refs)"
release finish "$VERSION"
published_once "finish"
lacks "finish: no formula left to change" Formula "$out"
lacks "finish: no revision left to change" revision "$out"
is "finish: origin is untouched" "$refs" "$(origin_refs)"
contains "finish: the page's link" "$PAGE_URL" "$out"
before "the package test before the draft" "^dispatched published $VERSION repository" '^gh release create'
before "the draft before the publish" '^gh release create' '^published-page'
before "the publish before the README test" '^published-page' "^dispatched published $VERSION release"
is "all uploads before the publish" yes "$(after_line "$(line_of '^published-page')" "$(last_line_of '^uploaded ')" && echo yes)"
is "the publish carries --verify-tag" 1 "$(calls '^gh release edit .*--draft=false.*')"
is "the publish carries --verify-tag (flag)" 1 "$(grep -E '^gh release edit .*--draft=false' "$gh_dir/calls.log" | grep -c -- '--verify-tag')"
is "the publish carries --tag, without which gh checks no tag" 1 \
  "$(grep -E '^gh release edit .*--draft=false' "$gh_dir/calls.log" | grep -cE -- "--tag[ =]$VERSION( |$)")"
before "no page counts only when the list agrees" '^gh release list .*isDraft' '^gh release create'
notes="$(page .notes)"
contains "notes: the section of the tag" "$NOTE_LINE" "$notes"
lacks "notes: not main's text" "ON-MAIN" "$notes"
lacks "notes: not the older section" "- Old." "$notes"
note_line="$(grep -m 1 'VERSION' "$NOTES_FILE" 2>/dev/null)"
[ -n "$note_line" ] || fail "packaging/release/windows-notes.md has no line with VERSION"
contains "notes: the Windows text, with the version" "${note_line//VERSION/$VERSION}" "$notes"
is "finish: no worktree left" 1 "$(worktrees)"
is "finish: jq from the address in install.ps1" 1 "$(calls "^curl .*${JQ_BASE}jq-windows-")"
# and once more: everything is done already
: >"$gh_dir/calls.log"
release finish "$VERSION"
is "again: exit code" "$RC_DONE" "$rc"
untouched "again"

# --- refusals
new_case no-tag; g tag -a -m x "$VERSION"
release finish "$VERSION"
is "no tag on origin: exit code" "$RC_STOP" "$rc"
says "no tag on origin: says so" 'origin'
untouched "no tag on origin"
new_case other-commit; "$REAL_GIT" --git-dir "$origin" tag "$VERSION" "$PREVIOUS^{commit}"; g tag -a -m x "$VERSION"
linux_run "$VERSION" '[["completed","success"]]' success success
release finish "$VERSION"
is "tag on another commit: exit code" "$RC_STOP" "$rc"
untouched "tag on another commit"
new_case off-main; main="$(g rev-parse HEAD)"; commit_main "feat: on a side branch"; tagged "$VERSION"; g reset -q --hard "$main"
release finish "$VERSION"
is "commit not on main: exit code" "$RC_STOP" "$rc"
says "commit not on main: says so" 'main'
untouched "commit not on main"
new_case no-run; tagged "$VERSION"
state '.runs[0].event = "workflow_dispatch" | .runs += [.runs[0] | .id += 1 | .event = "push" | .headBranch = "main"]'
release finish "$VERSION"
is "no run of the tag: exit code" "$RC_STOP" "$rc"
says "no run of the tag: names linux" 'linux'
untouched "no run of the tag"
is "no run of the tag: no worktree left" 1 "$(worktrees)"

# --- the wait and the approval
new_case running; tagged "$VERSION"
linux_run "$VERSION" '[["queued",""],["in_progress",""],["in_progress",""],["completed","success"]]' success success
release finish "$VERSION"
published_once "waits for the run"
new_case approval; tagged "$VERSION"
linux_run "$VERSION" '[["waiting",""]]' success success
release finish "$VERSION"
is "approval: exit code" "$RC_APPROVAL" "$rc"
says "approval: the link" "actions/runs/$LINUX_RUN_ID"
says "approval: what to click" 'approv'
says "approval: the next command" "bin/release finish $VERSION --wait"
is "approval: no next command without --wait" "" "$(grep -E "finish $VERSION" <<<"$out" | grep -v -- --wait)"
contains "AGENTS.md: the command to start on exit 3" "bin/release finish vX --wait" "$(cat "$src/AGENTS.md")"
untouched "approval"
new_case approval-wait; tagged "$VERSION"
linux_run "$VERSION" '[["waiting",""],["waiting",""],["waiting",""],["completed","success"]]' success success
release finish "$VERSION" --wait
published_once "--wait"

# --- the linux run
new_case failed; tagged "$VERSION"; linux_run "$VERSION" '[["completed","failure"]]' skipped failure
release finish "$VERSION"
is "failed run: exit code" "$RC_STOP" "$rc"
says "failed run: names the job" 'build'
says "failed run: the way on" "gh run rerun $LINUX_RUN_ID .*--failed"
says "failed run: the tag is public" 'agent-kit update'
says "failed run: the command that goes on" "finish $VERSION"
untouched "failed run"
new_case skipped; tagged "$VERSION"; linux_run "$VERSION" '[["completed","success"]]' skipped success
release finish "$VERSION"
is "publish skipped: exit code" "$RC_STOP" "$rc"
says "publish skipped: names the job" 'publish'
untouched "publish skipped"

# --- what stops before the publish
new_case test-failed; tagged "$VERSION"
state '.dispatch["published.yml repository"] = {seq: [["completed","failure"]], jobs: [{name: "install debian", conclusion: "failure"}]}'
release finish "$VERSION"
not_published "package test failed"
says "package test failed: names the job" 'install debian'
is "package test failed: no draft" 0 "$(calls '^gh release create')"
for way in drop corrupt; do
  new_case "$way"; tagged "$VERSION"
  state ".$way = [\"agent-kit_arm64.deb\"]"
  release finish "$VERSION"
  not_published "$way: a file is missing or its digest wrong"
  says "$way: names the file" 'agent-kit_arm64\.deb'
  is "$way: the page stays a draft" true "$(page .draft)"
done
# a draft that someone began
seed_draft() {   # seed_draft DRAFT NAME CONTENT [NAME CONTENT...]: a page of the version that holds these files
  local draft="$1" digest; shift
  state '.releases = [{tag: $v, draft: ($d == "true"), latest: ($d != "true"), title: $v, notes: "OLD-NOTES",
    assets: [], id: 1}] + (.releases | if $d == "true" then . else map(.latest = false) end)' --arg v "$VERSION" --arg d "$draft"
  mkdir -p "$gh_dir/assets/$VERSION"
  while [ $# -gt 1 ]; do
    printf '%s\n' "$2" >"$gh_dir/assets/$VERSION/$1"
    digest="$(file_sha "$gh_dir/assets/$VERSION/$1")"
    state '.releases[0].assets += [{name: $n, digest: ("sha256:" + $x), size: 1, id: (.releases[0].assets | length + 1)}]' \
      --arg n "$1" --arg x "$digest"
    shift "$PAIR"
  done
}
new_case stranger; tagged "$VERSION"; seed_draft true stranger.txt "not ours"
release finish "$VERSION"
not_published "a stranger's file"
says "stranger: named" 'stranger\.txt'
contains "stranger: kept" stranger.txt "$(names_on_page)"

new_case partial; tagged "$VERSION"
seed_draft true agent-kit_amd64.deb "package agent-kit_amd64.deb" agent-kit_arm64.deb "half an upload"
release finish "$VERSION"
is "a draft is completed: exit code" "$RC_DONE" "$rc"
is "completed: no second release" 0 "$(calls '^gh release create')"
is "completed: the right file is left" 0 "$(calls '^uploaded agent-kit_amd64.deb$')"
is "completed: the wrong one is replaced" 1 "$(calls '^uploaded agent-kit_arm64.deb$')"
is "completed: the files" "$(expected_names)" "$(names_on_page)"
lacks "completed: notes set again" OLD-NOTES "$(page .notes)"
contains "completed: notes of the tag" "$NOTE_LINE" "$(page .notes)"
is "completed: published" false "$(page .draft)"

# a pair that agrees with itself may be from another commit: a draft always gets a new one
seed_stale_pair() {   # seed_stale_pair DRAFT
  printf '%s\n' "$STALE_ZIP" >"$case_dir/zip"
  seed_draft "$1" "$ZIP_NAME" "$STALE_ZIP" "$SUM_NAME" "$(file_sha "$case_dir/zip")  $ZIP_NAME"
}
new_case stale-zip; tagged "$VERSION"; seed_stale_pair true
release finish "$VERSION"
published_once "a draft with a stale pair"
is "stale pair: the zip goes up again" 1 "$(calls "^uploaded $ZIP_NAME\$")"
is "stale pair: the .sha256 goes up again" 1 "$(calls "^uploaded $SUM_NAME\$")"
lacks "stale pair: the zip is the new one" "$STALE_ZIP" "$(cat "$gh_dir/assets/$VERSION/$ZIP_NAME")"

new_case between-uploads; tagged "$VERSION"; seed_stale_pair true
state '.fail = [{match: "^release upload .*windows[.]zip[.]sha256", skip: 0, times: 1}]'
release finish "$VERSION"
not_published "stopped between the two uploads"
release finish "$VERSION"
published_once "started again after the stop between the two uploads"

# the tag leaves origin while the files go up
new_case tag-gone; tagged "$VERSION"
state '.hooks = [{match: "^release (create|upload)", sh: $s}]' --arg s "'$REAL_GIT' --git-dir '$origin' update-ref -d refs/tags/$VERSION"
release finish "$VERSION"
not_published "the tag left origin before the publish"
is "tag gone: the publish is not even asked for" 0 "$(calls '^gh release edit .*--draft=false')"

# --- a page that is published already is only checked
new_case published; tagged "$VERSION"
release finish "$VERSION"
: >"$gh_dir/calls.log"
state '.releases[] |= if .tag == $v then (.assets[] | select(.name == $n)).digest = "sha256:wrong" else . end' --arg v "$VERSION" --arg n agent-kit_amd64.deb
release finish "$VERSION"
is "published page with a wrong digest: exit code" "$RC_STOP" "$rc"
is "published page: no edit, no upload" 0 "$(calls '^gh release (create|upload|edit)')"

new_case published-pair; tagged "$VERSION"
release finish "$VERSION"
: >"$gh_dir/calls.log"
state '.releases[] |= if .tag == $v then (.assets[] | select(.name == $n)).digest = "sha256:wrong" else . end' \
  --arg v "$VERSION" --arg n "$ZIP_NAME"
release finish "$VERSION"
is "published page, zip and .sha256 disagree: exit code" "$RC_STOP" "$rc"
says "published page, zip and .sha256 disagree: named" 'zip|sha256'
is "published page, a disagreeing pair: no edit, no upload" 0 "$(calls '^gh release (create|upload|edit)')"

# --- gh says "release not found" although the page is there: the list has to agree, and no second draft is made
no_second_draft() {   # no_second_draft LABEL
  is "$1: no second draft" 0 "$(calls '^gh release create')"
  is "$1: one release of the version" 1 "$(state_get "[.releases[] | select(.tag == \"$VERSION\")] | length")"
}
new_case unseen-once; tagged "$VERSION"; seed_draft true
state '.unseen = 1'
release finish "$VERSION"
published_once "not found once"
no_second_draft "not found once"
new_case unseen; tagged "$VERSION"; seed_draft true agent-kit_amd64.deb "package agent-kit_amd64.deb"
state '.unseen = $n' --argjson n "$UNSEEN_FOREVER"
release finish "$VERSION"
not_published "not found every time"
no_second_draft "not found every time"
is "not found every time: nothing changed on the page" 0 "$(calls '^gh release (upload|edit)')"
# the page is far down the list, past what gh lists without --limit
new_case unseen-far; tagged "$VERSION"; seed_draft true agent-kit_amd64.deb "package agent-kit_amd64.deb"
state '.releases = [range($n) | {tag: "v0.0.0-rc\(.)", draft: true, latest: false, title: "", notes: "", assets: [],
  id: (. + $first)}] + .releases' --argjson n "$MANY_RELEASES" --argjson first "$FAR_FIRST_ID"
state '.unseen = $n' --argjson n "$UNSEEN_FOREVER"
release finish "$VERSION"
not_published "a page far down the list"
no_second_draft "a page far down the list"
new_case list-down; tagged "$VERSION"
state '.fail = [{match: "^release list", skip: 0, times: $n}]' --argjson n "$ERRORS_FOREVER"
release finish "$VERSION"
not_published "the list cannot be read"
is "the list cannot be read: no draft" 0 "$(calls '^gh release create')"

# --- the README test fails after the publish
new_case readme-failed; tagged "$VERSION"
state '.dispatch["published.yml release"] = {seq: [["completed","failure"]], jobs: [{name: "script line", conclusion: "failure"}]}'
release finish "$VERSION"
is "README test failed: exit code" "$RC_STOP" "$rc"
says "README test failed: the page is public" 'releases/tag|page'
says "README test failed: the command that goes on" "finish $VERSION"

# --- a package test that still runs is waited for
new_case test-running; tagged "$VERSION"
state '.runs += [{id: (.runs[-1].id + 1), workflow: "published.yml", event: "workflow_dispatch", headBranch: "main", headSha: $s,
  displayTitle: ("published " + $v + " repository"), seq: [["in_progress",""],["in_progress",""],["completed","success"]],
  pos: 0, jobs: [], createdAt: "2030-01-01T00:00:00Z"}]' --arg s "$(g rev-parse HEAD)" --arg v "$VERSION"
release finish "$VERSION"
is "a running test: exit code" "$RC_DONE" "$rc"
is "a running test: not started again" 0 "$(calls "^dispatched published $VERSION repository")"

# --- gh errors
new_case errors; tagged "$VERSION"
linux_run "$VERSION" '[["in_progress",""],["completed","success"]]' success success
state '.fail = [{match: $m, skip: 1, times: $n}]' --arg m "$RUN_READS" --argjson n "$ERRORS_TOLERATED"
release finish "$VERSION"
published_once "nine gh errors in a row"
new_case errors-forever; tagged "$VERSION"
linux_run "$VERSION" '[["in_progress",""],["completed","success"]]' success success
state '.fail = [{match: $m, skip: 1, times: $n}]' --arg m "$RUN_READS" --argjson n "$ERRORS_FOREVER"
release finish "$VERSION"
is "gh keeps failing: exit code" "$RC_STOP" "$rc"
is "gh keeps failing: ten tries" "$ERRORS_TO_STOP" "$(calls '^gh-error$')"
untouched "gh keeps failing"

# --- a rehearsal
new_case rehearsal; tagged "$REHEARSAL"
linux_run "$REHEARSAL" '[["completed","success"]]' skipped success
release finish "$REHEARSAL"
is "rehearsal: exit code" "$RC_DONE" "$rc"
untouched "rehearsal"
is "rehearsal: the Windows package is built" 1 "$(calls "^build-windows-package $REHEARSAL ")"
for word in upload page README Homebrew; do says "rehearsal: unproved, $word" "$word"; done

# --- stopped after each gh call in turn, then started again
new_case count; tagged "$VERSION"
release finish "$VERSION"
total="$(state_get .gh_calls)"
is "interrupt: the uninterrupted run" "$RC_DONE" "$rc"
stopped_after() {   # stopped_after K: in a subshell; prints its failures
  fails=0
  new_case "stop-$1"; tagged "$VERSION"
  state '.kill_after = ($k | tonumber)' --arg k "$1"
  release finish "$VERSION"
  release finish "$VERSION"
  published_once "stopped after gh call $1"
  [ "$fails" -eq 0 ] || echo "  (call $1 was: $(grep '^gh ' "$gh_dir/calls.log" | sed -n "${1}p"))"
  return "$fails"
}
if [ "$rc" -eq "$RC_DONE" ]; then
  k=1; started=""
  while [ "$k" -le "$total" ]; do
    case_slot
    stopped_after "$k" >"$work/stop-$k.out" 2>&1 &
    case_pids="$case_pids $!"; started="$started $k:$!"
    k=$((k + 1))
  done
  for entry in $started; do
    wait "${entry#*:}" || { cat "$work/stop-${entry%:*}.out"; fails=$((fails + 1)); }
  done
else
  fail "interrupt: not tried, the uninterrupted run fails"
fi

exit "$fails"
