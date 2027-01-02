#!/usr/bin/env bash
# kit/bin/host/cr-watch over the GitHub driver: watches one pull request through kit-bin/host/code-host and a fake `gh`, from a
# scratch repository whose origin is a made-up GitHub link, and exits when the session has something to do.
# The fake answers poll K with $FAKE/poll-K.json (the last file again once they run out) and logs every call.
# Logins, repos and links are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_ACT=1
readonly EXIT_USAGE=2
readonly EXIT_TIMEOUT=3
readonly PR=5 NO_SUCH_PR=999999
readonly EMPTY_POLLS=2 SAME_POLLS=2
readonly USAGE_LIMIT=10        # seconds for a run that only prints its usage
readonly URL_PR=42
readonly RUN_LIMIT=30          # seconds a single run may take before the suite gives up on it
readonly POLLS_TO_READY=3      # pending, passed, passed again
readonly SHORT_TIMEOUT=2
readonly QUIET_SECONDS=2
readonly RETRIES=2
readonly EXIT_APPROVAL=4
readonly T_0900="2026-01-10T09:00:00Z"
readonly T_0930="2026-01-10T09:30:00Z"
readonly T_1005="2026-01-10T10:05:00Z"
readonly T_1030="2026-01-10T10:30:00Z"
readonly T_1230="2026-01-10T12:30:00Z"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
pw="$src/kit/bin/host/cr-watch"
[ -x "$pw" ] || { echo "  cr-watch: $pw is missing or not executable"; exit 1; }
repo="$tmp/repo"; git init -q "$repo"; git -C "$repo" remote add origin git@github.com:o/r.git
cd "$repo" || exit 1
unset AGENT_KIT_PROJECT

