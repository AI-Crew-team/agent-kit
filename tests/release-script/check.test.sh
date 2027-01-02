#!/usr/bin/env bash
# bin/release check vX: every refusal of its early checks (the Homebrew formula among them), with no workflow started and
# no tag made; the order of the steps; runs that are used again; a failed run, a failed gate and a main that moved leave no tag; success makes the tag on
# the commit and pushes nothing. Stand-ins: stubs.sh and fake-gh.sh beside it.
source "$(dirname "$0")/stubs.sh"
readonly DISPATCH='^dispatched '
readonly SIDE_FILE=side.txt
readonly GATE_FIELDS=4
readonly WORKFLOWS=4
readonly MAC_BASH='3\.2'
readonly FORBIDDEN=403
readonly ERRORS_FOREVER=1000
readonly UNSEEN_FOREVER=1000
# the reads of a run that has two states left before it is done
readonly READS_BEFORE_DONE=2

refused() {   # refused LABEL REGEX: exit 1, the reason, no workflow, no tag, nothing pushed
  release check "${3:-$VERSION}"
  is "$1: exit code" "$RC_STOP" "$rc"
  says "$1: reason" "$2"
  is "$1: no workflow started" 0 "$(calls "$DISPATCH")"
  is "$1: no tag made" "" "$(local_tag "${3:-$VERSION}")"
}
refused_cheaply() {   # refused_cheaply LABEL REGEX [VERSION]: refused, before the Windows build and the gate
  refused "$1" "$2" "${3:-$VERSION}"
  is "$1: no Windows build" 0 "$(calls '^build-windows-package')"
  is "$1: no gate" 0 "$(calls '^release-gate')"
}

# --- bad calls
new_case usage
for args in "" "check" "finish" "check 1.0.0" "check v1.0" "check $VERSION-beta" "publish $VERSION" "check $VERSION extra"; do
  # shellcheck disable=SC2086
  release $args
  is "bad call '$args'" "$RC_USAGE" "$rc"
done
is "bad calls start nothing" 0 "$(calls "$DISPATCH")"

# --- step 1
new_case linux; export FAKE_UNAME=Linux
refused "not a Mac" 'darwin|mac'
unset FAKE_UNAME
new_case signed-out; state '.signed_out = true'
refused "gh signed out" 'sign|logged|auth'
new_case not-admin; state '.admin = false'
refused "no admin right" 'admin'

# --- step 2
new_case dirty; echo x >>"$repo/CHANGELOG.md"
refused "a changed file" 'clean|uncommitted|checkout'
new_case untracked; echo x >"$repo/$SIDE_FILE"
refused "an untracked file" 'clean|uncommitted|untracked|checkout'
new_case ahead; commit_main "docs: not pushed"
refused "HEAD ahead of origin/main" 'main'
new_case behind; old="$(g rev-parse HEAD)"; commit_main "docs: newer" push; g reset -q --hard "$old"
g update-ref refs/remotes/origin/main "$old"
refused "HEAD behind origin/main, not fetched yet" 'main'

# --- step 3
new_case tag-on-origin; "$REAL_GIT" --git-dir "$origin" tag "$VERSION" main
release check "$VERSION"
is "tag on origin at HEAD: exit code" "$RC_STOP" "$rc"
says "tag on origin at HEAD: says finish goes on" 'finish'
is "tag on origin at HEAD: no workflow" 0 "$(calls "$DISPATCH")"
new_case tag-on-origin-elsewhere; "$REAL_GIT" --git-dir "$origin" tag "$VERSION" "$PREVIOUS^{commit}"
release check "$VERSION"
is "tag on origin elsewhere: exit code" "$RC_STOP" "$rc"
is "tag on origin elsewhere: no workflow" 0 "$(calls "$DISPATCH")"
new_case page-exists
state '.releases = [{tag: $v, draft: true, latest: false, title: $v, notes: "", assets: [], id: 1}] + .releases' --arg v "$VERSION"
refused "a release page of the version" 'page|draft'
# gh says "release not found" although the page is there
new_case page-unseen; state '.unseen = $n' --argjson n "$UNSEEN_FOREVER"
state '.releases = [{tag: $v, draft: true, latest: false, title: $v, notes: "", assets: [], id: 1}] + .releases' --arg v "$VERSION"
refused "a page that release view does not find" 'page|draft|release'
new_case local-tag; g tag "$VERSION" "$PREVIOUS^{commit}"; old="$(local_tag "$VERSION")"
release check "$VERSION"
is "local tag elsewhere: exit code" "$RC_STOP" "$rc"
says "local tag elsewhere: the command that removes it" "git tag (-d|--delete) $VERSION"
is "local tag elsewhere: it stays" "$old" "$(local_tag "$VERSION")"
is "local tag elsewhere: no workflow" 0 "$(calls "$DISPATCH")"