bindir="$tmp/bin"; mkdir -p "$bindir"
cat >"$bindir/gh" <<'EOF'
#!/usr/bin/env bash
d="$FAKE"
{ printf '%s\037' "$@"; printf '\n'; } >>"$d/calls"
[ -z "${FAKE_FAIL:-}" ] || { echo "HTTP 502: bad gateway" >&2; exit 1; }
[ -z "${FAKE_FAIL_MSG:-}" ] || { echo 1 >"$d/n"; echo "$FAKE_FAIL_MSG" >&2; exit 1; }
case "$1 $4" in
  "api graphql")
    n=$(( $(cat "$d/n" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$d/n"
    f="$d/poll-$n.json"; [ -f "$f" ] || f="$(ls "$d"/poll-*.json | sort -V | tail -1)"
    cat "$f" ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$bindir/gh"
export PATH="$bindir:$PATH"
unset CR_WATCH_ADVISORY CR_WATCH_RETRIES CR_WATCH_EMPTY_POLLS CR_WATCH_REVIEW_BOTS
export CR_WATCH_QUIET=0   # the quiet period has its own case below

readonly HEAD_DATE="2026-01-10T10:00:00Z"
# answer STATE MERGE CHECKS TALK THREADS [REVIEWS] [EXTRA]: one GraphQL answer. CHECKS is a JSON array of rollup nodes,
# TALK of issue comments, THREADS of review threads, REVIEWS of reviews; EXTRA is a JSON object merged into the pull request.
answer() {
  # bash 3.2 keeps the backslash of "${7:-{\}}"
  local extra="${7:-}"; [ -n "$extra" ] || extra='{}'
  jq -n --arg state "$1" --arg merge "$2" --argjson checks "$3" --argjson talk "$4" --argjson threads "$5" \
    --argjson reviews "${6:-[]}" --argjson extra "$extra" --arg hd "$HEAD_DATE" '
    {data: {viewer: {login: "me"}, repository: {pullRequest: ({
      url: "https://github.com/o/r/pull/5", state: $state, mergeStateStatus: $merge, reviewDecision: null,
      headRefOid: "abcdef1234567890", isInMergeQueue: false, autoMergeRequest: null,
      commits: {nodes: [{commit: {committedDate: $hd, statusCheckRollup: {contexts: {nodes: $checks}}}}]},
      comments: {nodes: $talk}, reviews: {nodes: $reviews}, reviewThreads: {nodes: $threads}} + $extra)}}}'
}
run_() {   # setup: run_ ARGS..., polls already written. Sets OUT, RC.
  OUT="$(timeout "$RUN_LIMIT" "$pw" "$@" --interval 0 2>"$tmp/err")"; RC=$?
}
reset() { rm -rf "$tmp/fake"; mkdir -p "$tmp/fake"; export FAKE="$tmp/fake"; unset FAKE_FAIL; }
cr() { printf '{"__typename":"CheckRun","name":"%s","status":"%s","conclusion":%s,"detailsUrl":"https://ci/%s","isRequired":%s,"startedAt":"%s"}' "$1" "$2" "$3" "$1" "$4" "${5:-2026-01-10T10:01:00Z}"; }
# comment LOGIN PUBLISHED BODY [TYPE] [EDITED]
comment() { printf '{"author":{"login":"%s","__typename":"%s"},"publishedAt":"%s","lastEditedAt":%s,"url":"https://github.com/o/r/pull/5#c-%s","body":"%s"}' \
  "$1" "${4:-User}" "$2" "${5:-null}" "$1" "$3"; }
# review LOGIN SUBMITTED STATE COMMIT BODY
review() { printf '{"author":{"login":"%s"},"submittedAt":%s,"commit":{"oid":"%s"},"url":"https://github.com/o/r/pull/5#r-%s","body":"%s","state":"%s"}' \
  "$1" "$2" "$4" "$1" "$5" "$3"; }
pass_req="[$(cr build COMPLETED '"SUCCESS"' true)]"

# The snapshot carries the pull request's description as `body`, which kit-bin/landing/landing-message reads.
readonly PR_NUMBER=5
readonly PR_BODY="A made-up description"
reset; answer OPEN CLEAN "$pass_req" '[]' '[]' '[]' "{\"body\":\"$PR_BODY\"}" >"$FAKE/poll-1.json"
out="$("$src/kit/bin/host/code-host" snapshot $PR_NUMBER 2>&1)"; check "github: snapshot" 0 "$?"
check "github: the description comes as body" "$PR_BODY" "$(jq -r .body <<<"$out")"

# Merged: exit 0 with the link and a resume line.
reset; answer MERGED CLEAN "$pass_req" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"
check "merged" 0 "$RC"; contains "merged: link" "merged: https://github.com/o/r/pull/5" "$OUT"
contains "merged: resume line" "resume: --since $HEAD_DATE" "$OUT"

# Closed without a merge: the session has to act.
reset; answer CLOSED CLEAN "$pass_req" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "closed" "$EXIT_ACT" "$RC"; contains "closed: line" "closed without merging" "$OUT"

# Green: two identical polls with the required check passed. Talk from the gh user and a CI bot is not reported.
reset
answer OPEN BLOCKED "$pass_req" "[$(comment me 2026-01-10T11:00:00Z mine),$(comment github-actions 2026-01-10T11:00:01Z deployed)]" '[]' >"$FAKE/poll-1.json"
run_ "$PR" --until green
check "green" 0 "$RC"; contains "green: line" "green on abcdef1: 1 pass" "$OUT"
lacks "green: own talk" "mine" "$OUT"; lacks "green: CI bot talk" "deployed" "$OUT"
contains "green: resume moves past seen talk" "resume: --since 2026-01-10T11:00:00Z" "$OUT"
[ "$(cat "$FAKE/n")" -ge "$SAME_POLLS" ] || { echo "  green: called after one poll; two identical polls are needed"; fails=$((fails+1)); }

# A new comment from someone else: exit 1, one line naming who and where, and a resume line past it.
reset; answer OPEN CLEAN "$pass_req" "[$(comment alice 2026-01-10T12:00:00Z 'please <b>rename</b> this')]" '[]' >"$FAKE/poll-1.json"
run_ "$PR"
check "comment" "$EXIT_ACT" "$RC"
contains "comment: line" "comment from alice: read it with kit-bin/reader/read-talk ${PR} --since $HEAD_DATE https://github.com/o/r/pull/${PR}#c-alice" "$OUT"
lacks "comment: its text is not printed" "rename" "$OUT"
contains "comment: resume" "resume: --since 2026-01-10T12:00:00Z" "$OUT"
# The same comment with --since at its time is old news.
run_ "$PR" --since 2026-01-10T12:00:00Z
check "comment: --since skips it" 0 "$RC"; lacks "comment: not repeated" "alice" "$OUT"
# Talk older than the head commit is skipped by default.
reset; answer OPEN CLEAN "$pass_req" "[$(comment bob 2026-01-09T00:00:00Z old)]" '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "talk before the push" 0 "$RC"; lacks "talk before the push: not reported" "bob" "$OUT"

# A review thread reply counts as talk; an unresolved thread blocks ready.
reset
thread='[{"isResolved":false,"path":"src/a.ts","comments":{"nodes":['"$(comment me $T_0900 q)"']}}]'
answer OPEN CLEAN "$pass_req" '[]' "$thread" >"$FAKE/poll-1.json"
run_ "$PR"; check "unresolved thread" "$EXIT_ACT" "$RC"; contains "unresolved: line" "unresolved threads on abcdef1" "$OUT"
reset
thread='[{"isResolved":true,"path":"src/a.ts","comments":{"nodes":['"$(comment greptile-apps 2026-01-10T13:00:00Z 'null check')"']}}]'
answer OPEN CLEAN "$pass_req" '[]' "$thread" >"$FAKE/poll-1.json"
run_ ${PR}; check "bot thread comment" "$EXIT_ACT" "$RC"; contains "bot thread: line" "thread comment on src/a.ts from greptile-apps: read it with kit-bin/reader/read-talk ${PR} --since $HEAD_DATE https://github.com/o/r/pull/${PR}#c-greptile-apps" "$OUT"
lacks "bot thread: its text is not printed" "null check" "$OUT"

# The line of a threaded comment ends with its thread.
reset
thread='[{"id":"T_1","isResolved":false,"path":"src/a.ts","comments":{"nodes":['"$(comment alice 2026-01-10T13:00:00Z 'do this')"']}}]'
answer OPEN CLEAN "$pass_req" '[]' "$thread" >"$FAKE/poll-1.json"
run_ ${PR}; contains "threaded: line ends with the thread" "read-talk ${PR} --since $HEAD_DATE https://github.com/o/r/pull/${PR}#c-alice (thread T_1)" "$OUT"
lacks "threaded: its text is not printed" "do this" "$OUT"
# Only an entry the driver says the owner wrote keeps its text; a driver with no written_by counts as unknown.
entry_() { printf '{"kind":"comment","who":"%s","bot":false,"at":"2026-01-10T11:00:00Z","url":"https://h/%s","body":"%s","thread":null%s}' "$1" "$1" "$2" "$3"; }
printf '{"url":"https://h/cr","state":"open","head":"abcdef1234567890","head_date":"%s","viewer":"me","merge":"clean","decision":"none","queued":false,"checks":[],"head_marks":[],"unresolved":[],"talk":[%s,%s,%s,%s]}' \
  "$HEAD_DATE" "$(entry_ ann 'kept words' ',"written_by":"owner"')" "$(entry_ ben 'first hidden' ',"written_by":"other"')" \
  "$(entry_ cat 'second hidden' ',"written_by":"unknown"')" "$(entry_ dan 'third hidden' '')" >"$tmp/own-snapshot.json"
printf '{"code_host":{"driver":"cat %s #"}}' "$tmp/own-snapshot.json" >"$tmp/own-adapter.json"
AGENT_KIT_PROJECT="$tmp/own-adapter.json" run_ "$PR"
check "own driver: exit" "$EXIT_ACT" "$RC"
contains "written_by owner keeps its text" "comment from ann: kept words https://h/ann" "$OUT"
for who in ben cat dan; do contains "$who: no text, the command instead" "comment from $who: read it with kit-bin/reader/read-talk ${PR} --since $HEAD_DATE https://h/$who" "$OUT"; done
lacks "no text from anyone else" "hidden" "$OUT"

# A failed required check: exit 1 with its name and link. A failed check that is not required does not gate.
reset; answer OPEN CLEAN "[$(cr build COMPLETED '"FAILURE"' true)]" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "required failed" "$EXIT_ACT" "$RC"; contains "required failed: line" "check failed: build https://ci/build" "$OUT"
reset; answer OPEN UNSTABLE "[$(cr build COMPLETED '"SUCCESS"' true),$(cr lint COMPLETED '"FAILURE"' false)]" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "optional failed" 0 "$RC"; contains "optional failed: ready" "ready on abcdef1" "$OUT"
# With no required checks, every check gates, except the advisory ones.
reset; answer OPEN CLEAN "[$(cr test COMPLETED '"FAILURE"' false)]" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "no required: any failure gates" "$EXIT_ACT" "$RC"
reset; answer OPEN CLEAN "[$(cr test COMPLETED '"SUCCESS"' false),$(cr CodeRabbit IN_PROGRESS null false)]" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "advisory pending is not waited for" 0 "$RC"
reset; answer OPEN CLEAN "[$(cr test COMPLETED '"SUCCESS"' false),$(cr CodeRabbit COMPLETED '"FAILURE"' false)]" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "advisory failure does not gate" 0 "$RC"

# Pending, then passed: ready only after the passed set is seen twice.
reset
answer OPEN CLEAN "[$(cr build IN_PROGRESS null true)]" '[]' '[]' >"$FAKE/poll-1.json"
answer OPEN CLEAN "$pass_req" '[]' '[]' >"$FAKE/poll-2.json"
run_ "$PR"; check "pending then pass" 0 "$RC"; contains "pending then pass: ready" "ready on abcdef1: 1 pass; merge state clean" "$OUT"
[ "$(cat "$FAKE/n")" -ge "$POLLS_TO_READY" ] || { echo "  pending then pass: ready after $(cat "$FAKE/n") polls; needs $POLLS_TO_READY"; fails=$((fails+1)); }

# Merge states: DIRTY always acts; BEHIND, BLOCKED and DRAFT block ready but not green.
for st in DIRTY BEHIND BLOCKED DRAFT; do
  reset; answer OPEN "$st" "$pass_req" '[]' '[]' >"$FAKE/poll-1.json"
  run_ "$PR"; check "$st: ready" "$EXIT_ACT" "$RC"
done
reset; answer OPEN DIRTY "$pass_req" '[]' '[]' >"$FAKE/poll-1.json"; run_ "$PR"; contains "DIRTY: line" "conflicts with the base branch" "$OUT"
reset; answer OPEN BEHIND "$pass_req" '[]' '[]' >"$FAKE/poll-1.json"; run_ "$PR" --until green; check "BEHIND: green" 0 "$RC"

# A head with no checks is green after CR_WATCH_EMPTY_POLLS polls.
reset; answer OPEN CLEAN '[]' '[]' '[]' >"$FAKE/poll-1.json"
CR_WATCH_EMPTY_POLLS="$EMPTY_POLLS" run_ "$PR" --until green; check "no checks" 0 "$RC"; contains "no checks: line" "green on abcdef1: no gate checks" "$OUT"

# Timeout: exit 3 naming what is still pending.
reset; answer OPEN CLEAN "[$(cr build IN_PROGRESS null true)]" '[]' '[]' >"$FAKE/poll-1.json"
OUT="$(timeout "$RUN_LIMIT" "$pw" "$PR" --interval 1 --timeout 1 2>/dev/null)"; RC=$?
check "timeout" "$EXIT_TIMEOUT" "$RC"; contains "timeout: pending names" "still pending: build" "$OUT"

# The repo: from a URL, else from the origin remote.
reset; answer MERGED CLEAN '[]' '[]' '[]' >"$FAKE/poll-1.json"
run_ https://github.com/acme/web/pull/$URL_PR
check "url" 0 "$RC"
calls="$(tr '\037' ' ' <"$FAKE/calls")"
contains "url: host" "--hostname github.com" "$calls"
contains "url: owner" "owner=acme" "$calls"; contains "url: name" "name=web" "$calls"; contains "url: number" "number=$URL_PR" "$calls"
reset; answer MERGED CLEAN '[]' '[]' '[]' >"$FAKE/poll-1.json"
run_ "#$PR"; calls="$(tr '\037' ' ' <"$FAKE/calls")"
contains "number: origin host" "--hostname github.com" "$calls"; contains "number: owner" "owner=o" "$calls"
lacks "reads only" "pr merge" "$calls"

# Review fixes, round 1 ---------------------------------------------------------------------------------------------------
# A review counts at its submission: started before --since, submitted after, it is reported. A pending one is not.
reset; answer OPEN CLEAN "$pass_req" '[]' '[]' "[$(review carol "\"$T_1230\"" COMMENTED abcdef1234567890 'looks off')]" >"$FAKE/poll-1.json"
run_ ${PR} --since 2026-01-10T12:00:00Z; check "review at submission" "$EXIT_ACT" "$RC"; contains "review: line" "review (commented) from carol: read it with kit-bin/reader/read-talk ${PR} --since 2026-01-10T12:00:00Z https://github.com/o/r/pull/${PR}#r-carol" "$OUT"
lacks "review: its text is not printed" "looks off" "$OUT"
reset; answer OPEN CLEAN "$pass_req" '[]' '[]' "[$(review carol null PENDING abcdef1234567890 'draft')]" >"$FAKE/poll-1.json"
run_ "$PR"; check "pending review" 0 "$RC"; lacks "pending review: not reported" "draft" "$OUT"
# A bot's comment counts at its last edit; a person's edit does not move it.
reset; answer OPEN CLEAN "$pass_req" "[$(comment summarybot $T_1030 'new verdict' Bot "\"$T_1230\"")]" '[]' >"$FAKE/poll-1.json"
run_ ${PR} --since 2026-01-10T12:00:00Z; check "bot edit" "$EXIT_ACT" "$RC"; contains "bot edit: line" "comment from summarybot: read it with kit-bin/reader/read-talk ${PR} --since 2026-01-10T12:00:00Z" "$OUT"
lacks "bot edit: its text is not printed" "new verdict" "$OUT"
reset; answer OPEN CLEAN "$pass_req" "[$(comment dave $T_1030 'typo fixed' User "\"$T_1230\"")]" '[]' >"$FAKE/poll-1.json"
run_ "$PR" --since 2026-01-10T12:00:00Z; check "person edit" 0 "$RC"
# Of two runs with one name, the newest counts.
reset; answer OPEN CLEAN "[$(cr labels COMPLETED '"FAILURE"' false 2026-01-10T10:01:00Z),$(cr labels COMPLETED '"SUCCESS"' false $T_1005)]" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "newest run wins" 0 "$RC"
reset; answer OPEN CLEAN "[$(cr labels COMPLETED '"SUCCESS"' false 2026-01-10T10:01:00Z),$(cr labels COMPLETED '"FAILURE"' false $T_1005)]" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "newest run fails" "$EXIT_ACT" "$RC"
# Two workflows with a job of one name: a failure in one is not hidden by a pass in the other.
wf() { printf '{"__typename":"CheckRun","name":"test","status":"COMPLETED","conclusion":"%s","detailsUrl":"https://ci/%s","isRequired":false,"startedAt":"%s","checkSuite":{"workflowRun":{"workflow":{"name":"%s"}}}}' "$2" "$1" "$3" "$1"; }
reset; answer OPEN UNSTABLE "[$(wf ci FAILURE 2026-01-10T10:01:00Z),$(wf integration SUCCESS "$T_1005")]" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "same job name in two workflows" "$EXIT_ACT" "$RC"; contains "two workflows: line" "check failed: ci / test" "$OUT"
# A comment that quotes gh's not-found message is talk, not a missing pull request.
reset; answer OPEN CLEAN "$pass_req" "[$(comment erin 2026-01-09T00:00:00Z 'gh said: Could not resolve to a PullRequest')]" '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "quoted not-found" 0 "$RC"
# Only advisory checks: the gate is empty, so it is green after the empty polls.
reset; answer OPEN CLEAN "[$(cr CodeRabbit COMPLETED '"SUCCESS"' false)]" '[]' '[]' >"$FAKE/poll-1.json"
CR_WATCH_EMPTY_POLLS="$EMPTY_POLLS" run_ "$PR"; check "only advisory checks" 0 "$RC"
# A review bot that has spoken holds ready until it reviewed the head.
reset; answer OPEN CLEAN "$pass_req" '[]' '[]' "[$(review greptile-apps "\"$T_0900\"" COMMENTED 0000000old '')]" >"$FAKE/poll-1.json"
OUT="$(timeout "$RUN_LIMIT" "$pw" "$PR" --interval 1 --timeout "$SHORT_TIMEOUT" 2>/dev/null)"; RC=$?
check "review bot pending" "$EXIT_TIMEOUT" "$RC"; contains "review bot pending: named" "review by greptile-apps" "$OUT"
reset; answer OPEN CLEAN "$pass_req" '[]' '[]' "[$(review greptile-apps "\"$T_0900\"" COMMENTED 0000000old ''),$(review greptile-apps "\"$T_0930\"" COMMENTED abcdef1234567890 '')]" >"$FAKE/poll-1.json"
run_ "$PR"; check "review bot done on head" 0 "$RC"
reset; answer OPEN CLEAN "$pass_req" "[$(comment macroscope-app $T_0900 'Reviewed up to abcdef1' Bot)]" '[]' >"$FAKE/poll-1.json"
run_ "$PR"; check "review bot summary names the head" 0 "$RC"
# The quiet period holds ready for CR_WATCH_QUIET seconds after the head is first seen.
reset; answer OPEN CLEAN "$pass_req" '[]' '[]' >"$FAKE/poll-1.json"
t0="$(date +%s)"; OUT="$(CR_WATCH_QUIET="$QUIET_SECONDS" timeout "$RUN_LIMIT" "$pw" "$PR" --interval 1 2>/dev/null)"; RC=$?
check "quiet period" 0 "$RC"; [ $(($(date +%s) - t0)) -ge "$QUIET_SECONDS" ] || { echo "  quiet period: ready before $QUIET_SECONDS s"; fails=$((fails+1)); }
# Review decisions: an approval missing is exit 4; changes requested is exit 1.
reset; answer OPEN BLOCKED "$pass_req" '[]' '[]' '[]' '{"reviewDecision":"REVIEW_REQUIRED"}' >"$FAKE/poll-1.json"
run_ "$PR"; check "approval required" "$EXIT_APPROVAL" "$RC"; contains "approval: line" "waiting on an approving review" "$OUT"
reset; answer OPEN CLEAN "$pass_req" '[]' '[]' '[]' '{"reviewDecision":"CHANGES_REQUESTED"}' >"$FAKE/poll-1.json"
run_ "$PR"; check "changes requested" "$EXIT_ACT" "$RC"
# --until merged: waits while queued or set to auto-merge, exits 0 on the merge, 1 when nothing will merge it.
reset
answer OPEN BLOCKED "$pass_req" '[]' '[]' '[]' '{"isInMergeQueue":true}' >"$FAKE/poll-1.json"
answer OPEN CLEAN "$pass_req" '[]' '[]' '[]' '{"autoMergeRequest":{"enabledAt":"2026-01-10T11:00:00Z"}}' >"$FAKE/poll-2.json"
answer MERGED CLEAN "$pass_req" '[]' '[]' >"$FAKE/poll-3.json"
run_ "$PR" --until merged; check "merged mode" 0 "$RC"; contains "merged mode: line" "merged:" "$OUT"
reset; answer OPEN CLEAN "$pass_req" '[]' '[]' >"$FAKE/poll-1.json"
run_ "$PR" --until merged; check "merged mode, nothing queued" "$EXIT_ACT" "$RC"; contains "merged mode: nothing" "nothing will merge it" "$OUT"

# gh keeps failing: exit 1 after CR_WATCH_RETRIES polls.
reset; export FAKE_FAIL=1
CR_WATCH_RETRIES="$RETRIES" run_ https://github.com/o/r/pull/5
check "gh fails" "$EXIT_ACT" "$RC"; contains "gh fails: line" "the driver failed $RETRIES polls in a row" "$OUT"
unset FAKE_FAIL

# No such pull request: exit 2, as real gh answers it (exit 1, a NOT_FOUND message) and as a null.
reset; printf '{"data":{"viewer":{"login":"me"},"repository":{"pullRequest":null}}}' >"$FAKE/poll-1.json"
run_ "$PR"; check "no such PR (null)" "$EXIT_USAGE" "$RC"
reset; export FAKE_FAIL_MSG="gh: Could not resolve to a PullRequest with the number of 999999. (repository.pullRequest)"
run_ "$NO_SUCH_PR"; check "no such PR (gh error)" "$EXIT_USAGE" "$RC"; [ "$(cat "$FAKE/n" 2>/dev/null || echo 1)" -le 1 ] || { echo "  no such PR: retried"; fails=$((fails+1)); }
unset FAKE_FAIL_MSG

# Bad arguments: exit 2 before any gh call.
reset
for args in "" "abc" "$PR --until done" "$PR --until any-change" "$PR --since yesterday" "$PR --interval x" "$PR $PR"; do
  # shellcheck disable=SC2086  # split on purpose
  timeout "$USAGE_LIMIT" "$pw" $args >/dev/null 2>&1; rc=$?
  check "bad args '$args'" "$EXIT_USAGE" "$rc"
done
[ ! -s "$FAKE/calls" ] || { echo "  bad args: gh was called"; fails=$((fails+1)); }

exit "$((fails > 0))"