# --- step 4
new_case not-newer; changelog "$repo" "## $OLDER" "" "- x"; commit_main "docs: x" push
"$REAL_GIT" --git-dir "$origin" tag -d "$OLDER" >/dev/null; g tag -d "$OLDER" >/dev/null
state '.releases |= map(select(.tag != $v))' --arg v "$OLDER"
refused "not newer than the newest tag" 'new' "$OLDER"
new_case no-section; changelog "$repo" "## v0.2.0" "" "- x"; commit_main "docs: x" push
refused "no section of the version" 'CHANGELOG'
new_case empty-section; changelog "$repo" "## $VERSION" ""; commit_main "docs: x" push
refused "an empty section" 'CHANGELOG'
new_case not-on-top; changelog "$repo" "## v0.2.0" "" "- y" "" "## $VERSION" "" "- x"; commit_main "docs: x" push
refused "the section is not on top" 'CHANGELOG'
new_case unreleased; changelog "$repo" "## Unreleased" "" "- y" "" "## $VERSION" "" "- x"; commit_main "docs: x" push
refused "Unreleased with text" 'Unreleased'

# --- step 5
new_case packages-off; state '.variable = "off"'
refused "LINUX_PACKAGES is not on" 'LINUX_PACKAGES'
new_case packages-403; state '.variable = $v' --arg v "$FORBIDDEN"
release check "$VERSION"
is "variable not readable: goes on" "$RC_DONE" "$rc"
says "variable not readable: says so" 'LINUX_PACKAGES'

# --- the node_modules of the code checks, without which the gate refuses
new_case no-modules; NODE_MODULES=""
refused_cheaply "AGENT_KIT_TEST_NODE_MODULES unset" 'AGENT_KIT_TEST_NODE_MODULES'
for missing in oxlint vue; do
  new_case "modules-without-$missing"; NODE_MODULES="$case_dir/node_modules"
  write_node_modules "$NODE_MODULES"
  rm -rf "${NODE_MODULES:?}/$missing" "${NODE_MODULES:?}/.bin/$missing"
  refused_cheaply "node_modules without $missing" "$missing"
done
NODE_MODULES="$work/node_modules"

# --- the Homebrew formula on the release commit (bin/check-formula)
new_case formula-stale; echo "# changed" >>"$repo/homebrew/agent-kit.sh"; commit_main "fix: the launcher" push
refused "the launcher changed since the formula's revision" 'revision'
is "stale formula: no Windows build" 0 "$(calls '^build-windows-package')"
is "stale formula: no gate" 0 "$(calls '^release-gate')"
new_case formula-moved; echo "# changed" >>"$repo/homebrew/agent-kit.sh"; commit_main "fix: the launcher" push
write_formula "$repo" "$(g rev-parse HEAD)"; commit_main "chore: point the formula at it" push
release check "$VERSION"
is "formula moved to the new launcher: exit code" "$RC_DONE" "$rc"

# --- success, and the order
new_case ok; head="$(g rev-parse HEAD)"; refs="$(origin_refs)"; state '.hide_new = 1'
release check "$VERSION"
is "success: exit code" "$RC_DONE" "$rc"
is "success: the tag is on the commit" "$head" "$(local_tag "$VERSION")"
is "success: the tag is annotated" tag "$(g cat-file -t "$(tag_object "$VERSION")" 2>/dev/null)"
is "success: origin is untouched" "$refs" "$(origin_refs)"
says "success: the push command" "git push origin $VERSION"
says "success: the push needs the owner's word" "release $VERSION"
lacks "success: no way round the guard" "--no-verify" "$out"
is "success: four workflows started" "$WORKFLOWS" "$(calls "$DISPATCH")"
is "success: linux once" 1 "$(calls '^dispatched linux.yml$')"
is "success: macos once" 1 "$(calls '^dispatched macos.yml$')"
is "success: windows once" 1 "$(calls '^dispatched windows.yml$')"
is "success: the published test of the newest release" 1 "$(calls "^dispatched published $PREVIOUS release$")"
is "success: the gate ran once" 1 "$(calls '^release-gate')"
lref="" lsha="" rref="" rsha="" extra=""
[ -f "$gh_dir/gate.stdin" ] || : >"$gh_dir/gate.stdin"
is "the gate waits for the runs that check started" 1 "$(cat "$gh_dir/gate.wait")"
read -r lref lsha rref rsha extra <"$gh_dir/gate.stdin"
is "gate stdin: the tag and the commit" "refs/tags/$VERSION $head refs/tags/$VERSION $ZERO_SHA " "$lref $lsha $rref $rsha $extra"
is "gate stdin: one line" "$GATE_FIELDS" "$(wc -w <"$gh_dir/gate.stdin" | tr -d ' ')"
before "admin right first" "^gh api .*repos/AI-Crew-team/agent-kit( |$)" "$DISPATCH"
before "fetch before the workflows" '^git .*fetch .*origin' "$DISPATCH"
before "variable before the workflows" 'LINUX_PACKAGES' "$DISPATCH"
before "workflows before the Windows build" '^dispatched linux.yml' '^build-windows-package'
before "Windows build before the gate" '^build-windows-package' '^release-gate'
is "the runs are read again after the gate or waited for" yes "$(after_line "$(last_line_of '^gh (run|api .*actions)')" "$(line_of '^release-gate')" && echo yes)"
is "the Windows package gets jq" 1 "$(calls "^build-windows-package $VERSION .* --jq ")"
is "jq comes from the address in install.ps1" 1 "$(calls "^curl .*${JQ_BASE}jq-windows-")"
is "success: the checkout stays clean" "" "$(g status --porcelain)"
is "success: no worktree left" 1 "$(worktrees)"
is "a sleeping Mac is held awake" 1 "$(calls '^caffeinate -i -w [0-9]+$')"
is "polls use the set seconds" 0 "$(grep '^sleep ' "$gh_dir/calls.log" | grep -cvx "sleep $POLL_SECONDS")"

# a second check: the runs are used again, the tag stays
first_tag="$(tag_object "$VERSION")"; : >"$gh_dir/calls.log"
release check "$VERSION"
is "again: exit code" "$RC_DONE" "$rc"
is "again: nothing dispatched" 0 "$(calls "$DISPATCH")"
is "again: the same tag" "$first_tag" "$(tag_object "$VERSION")"

# --- which runs count
seed_run() {   # seed_run WORKFLOW EVENT SHA TITLE STATUS CONCLUSION: a run with an id of its own
  state '.runs += [{id: ((.runs | length) + 1), workflow: $w, event: $e, headBranch: "main", headSha: $s, displayTitle: $t,
    seq: [[$st, $c]], pos: 0, jobs: [], createdAt: "2030-01-01T00:00:00Z"}]' \
    --arg w "$1" --arg e "$2" --arg s "$3" --arg t "$4" --arg st "$5" --arg c "$6"
}
new_case reuse; head="$(g rev-parse HEAD)"
seed_run linux.yml workflow_dispatch "$head" linux completed success
seed_run macos.yml workflow_dispatch "$head" macos completed success
seed_run windows.yml workflow_dispatch "$head" windows in_progress ""
state '.runs[-1].seq = [["in_progress", ""], ["in_progress", ""], ["completed", "success"]]'
seed_run published.yml workflow_dispatch "$head" "published $PREVIOUS release" completed success
release check "$VERSION"
is "runs that succeeded or still run: exit code" "$RC_DONE" "$rc"
is "runs that succeeded or still run: nothing dispatched" 0 "$(calls "$DISPATCH")"
is "the running one is waited for" yes "$([ "$(state_get '.runs[] | select(.workflow == "windows.yml") | .pos')" -gt "$READS_BEFORE_DONE" ] && echo yes)"
new_case no-reuse; head="$(g rev-parse HEAD)"
seed_run linux.yml push "$head" linux completed success
seed_run linux.yml workflow_dispatch "$(g rev-parse "$PREVIOUS^{commit}")" linux completed success
seed_run macos.yml workflow_dispatch "$head" macos completed failure
seed_run windows.yml workflow_dispatch "$head" windows completed failure
seed_run published.yml workflow_dispatch "$head" "published $OLDER release" completed success
seed_run published.yml workflow_dispatch "$head" "published $PREVIOUS repository" completed success
release check "$VERSION"
is "other event, commit, result or title: exit code" "$RC_DONE" "$rc"
is "other event, commit, result or title: all four dispatched" "$WORKFLOWS" "$(calls "$DISPATCH")"

# --- every suite on this computer: GitHub's Mac run is not started, and a red one stops nothing
new_case all-here; head="$(g rev-parse HEAD)"
seed_run macos.yml workflow_dispatch "$head" macos completed failure
AGENT_KIT_RELEASE_ALL_HERE=1 release check "$VERSION"
is "all suites here: exit code" "$RC_DONE" "$rc"
is "all suites here: no Mac run is started" 0 "$(calls '^dispatched macos.yml$')"
says "all suites here: the push needs the switch too" "AGENT_KIT_RELEASE_ALL_HERE=1 has to be in the environment of that push"
is "all suites here: linux is" 1 "$(calls '^dispatched linux.yml$')"
readonly RED_PART="suites macos last"
new_case red-mac
state '.dispatch["macos.yml"] = {seq: [["completed", "failure"]], jobs: [{name: $part, conclusion: "cancelled"}]}' --arg part "$RED_PART"
release check "$VERSION"
is "a red Mac run: exit code" "$RC_STOP" "$rc"
says "a red Mac run: names the part" "$RED_PART"
is "a red Mac run: no tag" "" "$(local_tag "$VERSION")"

# --- what leaves no tag
new_case failed-run
state '.dispatch["linux.yml"] = {seq: [["completed", "failure"]], jobs: [{name: "install alpine", conclusion: "failure"},
  {name: "build", conclusion: "success"}]}'
release check "$VERSION"
is "failed run: exit code" "$RC_STOP" "$rc"
says "failed run: names the job" 'install alpine'
says "failed run: the link" 'actions/runs/[0-9]+'
says "failed run: the command that goes on" "check $VERSION"
is "failed run: no tag" "" "$(local_tag "$VERSION")"
new_case failed-gate; export FAKE_GATE_RC=1
release check "$VERSION"
is "failed gate: exit code" "$RC_STOP" "$rc"
says "failed gate: says which step" 'gate'
is "failed gate: no tag" "" "$(local_tag "$VERSION")"
unset FAKE_GATE_RC
new_case main-moved
"$REAL_GIT" clone -q "$origin" "$case_dir/other"
state '.hooks = [{match: "^(workflow run|api .*dispatches)", sh: $s}]' --arg s "cd '$case_dir/other' && echo x >x && '$REAL_GIT' add x && '$REAL_GIT' commit -qm 'docs: x' && '$REAL_GIT' push -q origin main"
release check "$VERSION"
is "main moved: exit code" "$RC_STOP" "$rc"
says "main moved: says main" 'main'
is "main moved: no tag" "" "$(local_tag "$VERSION")"

# --- ten gh errors in a row stop it
new_case gh-down
state '.fail = [{match: "run (list|view)|actions/(.*)runs", skip: 1, times: $n}]' --argjson n "$ERRORS_FOREVER"
release check "$VERSION"
is "gh keeps failing: exit code" "$RC_STOP" "$rc"
is "gh keeps failing: no tag" "" "$(local_tag "$VERSION")"

# --- a rehearsal
new_case rehearsal-no-modules; NODE_MODULES=""
refused_cheaply "rehearsal without node_modules" 'AGENT_KIT_TEST_NODE_MODULES' "$REHEARSAL"
NODE_MODULES="$work/node_modules"
new_case rehearsal; export FAKE_UNAME=Linux
changelog "$repo" "## Unreleased" "" "- soon"; commit_main "docs: x" push
release check "$REHEARSAL"
is "rehearsal on Linux: exit code" "$RC_DONE" "$rc"
says "rehearsal on Linux: the bash of a Mac is unproved" "$MAC_BASH"
is "rehearsal: the tag" "$(g rev-parse HEAD)" "$(local_tag "$REHEARSAL")"
is "rehearsal: no published run for itself" 0 "$(calls "^dispatched published $REHEARSAL")"
unset FAKE_UNAME

exit "$fails"
