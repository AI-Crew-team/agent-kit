#!/usr/bin/env bash
# kit/bin/host/code-host and its drivers: which driver a repository gets (the adapter first, else the origin host), a project's
# own driver, the plain-git driver against a local bare origin, and the GitLab driver through a fake `glab`, alone and
# under kit-bin/host/cr-watch. Hosts, projects, logins and links are made up.
source "$(dirname "$0")/../lib/lib.sh"
readonly EXIT_ACT=1
readonly EXIT_USAGE=2
readonly SHORT_SHA_LEN=7
readonly EXIT_NONE=3
readonly EXIT_APPROVAL=4
readonly RUN_LIMIT=30
readonly IID=7
readonly FILE_MODE=100644
readonly PIPELINE=900
readonly JOB_TEST=901
readonly JOB_LINT=902
readonly NOTE_ID=55
readonly NOTE_SYSTEM=56
readonly NOTE_BOT=57
readonly NOTE_OPEN=60
readonly NOTE_REPLY=77
readonly PR=5
readonly BASE_SHA="1111111"
readonly OLD_HEAD="2222222"
readonly ITEM=3
readonly REFS="Refs: #42"
readonly SQUASH_BODY=$'What was done.\n\nRefs: #42'
readonly MR_TITLE="Add x"
readonly OFFSET_TIME="2026-01-10T12:00:00.000+02:00"
readonly MR_URL="https://gitlab.example.com/g/p/-/merge_requests/$IID"
readonly MR_REF="g/p!$IID"
readonly HEAD="abcdef1234567890abcdef1234567890abcdef12"
readonly T_1000="2026-01-10T10:00:00Z"
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT
ch="$src/kit/bin/host/code-host"
ch_gitlab="$src/kit/bin/host/code-host-gitlab"   # merge goes to a driver directly in the driver tests: the front door asks for a proof record
ch_github="$src/kit/bin/host/code-host-github"
unset AGENT_KIT_PROJECT CR_WATCH_ADVISORY CR_WATCH_RETRIES CR_WATCH_EMPTY_POLLS CR_WATCH_REVIEW_BOTS
export CR_WATCH_QUIET=0

newrepo() {   # newrepo NAME [ORIGIN]: a fresh repository; sets R
  R="$tmp/$1"; git init -q -b main "$R"; git -C "$R" config user.email t@example.com; git -C "$R" config user.name t
  [ -z "${2:-}" ] || git -C "$R" remote add origin "$2"
}
driver_of() { ( cd "$R" && "$ch" driver ); }

# --- which driver ------------------------------------------------------------------------------------------------------
for pair in "git@github.com:o/r.git=github" "https://github.example.com/o/r.git=github" "https://gitlab.com/g/sub/p.git=gitlab" \
            "ssh://git@gitlab.example.com:2222/g/p.git=gitlab" "https://git.example.com/o/r.git=git" "/srv/repos/r.git=git"; do
  newrepo "d$RANDOM" "${pair%=*}"
  contains "origin ${pair%=*}" "driver: ${pair##*=} (origin host" "$(driver_of)"
done
newrepo none; contains "no origin is git" "driver: git (origin host (none))" "$(driver_of)"

# The adapter wins over the origin host: a built-in name, or the project's own command with the arguments appended.
newrepo adapter git@github.com:o/r.git
printf '{"code_host": {"driver": "gitlab"}}\n' >"$R/agent-kit.json"
contains "adapter built-in" "driver: gitlab (code_host.driver in" "$(driver_of)"
mkdir -p "$R/scripts"; printf '#!/bin/sh\nprintf "%%s|" "$@"; pwd\n' >"$R/scripts/drv.sh"
printf '{"code_host": {"driver": "sh scripts/drv.sh"}}\n' >"$R/agent-kit.json"
mkdir -p "$R/sub"; out="$(cd "$R/sub" && "$ch" reply "$PR" 'two words')"
contains "own driver: arguments kept apart" "reply|5|two words|" "$out"
contains "own driver: runs from the root" "$(cd "$R" && pwd -P)" "$out"
printf '{"code_host": {"open_item": "true"}}\n' >"$R/agent-kit.json"
contains "adapter without the key" "the adapter has no code_host.driver; origin host github.com" "$(driver_of)"

# --- the plain-git driver ----------------------------------------------------------------------------------------------
bare="$tmp/origin.git"; git init -q --bare -b main "$bare"
newrepo plain "$bare"
git -C "$R" commit -q --allow-empty -m base; git -C "$R" push -q origin main 2>/dev/null; git -C "$R" switch -q -c fast/x
git -C "$R" commit -q --allow-empty -m change
out="$(cd "$R" && "$ch" info)"; contains "git: no change requests" '"change_requests":false' "$out"
out="$(cd "$R" && printf 'T\nD\n' | "$ch" open main 2>/dev/null)"; rc=$?
check "git: open" 0 "$rc"; contains "git: says the host has no change requests" "none (this host has no change requests;" "$out"
lacks "git: no word about a record when no request was made" "leaves it alone" "$(cd "$R" && printf 'T\nD\n' | "$ch" open main 2>&1)"
contains "git: names the land command" "the project's land command" "$out"
contains "git: the landing is one squash commit" "one squash commit" "$out"
contains "git: the fallback is a squash" "git merge --squash origin/fast/x" "$out"
contains "git: the fallback message has all three parts" "a summary of what was done" "$out"
contains "git: the fallback points to landing-message" "kit-bin/landing/landing-message" "$out"
contains "git: the fallback composes the message from a file" "kit-bin/landing/landing-message --file" "$out"
contains "git: the fallback commits that message" "git commit -F" "$out"
contains "git: the fallback checks the landing" "kit-bin/landing/landing-message --check HEAD" "$out"
contains "git: the fallback fetches first" "git fetch origin, then" "$out"
contains "git: the fallback pushes the base last" ", then git push origin main." "$out"
contains "git: the fallback without an item id" "no item id: leave out both landing-message steps" "$out"
contains "git: the fallback runs in the folder that has the base checked out" "in the folder that has main checked out" "$out"
contains "git: the fallback is not for the item's worktree" "not in the item's worktree" "$out"
contains "git: the fallback needs nothing staged" "git diff --cached --quiet" "$out"
contains "git: staged files are a blocker" "staged files are a blocker" "$out"
contains "git: the switch is for a folder on another branch" "git switch main only when that folder is on another branch" "$out"
order="$(printf '%s' "$out" | /usr/bin/grep -o 'git diff --cached --quiet\|git fetch\|git switch\|git merge --squash\|git commit -F\|--check HEAD\|git push' | tr '\n' ' ')"
check "git: the fallback steps are in order" "git diff --cached --quiet git fetch git switch git merge --squash git commit -F --check HEAD git push " "$order"
lacks "git: no merge-commit landing" "--no-ff" "$out"
[ "$(git -C "$bare" rev-parse fast/x 2>/dev/null)" = "$(git -C "$R" rev-parse HEAD)" ] || { echo "  git: open did not push the branch"; fails=$((fails+1)); }
[ "$(git -C "$bare" rev-parse main)" != "$(git -C "$R" rev-parse HEAD)" ] || { echo "  git: open pushed the base"; fails=$((fails+1)); }
(cd "$R" && "$ch" snapshot 1 >/dev/null 2>&1); check "git: snapshot" "$EXIT_NONE" "$?"
(cd "$R" && "$ch" list main >/dev/null 2>&1); check "git: list has no change requests" "$EXIT_NONE" "$?"
(cd "$R" && "$ch" label 1 add auto >/dev/null 2>&1); check "git: label has no change requests" "$EXIT_NONE" "$?"
(cd "$R" && timeout "$RUN_LIMIT" "$src/kit/bin/host/cr-watch" 1 --interval 0 >/dev/null 2>&1); check "git: cr-watch has nothing to watch" "$EXIT_USAGE" "$?"

# --- the GitLab driver, through a fake glab ----------------------------------------------------------------------------
bindir="$tmp/bin"; mkdir -p "$bindir"
cat >"$bindir/glab" <<'EOF'
#!/usr/bin/env bash
d="$FAKE"
{ printf '%s\037' "$@"; printf '\n'; } >>"$d/calls"
method=GET path="" target=""
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    --hostname) shift 2 ;;
    -f|-F) case "$2" in target_branch=*) target="${2#*=}" ;; esac; shift 2 ;;
    --paginate) shift ;;
    *) path="$1"; shift ;;
  esac
done
[ -z "${FAKE_404:-}" ] || { echo '{"message":"404 Not found"}'; echo "glab: 404 Not found (HTTP 404)" >&2; exit 1; }
path="${path%%\?*}"
case "$method $path" in
  "GET user") f=user ;;
  "GET projects/g%2Fp") f=project ;;
  "GET projects/g%2Fp/merge_requests") f=find ;;
  "GET projects/g%2Fp/merge_requests/"*/discussions) f=discussions ;;
  "GET projects/g%2Fp/merge_requests/"*) n=$(( $(cat "$d/n" 2>/dev/null || echo 0) + 1 )); echo "$n" >"$d/n"
     f="mr-$n"; [ -f "$d/$f.json" ] || f="$(cd "$d" && ls mr-*.json | sort -V | tail -1 | sed 's/\.json$//')" ;;
  "PUT projects/g%2Fp/merge_requests/"*/merge) f=merge ;;
  "PUT projects/g%2Fp/merge_requests/"*) f=put ;;
  "GET projects/g%2Fp/pipelines/"*/jobs) f=jobs ;;
  "GET projects/g%2Fp/repository/commits/"*) f=commit ;;
  "GET projects/g%2Fp/issues/"*) f=issue ;;
  "POST projects/g%2Fp/merge_requests/"*/notes) f=note ;;
  *) echo "fake glab: unexpected $method $path" >&2; exit 1 ;;
esac
if [ "$f" = find ]; then jq -c --arg t "$target" 'if $t == "" then . else map(select(.target_branch == $t)) end' "$d/find.json"; else cat "$d/$f.json"; fi
EOF
chmod +x "$bindir/glab"
export PATH="$bindir:$PATH"
newrepo gl git@gitlab.example.com:g/p.git
reset() { rm -rf "$tmp/fake"; mkdir -p "$tmp/fake"; : >"$tmp/fake/calls"; export FAKE="$tmp/fake"; unset FAKE_404
  printf '{"username":"me"}' >"$FAKE/user.json"
  printf '{"committed_date":"%s"}' "$OFFSET_TIME" >"$FAKE/commit.json"
  printf '[]' >"$FAKE/discussions.json"; printf '[]' >"$FAKE/jobs.json"; }
# mr STATUS [EXTRA]: a merge request whose head pipeline is on the head
readonly MR_DESCRIPTION="A made-up description of the change"
# bash 3.2 keeps the backslash of "${2:-{\}}", so the empty object has a name
readonly NO_EXTRA='{}'
mr() { jq -nc --arg s "$1" --arg h "$HEAD" --argjson extra "${2:-$NO_EXTRA}" --argjson pl "$PIPELINE" --argjson iid "$IID" \
  --arg url "$MR_URL" --arg ref "$MR_REF" --arg desc "$MR_DESCRIPTION" '{
  iid: $iid, state: "opened", draft: false, title: "Add x", description: $desc, target_branch: "main", source_branch: "fast/x", sha: $h,
  detailed_merge_status: $s, merge_when_pipeline_succeeds: false, merge_commit_sha: null, squash_commit_sha: null,
  web_url: $url, references: {full: $ref},
  head_pipeline: {id: $pl, sha: $h, ref: "fast/x", web_url: "https://gitlab.example.com/g/p/-/pipelines/900"}} + $extra'; }
job() { printf '{"id":%s,"name":"%s","status":"%s","allow_failure":%s,"web_url":"https://ci/%s","started_at":"2026-01-10T10:01:00.123Z"}' "$1" "$2" "$3" "$4" "$2"; }
snap() { (cd "$R" && "$ch" snapshot "${1:-$IID}"); }

reset; mr mergeable >"$FAKE/mr-1.json"
printf '[%s,%s]' "$(job "$JOB_TEST" test success false)" "$(job "$JOB_LINT" lint failed true)" >"$FAKE/jobs.json"
cat >"$FAKE/discussions.json" <<EOF
[{"id":"d1","individual_note":false,"notes":[{"id":$NOTE_ID,"system":false,"resolvable":true,"resolved":false,
  "author":{"username":"alice"},"body":"rename it","created_at":"2026-01-10T11:00:00.000Z","updated_at":"2026-01-10T11:00:00.000Z",
  "position":{"new_path":"src/a.ts"}}]},
 {"id":"d2","individual_note":true,"notes":[{"id":$NOTE_SYSTEM,"system":true,"resolvable":false,"author":{"username":"alice"},
  "body":"added 1 commit","created_at":"2026-01-10T11:01:00Z","updated_at":"2026-01-10T11:01:00Z"}]},
 {"id":"d3","individual_note":true,"notes":[{"id":$NOTE_BOT,"system":false,"resolvable":false,"author":{"username":"project_1_bot_x"},
  "body":"Reviewed abcdef1","created_at":"2026-01-10T09:00:00Z","updated_at":"2026-01-10T13:00:00Z"}]}]
EOF
s="$(snap)"; check "gitlab: snapshot" 0 "$?"
q() { jq -r "$1" <<<"$s"; }
contains "gitlab: the description comes as body" "$MR_DESCRIPTION" "$(q .body)"
contains "gitlab: state" "open clean none" "$(q '"\(.state) \(.merge) \(.decision)"')"
contains "gitlab: head date in UTC" "2026-01-10T10:00:00Z" "$(q .head_date)"
contains "gitlab: required job" "test true pass $JOB_TEST" "$(q '.checks[] | select(.name == "test") | "\(.name) \(.required) \(.bucket) \(.id)"')"
contains "gitlab: allow_failure is not required" "lint false fail" "$(q '.checks[] | select(.name == "lint") | "\(.name) \(.required) \(.bucket)"')"
contains "gitlab: thread comment" "thread comment on src/a.ts|alice|d1" "$(q '.talk[] | select(.who == "alice") | "\(.kind)|\(.who)|\(.thread)"')"
lacks "gitlab: system notes left out" "added 1 commit" "$(q '.talk[].body')"
contains "gitlab: a bot counts at its last edit" "2026-01-10T13:00:00Z" "$(q '.talk[] | select(.bot) | .at')"
contains "gitlab: head mark" "project_1_bot_x true" "$(q '.head_marks[] | select(.who == "project_1_bot_x") | "\(.who) \(.on_head)"')"
contains "gitlab: unresolved" "d1 https://gitlab.example.com/g/p/-/merge_requests/7#note_$NOTE_ID" "$(q '.unresolved[] | "\(.thread) \(.url)"')"

# Merge statuses and decisions.
for pair in conflict=dirty need_rebase=behind draft_status=draft not_approved=blocked ci_still_running=unknown requested_changes=blocked; do
  reset; mr "${pair%=*}" >"$FAKE/mr-1.json"
  contains "gitlab: ${pair%=*}" "${pair##*=}" "$(snap | jq -r .merge)"
done
reset; mr not_approved >"$FAKE/mr-1.json"; contains "gitlab: approval missing" review_required "$(snap | jq -r .decision)"
# A pipeline for an older commit is one pending check, not a pass.
reset; mr mergeable "{\"head_pipeline\":{\"id\":$PIPELINE,\"sha\":\"0000000\",\"ref\":\"fast/x\",\"web_url\":\"https://p\"}}" >"$FAKE/mr-1.json"
printf '[%s]' "$(job "$JOB_TEST" test success false)" >"$FAKE/jobs.json"
contains "gitlab: stale pipeline" "pipeline pending" "$(snap | jq -r '.checks[] | "\(.name) \(.bucket)"')"
# A merged-results pipeline (another sha, on the merge request's ref) counts when the head is a parent of its merge
# commit; one built on the previous head (right after a push) is one pending check.
reset; mr mergeable "{\"head_pipeline\":{\"id\":$PIPELINE,\"sha\":\"0000000\",\"ref\":\"refs/merge-requests/$IID/merge\",\"web_url\":\"https://p\"}}" >"$FAKE/mr-1.json"
printf '[%s]' "$(job "$JOB_TEST" test success false)" >"$FAKE/jobs.json"
printf '{"committed_date":"%s","parent_ids":["%s","%s"]}' "$OFFSET_TIME" "$BASE_SHA" "$HEAD" >"$FAKE/commit.json"
contains "gitlab: merged-results pipeline" "test pass" "$(snap | jq -r '.checks[] | "\(.name) \(.bucket)"')"
printf '{"committed_date":"%s","parent_ids":["%s","%s"]}' "$OFFSET_TIME" "$BASE_SHA" "$OLD_HEAD" >"$FAKE/commit.json"
contains "gitlab: merged-results pipeline of the old head" "pipeline pending" "$(snap | jq -r '.checks[] | "\(.name) \(.bucket)"')"
# A bot's note whose thread was resolved keeps its created time: resolving moved updated_at, not the text.
reset; mr mergeable >"$FAKE/mr-1.json"
printf '[{"id":"d5","individual_note":false,"notes":[{"id":%s,"system":false,"resolvable":true,"resolved":true,"author":{"username":"project_1_bot_x"},"body":"nit","created_at":"2026-01-10T09:00:00.000Z","updated_at":"2026-01-10T13:00:00.000Z","resolved_at":"2026-01-10T13:00:00.000Z"}]}]' "$NOTE_BOT" >"$FAKE/discussions.json"
contains "gitlab: a resolve is not an edit" "2026-01-10T09:00:00Z" "$(snap | jq -r '.talk[0].at')"
# Not found: exit 2.
reset; export FAKE_404=1; snap >/dev/null 2>&1; check "gitlab: not found" "$EXIT_USAGE" "$?"; unset FAKE_404
# A link names its own host and project.
reset; mr mergeable >"$FAKE/mr-1.json"
snap "https://gitlab.example.com/g/p/-/merge_requests/$IID" >/dev/null; check "gitlab: link" 0 "$?"
contains "gitlab: link host" "--hostname"$'\037'"gitlab.example.com" "$(cat "$FAKE/calls")"

# The snapshot's labels and created time: names as an array, the opening time in UTC.
reset; mr mergeable "{\"labels\":[\"bug\",\"ready\"],\"created_at\":\"$OFFSET_TIME\"}" >"$FAKE/mr-1.json"
s="$(snap)"; check "gitlab: snapshot with labels" 0 "$?"
check "gitlab: labels" '["bug","ready"]' "$(q '.labels | tojson')"
check "gitlab: created in UTC" "$T_1000" "$(q .created)"
reset; mr mergeable '{"created_at":"2026-01-10T08:00:00.000Z"}' >"$FAKE/mr-1.json"
s="$(snap)"; check "gitlab: no labels is an empty array" '[]' "$(q '.labels | tojson')"

# list BASE: the open requests into BASE, oldest first, drafts included, another base left out.
reset; printf '[]' >"$FAKE/find.json"
out="$(cd "$R" && "$ch" list main)"; check "gitlab: list with none" 0 "$?"; check "gitlab: list with none prints nothing" "" "$out"
printf '[{"web_url":"https://gl/mr/1","target_branch":"main","created_at":"2026-01-10T08:00:00Z"}]' >"$FAKE/find.json"
check "gitlab: list with one" "https://gl/mr/1" "$(cd "$R" && "$ch" list main)"
printf '%s' '[{"web_url":"https://gl/mr/3","target_branch":"main","created_at":"2026-01-12T08:00:00Z","draft":true},
  {"web_url":"https://gl/mr/9","target_branch":"other","created_at":"2026-01-09T08:00:00Z"},
  {"web_url":"https://gl/mr/1","target_branch":"main","created_at":"2026-01-10T08:00:00Z"},
  {"web_url":"https://gl/mr/2","target_branch":"main","created_at":"2026-01-11T08:00:00Z"}]' >"$FAKE/find.json"
out="$(cd "$R" && "$ch" list main)"
check "gitlab: list oldest first, the draft in, the other base out" $'https://gl/mr/1\nhttps://gl/mr/2\nhttps://gl/mr/3' "$out"
contains "gitlab: list asks for open requests into the base" "state=opened" "$(tr '\037' '\n' <"$FAKE/calls")"
(cd "$R" && "$ch" list >/dev/null 2>&1); check "gitlab: list without a base" "$EXIT_USAGE" "$?"

# label CR add|remove NAME: GitLab creates a label on use and takes a repeat quietly.
reset; mr mergeable >"$FAKE/mr-1.json"; printf '{"web_url":"%s"}' "$MR_URL" >"$FAKE/put.json"
out="$(cd "$R" && "$ch" label "$IID" add auto)"; check "gitlab: label add" 0 "$?"; check "gitlab: label add line" "labelled auto" "$out"
contains "gitlab: label add sends add_labels" "add_labels=auto" "$(tr '\037' '\n' <"$FAKE/calls")"
out="$(cd "$R" && "$ch" label "$IID" add auto)"; check "gitlab: label add again" 0 "$?"; check "gitlab: label add again line" "labelled auto" "$out"
out="$(cd "$R" && "$ch" label "$IID" remove auto)"; check "gitlab: label remove" 0 "$?"; check "gitlab: label remove line" "unlabelled auto" "$out"
contains "gitlab: label remove sends remove_labels" "remove_labels=auto" "$(tr '\037' '\n' <"$FAKE/calls")"
(cd "$R" && "$ch" label "$IID" toggle auto >/dev/null 2>&1); check "gitlab: label with a bad verb" "$EXIT_USAGE" "$?"
(cd "$R" && "$ch" label "$IID" add >/dev/null 2>&1); check "gitlab: label without a name" "$EXIT_USAGE" "$?"

# cr-watch over GitLab: ready, an unresolved thread, an approval missing.
watch() { (cd "$R" && timeout "$RUN_LIMIT" "$src/kit/bin/host/cr-watch" "$IID" --interval 0 --since "$T_1000" 2>/dev/null); }
reset; mr mergeable >"$FAKE/mr-1.json"; printf '[%s]' "$(job "$JOB_TEST" test success false)" >"$FAKE/jobs.json"
out="$(watch)"; check "gitlab watch: ready" 0 "$?"; contains "gitlab watch: ready line" "ready on abcdef1: 1 pass; merge state clean" "$out"
reset; mr mergeable >"$FAKE/mr-1.json"; printf '[%s]' "$(job "$JOB_TEST" test failed false)" >"$FAKE/jobs.json"
out="$(watch)"; check "gitlab watch: failed job" "$EXIT_ACT" "$?"; contains "gitlab watch: job id" "check failed: test https://ci/test (check $JOB_TEST)" "$out"
reset; mr discussions_not_resolved >"$FAKE/mr-1.json"; printf '[%s]' "$(job "$JOB_TEST" test success false)" >"$FAKE/jobs.json"
printf '[{"id":"d9","individual_note":false,"notes":[{"id":%s,"system":false,"resolvable":true,"resolved":false,"author":{"username":"me"},"body":"q","created_at":"2026-01-10T09:00:00Z","updated_at":"2026-01-10T09:00:00Z"}]}]' "$NOTE_OPEN" >"$FAKE/discussions.json"
out="$(watch)"; check "gitlab watch: unresolved" "$EXIT_ACT" "$?"; contains "gitlab watch: thread id" "(thread d9)" "$out"
reset; mr not_approved >"$FAKE/mr-1.json"; printf '[%s]' "$(job "$JOB_TEST" test success false)" >"$FAKE/jobs.json"
(watch >/dev/null); check "gitlab watch: approval missing" "$EXIT_APPROVAL" "$?"

# Merge: the trailer text is the last paragraph of the merge commit's message.
reset; mr mergeable >"$FAKE/mr-1.json"; mr mergeable '{"state":"merged","merge_commit_sha":"m1"}' >"$FAKE/merge.json"
out="$(cd "$R" && "$ch_gitlab" merge "$IID" --method merge --message "$REFS" --expected-head "$HEAD")"; check "gitlab: merge" 0 "$?"
contains "gitlab: merged line" "merged m1" "$out"
msg="$(tr '\037' '\n' <"$FAKE/calls" | awk '/^merge_commit_message=/{p=1} p' | sed 's/^merge_commit_message=//')"
contains "gitlab: merge message names the request" "See merge request $MR_REF" "$msg"
[ "$(printf '%s\n' "$msg" | grep -v '^$' | tail -1)" = "$REFS" ] || { echo "  gitlab: the trailer is not the message's last line: $msg"; fails=$((fails+1)); }
contains "gitlab: approval reaches the host merge condition" "sha=$HEAD" "$(tr '\037' '\n' <"$FAKE/calls")"
reset; mr mergeable >"$FAKE/mr-1.json"; mr mergeable '{"state":"merged","merge_commit_sha":"m1"}' >"$FAKE/merge.json"
(cd "$R" && "$ch_gitlab" merge "$IID" --method merge --expected-head "${HEAD/a/b}" >/dev/null 2>&1)
check "gitlab: cannot replace approved head with current head" "$EXIT_ACT" "$?"
if [ -f "$FAKE/calls" ]; then
  lacks "gitlab: no merge of stale approval" "PUT projects/g%2Fp/merge_requests/$IID/merge" "$(tr '\037' ' ' <"$FAKE/calls")"
fi
# A squash with a message: the commit's message is the request's title, a blank line, the text.
reset; mr mergeable >"$FAKE/mr-1.json"; mr mergeable '{"state":"merged","squash_commit_sha":"s1"}' >"$FAKE/merge.json"
out="$(cd "$R" && "$ch_gitlab" merge "$IID" --method squash --message "$SQUASH_BODY" --expected-head "$HEAD")"; check "gitlab: squash merge" 0 "$?"
contains "gitlab: squash merged line" "merged s1" "$out"
msg="$(tr '\037' '\n' <"$FAKE/calls" | awk '/^squash_commit_message=/{p=1} p' | sed 's/^squash_commit_message=//')"
[ "$(printf '%s\n' "$msg" | sed -n 1p)" = "$MR_TITLE" ] || { echo "  gitlab: squash subject is not the request's title: $msg"; fails=$((fails+1)); }
[ -z "$(printf '%s\n' "$msg" | sed -n 2p)" ] || { echo "  gitlab: squash has no blank line after the subject: $msg"; fails=$((fails+1)); }
contains "gitlab: squash body" "$SQUASH_BODY" "$msg"
contains "gitlab: squash flag" "squash=true" "$(tr '\037' '\n' <"$FAKE/calls")"
reset; mr mergeable >"$FAKE/mr-1.json"; mr mergeable >"$FAKE/merge.json"
(cd "$R" && "$ch_gitlab" merge "$IID" --method merge --expected-head "$HEAD" >/dev/null 2>&1); check "gitlab: neither merged nor queued" "$EXIT_ACT" "$?"
(cd "$R" && "$ch_gitlab" merge "$IID" --method fast --expected-head "$HEAD" >/dev/null 2>&1); check "gitlab: bad method" "$EXIT_USAGE" "$?"
# The approval is part of the call: no SHA, a short SHA or two SHAs is a usage error, and nothing reaches GitLab.
reset; mr mergeable >"$FAKE/mr-1.json"; mr mergeable '{"state":"merged","merge_commit_sha":"m1"}' >"$FAKE/merge.json"
(cd "$R" && "$ch_gitlab" merge "$IID" --method merge >/dev/null 2>&1); check "gitlab: merge without --expected-head" "$EXIT_USAGE" "$?"
(cd "$R" && "$ch_gitlab" merge "$IID" --method merge --expected-head "${HEAD:0:SHORT_SHA_LEN}" >/dev/null 2>&1); check "gitlab: merge with a short --expected-head" "$EXIT_USAGE" "$?"
(cd "$R" && "$ch_gitlab" merge "$IID" --method merge --expected-head "$HEAD" --expected-head "$HEAD" >/dev/null 2>&1); check "gitlab: merge with two --expected-head" "$EXIT_USAGE" "$?"
lacks "gitlab: an unapproved merge never reaches GitLab" "PUT projects/g%2Fp/merge_requests/$IID/merge" "$(tr '\037' ' ' <"$FAKE/calls")"

# Items, reply.
reset; printf '{"title":"Bug","description":"It breaks","web_url":"https://i","state":"opened"}' >"$FAKE/issue.json"
contains "gitlab: item" 'Bug|It breaks|https://i|open' "$(cd "$R" && "$ch" item "$ITEM" | jq -r '"\(.title)|\(.body)|\(.url)|\(.state)"')"
# gl_item AUTHOR [EXTRA]: what `item` says about who wrote it, as "author written_by"; the signed-in account is "me"
gl_item() {
  jq -n --arg a "$1" --arg t "$T_1000" --argjson extra "${2:-$NO_EXTRA}" '{title: "Bug", description: "It breaks", web_url: "https://i", state: "opened",
    author: (if $a == "" then null else {username: $a} end), created_at: $t, updated_at: $t} + $extra' >"$FAKE/issue.json"
  (cd "$R" && "$ch" item "$ITEM" | jq -r '"\(.author) \(.written_by)"')
}
out="$(gl_item alice)"; contains "gitlab item: another's author" "alice " "$out"; contains "gitlab item: another's is not the owner's" " other" "$out"
case "$(gl_item me)" in "me owner"|"me unknown") ;; *) echo "  gitlab item: my own untouched issue: $(gl_item me)"; fails=$((fails+1)) ;; esac
check "gitlab item: edited by someone else" "me unknown" "$(gl_item me '{"updated_at":"2026-01-11T10:00:00Z","last_edited_at":"2026-01-11T10:00:00Z","last_edited_by":{"username":"bob"}}')"
check "gitlab item: maybe edited, by nobody the API names" "me unknown" "$(gl_item me '{"updated_at":"2026-01-11T10:00:00Z"}')"
case "$(gl_item '')" in " unknown"|" other") ;; *) echo "  gitlab item: no author is not the owner's: '$(gl_item '')'"; fails=$((fails+1)) ;; esac
# The snapshot says who wrote each note; `who` stays.
reset; mr mergeable >"$FAKE/mr-1.json"
printf '[{"id":"d1","individual_note":true,"notes":[{"id":%s,"system":false,"resolvable":false,"author":{"username":"alice"},"body":"a","created_at":"%s","updated_at":"%s"}]},
  {"id":"d2","individual_note":true,"notes":[{"id":%s,"system":false,"resolvable":false,"author":{"username":"me"},"body":"b","created_at":"%s","updated_at":"%s"}]}]' \
  "$NOTE_ID" "$T_1000" "$T_1000" "$NOTE_OPEN" "$T_1000" "$T_1000" >"$FAKE/discussions.json"
s="$(snap)"
check "gitlab talk: another's note" other "$(q '.talk[] | select(.who == "alice") | .written_by')"
case "$(q '.talk[] | select(.who == "me") | .written_by')" in owner|unknown) ;; *) echo "  gitlab talk: my own note has no written_by"; fails=$((fails+1)) ;; esac
reset; mr mergeable >"$FAKE/mr-1.json"; printf '{"id":%s}' "$NOTE_REPLY" >"$FAKE/note.json"
contains "gitlab: reply link" "merge_requests/$IID#note_$NOTE_REPLY" "$(cd "$R" && printf 'ok' | "$ch" reply "$IID" d1)"
contains "gitlab: reply in the thread" "discussions/d1/notes" "$(cat "$FAKE/calls")"

# --- the GitHub driver's other commands, through a fake gh that applies --jq as gh does ------------------------------------
cat >"$bindir/gh" <<'EOF'
#!/usr/bin/env bash
d="$FAKE"
{ printf '%s\037' "$@"; printf '\n'; } >>"$d/calls"
# For the real gh check: one call per line, without -R and its value, whose place in gh's help that check cannot read.
prev=""; for a in "$@"; do [ "$a" = -R ] || [ "$prev" = -R ] || printf '%s\037' "${a//$'\n'/ }"; prev="$a"; done >>"$FAKE_GH_ALL"; echo >>"$FAKE_GH_ALL"
filter=""; prev=""; base=""
for a in "$@"; do [ "$prev" = --jq ] && filter="$a"; [ "$prev" = --base ] && base="$a"; prev="$a"; done
case "$1 $2" in
  "pr merge")
    if [ -n "${FAKE_EXPECTED_HEAD:-}" ]; then
      prev=""
      for a in "$@"; do
        if [ "$prev" = --match-head-commit ] && [ "$a" = "$FAKE_EXPECTED_HEAD" ]; then exit 0; fi
        prev="$a"
      done
      exit 1
    fi
    exit 0 ;;
  "pr view") jq -r "${filter:-.}" "$d/view.json" ;;
  "pr list") jq -c --arg b "$base" 'if $b == "" then . else map(select(.baseRefName == $b)) end' "$d/list.json" | jq -r "${filter:-.}" ;;
  "label list") jq -r "${filter:-.}" "$d/labels.json" ;;
  "label create") exit 0 ;;
  "issue view") jq -r "${filter:-.}" "$d/issue.json" ;;
  "api user") jq -nc '{login: "me"}' | jq -r "${filter:-.}" ;;
  "pr create") echo "https://github.com/o/r/pull/9" ;;
  "pr edit") exit 0 ;;
  "api graphql") jq -r "${filter:-.}" "$d/graphql.json" ;;
  "api --hostname") if [[ "$*" == *mutation* ]]; then echo '{"data":{}}'
    elif [[ " $* " == *" user "* ]]; then jq -nc '{login: "me"}' | jq -r "${filter:-.}"
    else jq -r "${filter:-.}" "$d/graphql.json"; fi ;;
  *) echo "fake gh: unexpected $*" >&2; exit 1 ;;
esac
EOF
chmod +x "$bindir/gh"
export FAKE_GH_ALL="$tmp/gh-all"; : >"$FAKE_GH_ALL"   # every call, for the check against the real gh at the end
# landing [JQ-EDIT]: what GitHub's API says about where a request stands. `gh pr view --json` does not know the merge queue.
landing() {
  jq -n '{data: {repository: {pullRequest: {id: "PR_1", state: "OPEN", mergeCommit: null, isInMergeQueue: false, autoMergeRequest: null}}}}' \
    | jq ".data.repository.pullRequest |= (${1:-.})" >"$FAKE/graphql.json"
}
ghbare="$tmp/gh-origin.git"; git init -q --bare -b main "$ghbare"
newrepo gh git@github.com:o/r.git; git -C "$R" config remote.origin.pushurl "$ghbare"
git -C "$R" commit -q --allow-empty -m base; git -C "$R" switch -q -c fast/y; git -C "$R" commit -q --allow-empty -m change
reset
landing '.state = "MERGED" | .mergeCommit = {oid: "m2"}'
out="$(cd "$R" && FAKE_EXPECTED_HEAD="$HEAD" "$ch_github" merge "$PR" --method merge --message "$REFS" --expected-head "$HEAD")"; check "github: merge" 0 "$?"
contains "github: merged line" "merged m2" "$out"
sep=$'\037'
contains "github: merge commit body" "--body${sep}$REFS" "$(cat "$FAKE/calls")"
contains "github: approval reaches the host merge condition" "--match-head-commit${sep}$HEAD" "$(cat "$FAKE/calls")"
(cd "$R" && FAKE_EXPECTED_HEAD="${HEAD/a/b}" "$ch_github" merge "$PR" --method merge --expected-head "$HEAD" >/dev/null 2>&1)
check "github: host refuses an approval when the head moves" "$EXIT_ACT" "$?"
# A squash with a message passes the request's title as the subject and the text as the body.
printf '{"title":"%s"}' "$MR_TITLE" >"$FAKE/view.json"; landing '.state = "MERGED" | .mergeCommit = {oid: "m3"}'
: >"$FAKE/calls"
out="$(cd "$R" && "$ch_github" merge "$PR" --method squash --message "$SQUASH_BODY" --expected-head "$HEAD")"; check "github: squash merge" 0 "$?"
contains "github: squash merged line" "merged m3" "$out"
contains "github: squash subject and body" "pr${sep}merge${sep}$PR${sep}-R${sep}github.com/o/r${sep}--squash${sep}--subject${sep}$MR_TITLE${sep}--body${sep}$SQUASH_BODY" "$(cat "$FAKE/calls")"
: >"$FAKE/calls"
(cd "$R" && "$ch_github" merge "$PR" --method squash --expected-head "$HEAD" >/dev/null 2>&1); check "github: squash without a message" 0 "$?"
lacks "github: squash without a message passes no subject" "--subject" "$(cat "$FAKE/calls")"
for waits in '.isInMergeQueue = true' '.autoMergeRequest = {enabledAt: "2026-01-01T00:00:00Z"}'; do
  landing "$waits"
  check "github: queued, $waits" queued "$(cd "$R" && "$ch_github" merge "$PR" --method squash --expected-head "$HEAD" 2>&1)"
done
landing; (cd "$R" && "$ch_github" merge "$PR" --method squash --expected-head "$HEAD" >/dev/null 2>&1); check "github: neither merged nor queued" "$EXIT_ACT" "$?"
# hold: takes a request out of the queue, turns off a merge that waits for its checks, or finds nothing to do.
hold() { : >"$FAKE/calls"; check "github: hold, $1" "$2" "$(cd "$R" && "$ch_github" hold "$PR" 2>&1)"; }
hold "nothing waits" "nothing to hold"
lacks "github: hold, nothing waits: changes nothing" mutation "$(cat "$FAKE/calls")"
landing '.isInMergeQueue = true'; hold "in the queue" held
contains "github: hold, in the queue: leaves it" "dequeuePullRequest" "$(cat "$FAKE/calls")"
contains "github: hold, in the queue: names the request" "id=PR_1" "$(cat "$FAKE/calls")"
landing '.autoMergeRequest = {enabledAt: "2026-01-01T00:00:00Z"}'; hold "waits for its checks" held
contains "github: hold, waits for its checks: turns it off" "--disable-auto" "$(cat "$FAKE/calls")"
# The approval is part of the call: no SHA, a short SHA or two SHAs is a usage error, and gh is never called.
: >"$FAKE/calls"
(cd "$R" && "$ch_github" merge "$PR" --method squash >/dev/null 2>&1); check "github: merge without --expected-head" "$EXIT_USAGE" "$?"
(cd "$R" && "$ch_github" merge "$PR" --method squash --expected-head "${HEAD:0:SHORT_SHA_LEN}" >/dev/null 2>&1); check "github: merge with a short --expected-head" "$EXIT_USAGE" "$?"
(cd "$R" && "$ch_github" merge "$PR" --method squash --expected-head "$HEAD" --expected-head "$HEAD" >/dev/null 2>&1); check "github: merge with two --expected-head" "$EXIT_USAGE" "$?"
lacks "github: an unapproved merge never reaches gh" "pr${sep}merge" "$(cat "$FAKE/calls")"
printf '{"data":{"viewer":{"login":"me"},"repository":{"defaultBranchRef":{"name":"main"},"mergeCommitAllowed":true,"squashMergeAllowed":false,"rebaseMergeAllowed":true}}}' >"$FAKE/graphql.json"
contains "github: info" '"merge_methods":["merge","rebase"],"closes":"Fixes #<N>"' "$(cd "$R" && "$ch" info)"
# The snapshot's labels and created time.
printf '%s' '{"data":{"viewer":{"login":"me"},"repository":{"pullRequest":{"url":"https://github.com/o/r/pull/5","state":"OPEN","title":"t","body":"",
  "isDraft":false,"baseRefName":"main","headRefName":"fast/y","mergeStateStatus":"CLEAN","reviewDecision":null,"headRefOid":"abcdef1234567890abcdef1234567890abcdef12",
  "isInMergeQueue":false,"autoMergeRequest":null,"mergeCommit":null,"createdAt":"2026-01-10T08:00:00Z","labels":{"nodes":[{"name":"bug"},{"name":"ready"}]},
  "commits":{"nodes":[]},"comments":{"nodes":[]},"reviews":{"nodes":[]},"reviewThreads":{"nodes":[]}}}}}' >"$FAKE/graphql.json"
s="$(cd "$R" && "$ch" snapshot "$PR")"; check "github: snapshot" 0 "$?"
check "github: labels" '["bug","ready"]' "$(jq -c .labels <<<"$s")"
check "github: created" "2026-01-10T08:00:00Z" "$(jq -r .created <<<"$s")"
jq '.data.repository.pullRequest.labels.nodes = []' "$FAKE/graphql.json" >"$FAKE/g2.json"; mv "$FAKE/g2.json" "$FAKE/graphql.json"
s="$(cd "$R" && "$ch" snapshot "$PR")"; check "github: no labels is an empty array" '[]' "$(jq -c .labels <<<"$s")"

# Who wrote the current text: the owner only when the author is the signed-in account and nobody else edited it.
# gh_item AUTHOR EDITOR: what `item` says, as "author written_by"; an empty login is a deleted account or no edit
gh_item() {
  jq -n --arg a "$1" --arg e "$2" 'def who($l): if $l == "" then null else {login: $l} end;
    {title: "Bug", body: "It breaks", url: "https://i", state: "OPEN", author: who($a), editor: who($e)}' >"$FAKE/issue.json"
  jq -n --slurpfile i "$FAKE/issue.json" '{data: {viewer: {login: "me"}, repository: {issue: $i[0]}}}' >"$FAKE/graphql.json"
  (cd "$R" && "$ch" item "$ITEM" | jq -r '"\(.author) \(.written_by)"')
}
check "github item: mine, never edited" "me owner" "$(gh_item me '')"
check "github item: mine, edited by me" "me owner" "$(gh_item me me)"
check "github item: mine, edited by someone else" "me unknown" "$(gh_item me bob)"
check "github item: another's" "alice other" "$(gh_item alice '')"
case "$(gh_item alice me)" in "alice other"|"alice unknown") ;; *) echo "  github item: another's, edited by me, is not mine"; fails=$((fails+1)) ;; esac
case "$(gh_item '' '')" in " unknown"|" other") ;; *) echo "  github item: a deleted author is not the owner: '$(gh_item '' '')'"; fails=$((fails+1)) ;; esac
check "github item: the other fields stay" "Bug|It breaks|https://i|open" "$(cd "$R" && "$ch" item "$ITEM" | jq -r '"\(.title)|\(.body)|\(.url)|\(.state)"')"
# The snapshot's talk: comments, reviews and thread comments each say who wrote the current text.
jq -n --arg t "$T_1000" 'def who($l): if $l == "" then null else {login: $l, __typename: "User"} end;
  def c($a; $e; $n): {author: who($a), editor: who($e), publishedAt: $t, submittedAt: $t, lastEditedAt: null, url: $n, body: "words", state: "COMMENTED", commit: {oid: "x"}};
  {data: {viewer: {login: "me"}, repository: {pullRequest: {url: "https://github.com/o/r/pull/5", state: "OPEN", title: "t", body: "",
    isDraft: false, baseRefName: "main", headRefName: "fast/y", mergeStateStatus: "CLEAN", reviewDecision: null, headRefOid: "abcdef1234567890abcdef1234567890abcdef12",
    isInMergeQueue: false, autoMergeRequest: null, mergeCommit: null, createdAt: $t, labels: {nodes: []}, commits: {nodes: []},
    comments: {nodes: [c("me"; ""; "c-own"), c("me"; "me"; "c-own-edited"), c("me"; "bob"; "c-touched"), c("alice"; ""; "c-other"), c(""; ""; "c-ghost")]},
    reviews: {nodes: [c("me"; ""; "r-own"), c("me"; "bob"; "r-touched"), c("alice"; ""; "r-other")]},
    reviewThreads: {nodes: [{id: "T", isResolved: false, path: "a", comments: {nodes: [c("me"; ""; "t-own"), c("me"; "bob"; "t-touched"), c("alice"; ""; "t-other")]}}]}}}}}' >"$FAKE/graphql.json"
s="$(cd "$R" && "$ch" snapshot "$PR")"; check "github: talk snapshot" 0 "$?"
wb() { jq -r --arg u "$1" '.talk[] | select(.url == $u) | "\(.who) \(.written_by)"' <<<"$s"; }
for url in c-own c-own-edited r-own t-own; do check "github talk $url" "me owner" "$(wb "$url")"; done
for url in c-touched r-touched t-touched; do check "github talk $url" "me unknown" "$(wb "$url")"; done
for url in c-other r-other t-other; do check "github talk $url" "alice other" "$(wb "$url")"; done
case "$(wb c-ghost)" in "ghost unknown"|"ghost other") ;; *) echo "  github talk: a deleted author is not the owner: $(wb c-ghost)"; fails=$((fails+1)) ;; esac

# list BASE: the open requests into BASE, oldest first, drafts included, another base left out.
printf '[]' >"$FAKE/list.json"
out="$(cd "$R" && "$ch" list main)"; check "github: list with none" 0 "$?"; check "github: list with none prints nothing" "" "$out"
printf '[{"url":"https://github.com/o/r/pull/1","baseRefName":"main","createdAt":"2026-01-10T08:00:00Z"}]' >"$FAKE/list.json"
check "github: list with one" "https://github.com/o/r/pull/1" "$(cd "$R" && "$ch" list main)"
printf '%s' '[{"url":"https://github.com/o/r/pull/3","baseRefName":"main","createdAt":"2026-01-12T08:00:00Z","isDraft":true},
  {"url":"https://github.com/o/r/pull/9","baseRefName":"other","createdAt":"2026-01-09T08:00:00Z"},
  {"url":"https://github.com/o/r/pull/1","baseRefName":"main","createdAt":"2026-01-10T08:00:00Z"},
  {"url":"https://github.com/o/r/pull/2","baseRefName":"main","createdAt":"2026-01-11T08:00:00Z"}]' >"$FAKE/list.json"
: >"$FAKE/calls"
out="$(cd "$R" && "$ch" list main)"
check "github: list oldest first, the draft in, the other base out" $'https://github.com/o/r/pull/1\nhttps://github.com/o/r/pull/2\nhttps://github.com/o/r/pull/3' "$out"
contains "github: list names the base" "--base${sep}main" "$(cat "$FAKE/calls")"
contains "github: list asks for open requests" "--state${sep}open" "$(cat "$FAKE/calls")"
(cd "$R" && "$ch" list >/dev/null 2>&1); check "github: list without a base" "$EXIT_USAGE" "$?"

# label CR add|remove NAME: creates a label the repository lacks, and takes a repeat quietly.
printf '{"labels":[{"name":"bug"}]}' >"$FAKE/view.json"; printf '[{"name":"bug"},{"name":"auto"}]' >"$FAKE/labels.json"
: >"$FAKE/calls"
out="$(cd "$R" && "$ch" label "$PR" add auto)"; check "github: label add" 0 "$?"; check "github: label add line" "labelled auto" "$out"
contains "github: label add edits the request" "pr${sep}edit${sep}$PR${sep}-R${sep}github.com/o/r${sep}--add-label${sep}auto" "$(cat "$FAKE/calls")"
lacks "github: a label the repository has is not created" "label${sep}create" "$(cat "$FAKE/calls")"
printf '[{"name":"bug"}]' >"$FAKE/labels.json"; : >"$FAKE/calls"
out="$(cd "$R" && "$ch" label "$PR" add auto)"; check "github: label add a new label" 0 "$?"; check "github: label add a new label line" "labelled auto" "$out"
contains "github: the missing label is created first" "label${sep}create${sep}auto" "$(cat "$FAKE/calls")"
printf '{"labels":[{"name":"auto"}]}' >"$FAKE/view.json"; : >"$FAKE/calls"
out="$(cd "$R" && "$ch" label "$PR" add auto)"; check "github: label add again" 0 "$?"; check "github: label add again line" "labelled auto" "$out"
lacks "github: a label already on the request is not edited" "pr${sep}edit" "$(cat "$FAKE/calls")"
out="$(cd "$R" && "$ch" label "$PR" remove auto)"; check "github: label remove" 0 "$?"; check "github: label remove line" "unlabelled auto" "$out"
contains "github: label remove edits the request" "--remove-label${sep}auto" "$(cat "$FAKE/calls")"
printf '{"labels":[]}' >"$FAKE/view.json"; : >"$FAKE/calls"
out="$(cd "$R" && "$ch" label "$PR" remove auto)"; check "github: label remove one it lacks" 0 "$?"; check "github: label remove one it lacks line" "unlabelled auto" "$out"
lacks "github: a label the request lacks is not edited" "pr${sep}edit" "$(cat "$FAKE/calls")"
(cd "$R" && "$ch" label "$PR" toggle auto >/dev/null 2>&1); check "github: label with a bad verb" "$EXIT_USAGE" "$?"
(cd "$R" && "$ch" label "$PR" add >/dev/null 2>&1); check "github: label without a name" "$EXIT_USAGE" "$?"

# open: no request open and no text refuses before any push; with text, it pushes and opens one.
printf '[]' >"$FAKE/list.json"
(cd "$R" && printf '' | "$ch" open main >/dev/null 2>&1); check "github: open without text" "$EXIT_USAGE" "$?"
if git -C "$ghbare" rev-parse -q --verify fast/y >/dev/null; then echo "  github: open without text pushed"; fails=$((fails+1)); fi
out="$(cd "$R" && printf 'Add y\nWhy and how\n' | "$ch" open main 2>/dev/null)"; check "github: open" 0 "$?"
contains "github: open link" $'text: written\nhttps://github.com/o/r/pull/9' "$out"
git -C "$ghbare" rev-parse -q --verify fast/y >/dev/null || { echo "  github: open did not push"; fails=$((fails+1)); }
check "github: open records the request it made" https://github.com/o/r/pull/9 "$(jq -r .cr "$R/.git/agent-kit/requests/fast/y.json" 2>/dev/null)"
(cd "$R" && git switch -q main && printf 'x\ny\n' | "$ch" open main >/dev/null 2>&1); check "github: open from the base" "$EXIT_USAGE" "$?"

# --- open records the request it made, and only that one ----------------------------------------------------------------------
# The record is what lets the timer merge it (kit/bin/landing/auto-land). A request that was open before is not this clone's.
newrepo rec; git -C "$R" commit -q --allow-empty -m base; git -C "$R" switch -q -c feat/3-rec
mkdir -p "$R/scripts"
cat >"$R/scripts/drv.sh" <<'EOF'
dir="$(git rev-parse --path-format=absolute --git-common-dir)"
case "$1" in
  find) [ ! -e "$dir/find-fails" ] || exit 1; cat "$dir/found" 2>/dev/null; exit 0 ;;
  open) cat >"$dir/stdin"; [ ! -e "$dir/open-fails" ] || exit 1; printf 'text: written\nhttps://gitlab.example.com/g/p/-/merge_requests/4\n' ;;
esac
EOF
printf '{"code_host": {"driver": "sh scripts/drv.sh"}}\n' >"$R/agent-kit.json"
recfile="$R/.git/agent-kit/requests/feat/3-rec.json"
open_it() { OUT="$(cd "$R" && printf 'T\nD\n' | "$ch" open main 2>&1)"; RC=$?; }
open_it; check "record: open" 0 "$RC"
check "record: the driver's output is passed through" $'text: written\nhttps://gitlab.example.com/g/p/-/merge_requests/4' "$OUT"
check "record: the driver still gets stdin" $'T\nD' "$(cat "$R/.git/stdin")"
check "record: the link" https://gitlab.example.com/g/p/-/merge_requests/4 "$(jq -r .cr "$recfile" 2>/dev/null)"
check "record: made another way" other "$(jq -r .origin "$recfile" 2>/dev/null)"
rm -f "$recfile"; echo https://gitlab.example.com/g/p/-/merge_requests/4 >"$R/.git/found"
open_it; check "record: open over an open request" 0 "$RC"
[ ! -e "$recfile" ] || { echo "  record: a request that was open before is claimed"; fails=$((fails+1)); }
rm -f "$R/.git/found"; : >"$R/.git/find-fails"; open_it; check "record: find fails" 0 "$RC"
[ ! -e "$recfile" ] || { echo "  record: claimed although nobody knows whether it was open"; fails=$((fails+1)); }
# Our own request that goes unrecorded is said on stderr, in one line; a request the record already owns is not.
CR4=https://gitlab.example.com/g/p/-/merge_requests/4
CR9=https://gitlab.example.com/g/p/-/merge_requests/9
open_err() { ERR="$(cd "$R" && printf 'T\nD\n' | "$ch" open main 2>&1 >/dev/null)"; RC=$?; }
said_once() {   # said_once LABEL WHY
  check "$1: exit" 0 "$RC"; contains "$1: says why" "$2" "$ERR"; contains "$1: says what follows" "leaves it alone" "$ERR"
  check "$1: one line" 1 "$(printf '%s\n' "$ERR" | wc -l | tr -d ' ')"
}
open_err; said_once "record: find fails" "find failed"
: >"$R/.git/find-fails"; (cd "$R" && "$src/kit/bin/host/cr-record" add --branch feat/3-rec --origin other --cr "$CR4" >/dev/null)
open_err; check "record: find fails, already recorded: silent" "" "$ERR"
rm -f "$recfile" "$R/.git/find-fails"
open_err; check "record: a recorded request: silent" "" "$ERR"
(cd "$R" && "$src/kit/bin/host/cr-record" add --branch feat/3-rec --origin workflow --cr "$CR9" >/dev/null)
open_err; said_once "record: an older workflow record" "another request"
check "record: the workflow record stays" "$CR9" "$(jq -r .cr "$recfile")"
(cd "$R" && "$src/kit/bin/host/cr-record" add --branch feat/3-rec --origin workflow --cr "$CR4" >/dev/null)
open_err; check "record: a workflow record of this request: silent" "" "$ERR"
rm -f "$recfile"; : >"$R/.git/open-fails"; open_it; check "record: a failed open keeps its exit code" 1 "$RC"
[ ! -e "$recfile" ] || { echo "  record: a failed open wrote a record"; fails=$((fails+1)); }

# --- merge: the front door asks for the proof record, runs the gate on the change request's head, and strips the flag ----------
# A project's own driver (so no host is faked): snapshot prints the head of the checkout, merge prints a merged line, and every call is logged.
newrepo proofmerge; PM="$R"; git -C "$PM" commit -q --allow-empty -m base; git -C "$PM" switch -q -c fast/p
git -C "$PM" commit -q --allow-empty -m change
mkdir -p "$PM/scripts"
cat >"$PM/scripts/drv.sh" <<EOF
#!/bin/sh
echo "\$*" >>"$tmp/driver.log"
case "\$1" in
  snapshot) printf '{"head":"%s","base":"main","branch":"fast/p"}\\n' "\$(git rev-parse HEAD)" ;;
  merge) echo "merged m9" ;;
esac
EOF
printf '{"code_host": {"driver": "sh scripts/drv.sh"}}\n' >"$PM/agent-kit.json"
git -C "$PM" add -A; git -C "$PM" commit -q -m "driver"
PF="$tmp/proof"; mkdir -p "$PF"
write_proof() {   # write_proof ROW [VERDICT]: item.md with one late line and playtest.md with that row, Head: the checkout's head
  printf 'Title: t\n\n## Done when\n1. The line.\n   Proof: late | desktop only | the entry shows\n## Must not break\nnone (nothing nearby)\n' >"$PF/item.md"
  mkdir -p "$PF/proof"; echo "check: green" >"$PF/proof/check.txt"   # a project with no check key proves its check with a row
  printf '# Playtest\n\n## Proof\n- %s\n- check | pass | run | %s | proof/check.txt | green\nOpen findings: none\n\nHead: %s\nVerdict: %s\n' "$1" "$(git -C "$PM" rev-parse HEAD)" "$(git -C "$PM" rev-parse HEAD)" "${2:-ready (fast track: https://example.com/pr/1)}" >"$PF/playtest.md"
}
: >"$tmp/driver.log"
write_proof "1 | late | release | the release tester"
(cd "$PM" && "$ch" merge "$PR" --method merge >/dev/null 2>&1); check "merge: no --record is refused" "$EXIT_USAGE" "$?"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge 2>&1)"; contains "merge: no --record says what to pass" "--record" "$out"
lacks "merge: no --record never reaches the driver" "merge $PR" "$(cat "$tmp/driver.log")"
write_proof "1 | fail | the entry is missing"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge --record "$PF/playtest.md" 2>&1)"; check "merge: a failed row is refused" "$EXIT_ACT" "$?"
contains "merge: a failed row names the line" "1 failed" "$out"
lacks "merge: a failed row never reaches the driver" "merge $PR" "$(cat "$tmp/driver.log")"
write_proof "1 | late | release | the release tester"
git -C "$PM" commit -q --allow-empty -m "own work after the proof"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge --record "$PF/playtest.md" 2>&1)"; check "merge: the head moved after the record" "$EXIT_ACT" "$?"
lacks "merge: a moved head never reaches the driver" "merge $PR" "$(cat "$tmp/driver.log")"
write_proof "1 | late | release | the release tester"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge --message "$REFS" --record "$PF/playtest.md" 2>&1)"; check "merge: a good record merges" 0 "$?"
contains "merge: the driver's merged line" "merged m9" "$out"
contains "merge: the driver got the merge with its other arguments" "merge $PR --method merge --message $REFS" "$(cat "$tmp/driver.log")"
contains "merge: the driver gets the proof's immutable head" "--expected-head $(git -C "$PM" rev-parse HEAD)" "$(cat "$tmp/driver.log")"
lacks "merge: the driver never sees --record" "--record" "$(cat "$tmp/driver.log")"
# A caller's own --expected-head must be the head the proof was checked on: a stale one is refused before the driver merges.
PM_HEAD="$(git -C "$PM" rev-parse HEAD)"; STALE_HEAD="${PM_HEAD/#?/f}"; [ "$STALE_HEAD" != "$PM_HEAD" ] || STALE_HEAD="${PM_HEAD/#?/e}"
: >"$tmp/driver.log"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge --expected-head "$STALE_HEAD" --record "$PF/playtest.md" 2>&1)"; rc=$?
check "merge: a stale --expected-head is refused" "$EXIT_ACT" "$rc"
contains "merge: the stale refusal says the head changed" "the reviewed head changed" "$out"
for part in "${STALE_HEAD:0:SHORT_SHA_LEN}" "${PM_HEAD:0:SHORT_SHA_LEN}" 'reviewed set' '"merge"'; do
  contains "merge: the stale refusal says $part" "$part" "$out"
done
lacks "merge: a stale --expected-head never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
: >"$tmp/driver.log"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge --expected-head "$PM_HEAD" --record "$PF/playtest.md" 2>&1)"; check "merge: the current --expected-head merges" 0 "$?"
check "merge: the current --expected-head reaches the driver once" 1 "$(grep -o -- '--expected-head' "$tmp/driver.log" | wc -l | tr -d ' ')"
(cd "$PM" && "$ch" merge "$PR" --method merge --expected-head "${PM_HEAD:0:SHORT_SHA_LEN}" --record "$PF/playtest.md" >/dev/null 2>&1); check "merge: a short --expected-head is refused" "$EXIT_USAGE" "$?"
# An empty --message is refused for every method, before any driver call: the driver would read it as no message.
write_proof "1 | late | release | the release tester"
for method in merge squash rebase; do
  for blank in "" "   " $'\n\t '; do
    : >"$tmp/driver.log"
    out="$(cd "$PM" && "$ch" merge "$PR" --method "$method" --message "$blank" --record "$PF/playtest.md" 2>&1)"; rc=$?
    check "merge: an empty --message is refused ($method)" "$EXIT_USAGE" "$rc"
    contains "merge: the refusal says the message is empty ($method)" "merge: --message is empty" "$out"
    check "merge: the refusal is one line ($method)" 1 "$(printf '%s\n' "$out" | wc -l | tr -d ' ')"
    check "merge: an empty --message never reaches the driver ($method)" 0 "$(wc -c <"$tmp/driver.log" | tr -d ' ')"
  done
done
rm -f "$PF/item.md"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge --record "$PF/playtest.md" 2>&1)"; check "merge: no plan beside the record is a warning, and merges" 0 "$?"
contains "merge: the warning" "warning" "$out"

# --- merge --outside-workflow: a request made outside the delivery flow merges on the host's conditions alone ---------------
common="$(git -C "$PM" rev-parse --path-format=absolute --git-common-dir)"
reqfile="$common/agent-kit/requests/fast/p.json"; handoff="$PM/private/features/12-x/playtest-handoff.md"
mkdir -p "$(dirname "$reqfile")" "$(dirname "$handoff")"
outside() { (cd "$PM" && "$ch" merge "$PR" --method merge --message "$REFS" --outside-workflow --expected-head "$(git -C "$PM" rev-parse HEAD)" 2>&1); }
refused() {   # refused LABEL SIGN-TEXT: the last `outside` run was refused with one line that names the sign, and the driver never merged
  check "outside: $1 is refused" "$EXIT_ACT" "$RC"
  contains "outside: $1 names the sign" "$2" "$OUT"
  check "outside: $1 refusal is one line" 1 "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
  lacks "outside: $1 never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
}
: >"$tmp/driver.log"; OUT="$(outside)"; RC=$?
check "outside: merges without a record" 0 "$RC"; contains "outside: the driver's merged line" "merged m9" "$OUT"
contains "outside: the driver got the merge with its other arguments" "merge $PR --method merge --message $REFS" "$(cat "$tmp/driver.log")"
lacks "outside: the driver never sees --outside-workflow" "--outside-workflow" "$(cat "$tmp/driver.log")"
contains "outside: the driver gets the expected head" "--expected-head $(git -C "$PM" rev-parse HEAD)" "$(cat "$tmp/driver.log")"
# Outside the flow there is no proof to read the head from: the caller names it, as a full SHA, or nothing merges.
: >"$tmp/driver.log"
OUT="$(cd "$PM" && "$ch" merge "$PR" --method merge --message "$REFS" --outside-workflow 2>&1)"; RC=$?
check "outside: no --expected-head is refused" "$EXIT_USAGE" "$RC"; contains "outside: the refusal names --expected-head" "--expected-head" "$OUT"
OUT="$(cd "$PM" && "$ch" merge "$PR" --method merge --outside-workflow --expected-head "$(git -C "$PM" rev-parse --short HEAD)" 2>&1)"; RC=$?
check "outside: a short --expected-head is refused" "$EXIT_USAGE" "$RC"
lacks "outside: an unapproved merge never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
# The first sign: the request record says the flow made it. A record of another origin, or none, is not a sign.
printf '{"origin":"session"}\n' >"$reqfile"; OUT="$(outside)"; RC=$?; check "outside: a record of another origin does not refuse" 0 "$RC"
printf '{"origin":"workflow"}\n' >"$reqfile"; : >"$tmp/driver.log"; OUT="$(outside)"; RC=$?; refused "a workflow request record" "requests/fast/p.json"
printf 'not json' >"$reqfile"; : >"$tmp/driver.log"; OUT="$(outside)"; RC=$?; refused "a request record that is not JSON" "requests/fast/p.json"
rm -f "$reqfile"
# The second sign: a handoff folder names the branch.
printf 'Integration branch: fast/other\nHead: x\n' >"$handoff"; OUT="$(outside)"; RC=$?; check "outside: a handoff for another branch does not refuse" 0 "$RC"
printf 'Integration branch: fast/p\nHead: x\n' >"$handoff"; : >"$tmp/driver.log"; OUT="$(outside)"; RC=$?; refused "a handoff that names the branch" "playtest-handoff.md"
rm -f "$handoff"
# Both options, neither, and an empty message.
write_proof "1 | late | release | the release tester"
: >"$tmp/driver.log"; out="$(cd "$PM" && "$ch" merge "$PR" --method merge --outside-workflow --expected-head "$PM_HEAD" --record "$PF/playtest.md" 2>&1)"; check "outside: with --record is refused" "$EXIT_USAGE" "$?"
lacks "outside: with --record never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge 2>&1)"; check "outside: neither option is refused" "$EXIT_USAGE" "$?"
contains "outside: neither option names --record" "--record" "$out"; contains "outside: neither option names --outside-workflow" "--outside-workflow" "$out"
: >"$tmp/driver.log"; out="$(cd "$PM" && "$ch" merge "$PR" --method merge --message "  " --outside-workflow --expected-head "$PM_HEAD" 2>&1)"; check "outside: an empty --message is refused" "$EXIT_USAGE" "$?"
check "outside: an empty --message never reaches the driver" 0 "$(wc -c <"$tmp/driver.log" | tr -d ' ')"


# --- After: merge is refused while the item it names has not landed (kit/bin/gates/may-merge) ------------------------------------
readonly AFTER_ID=88   # no other section has a folder for this id: two folders for one id are refused
readonly EXIT_MERGE_WAITS=3
readonly AFTER_OWN=7
readonly AFTER_REASON="shares the table"
readonly AFTER_LINE="after $AFTER_ID ($AFTER_REASON): not on main yet"
AF_ITEM="$PM/private/features/$AFTER_OWN-x/item.md"
mkdir -p "$(dirname "$AF_ITEM")" "$PM/private/features/$AFTER_ID-y"
printf 'Title: the awaited one\n' >"$PM/private/features/$AFTER_ID-y/item.md"
after_item() { printf 'Title: t\n%s\n' "$1" >"$AF_ITEM"; }
# The same driver, with the branch and the base of the snapshot taken from the environment.
cat >"$PM/scripts/drv.sh" <<EOF
#!/bin/sh
echo "\$*" >>"$tmp/driver.log"
case "\$1" in
  snapshot) printf '{"head":"%s","base":"%s","branch":"%s"}\\n' "\$(git rev-parse HEAD)" "\${SNAP_BASE:-main}" "\${SNAP_BRANCH:-feat/$AFTER_OWN-x}" ;;
  merge) echo "merged m9" ;;
esac
EOF
after_merge() { : >"$tmp/driver.log"; OUT="$(outside)"; RC=$?; }
after_item "After: $AFTER_ID ($AFTER_REASON)"
after_merge
check "After, outside: refused" "$EXIT_ACT" "$RC"
contains "After, outside: the line" "code-host: merge: the merge waits: $AFTER_LINE" "$OUT"
check "After, outside: one line" 1 "$(printf '%s\n' "$OUT" | wc -l | tr -d ' ')"
lacks "After, outside: never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
export SNAP_BASE=release; after_merge; check "After, outside: another base is not asked" 0 "$RC"; unset SNAP_BASE
export SNAP_BRANCH=fast/p; after_merge; check "After, outside: a branch with no id is not asked" 0 "$RC"; unset SNAP_BRANCH
for line in "after: $AFTER_ID ($AFTER_REASON)" "After: $AFTER_OWN ($AFTER_REASON)" "loop"; do
  if [ "$line" = loop ]; then
    after_item "After: $AFTER_ID ($AFTER_REASON)"
    printf 'After: %s (%s)\n' "$AFTER_OWN" "$AFTER_REASON" >"$PM/private/features/$AFTER_ID-y/item.md"
  else after_item "$line"; fi
  after_merge
  [ "$RC" != 0 ] || { echo "  After, outside, '$line': merged"; fails=$((fails+1)); }
  contains "After, outside, '$line': names the item.md" "features/$AFTER_OWN-x/item.md" "$OUT"
  lacks "After, outside, '$line': never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
done
printf 'Title: the awaited one\n' >"$PM/private/features/$AFTER_ID-y/item.md"
# --record: the gate's exit code and line are passed on
write_proof "1 | late | release | the release tester"
printf 'After: %s (%s)\n' "$AFTER_ID" "$AFTER_REASON" >>"$PF/item.md"
: >"$tmp/driver.log"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge --message "$REFS" --record "$PF/playtest.md" 2>&1)"; check "After, --record: the merge waits" "$EXIT_MERGE_WAITS" "$?"
contains "After, --record: the gate's line" "playtest-verdict: ready, but the merge waits: $AFTER_LINE" "$out"
lacks "After, --record: never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
# The gate reads the folder of the record. The request's own item (feat/<id>-x into the dev branch) is asked too, so a record
# that passes from another folder, with no After line, does not get it merged.
after_item "After: $AFTER_ID ($AFTER_REASON)"
record_merge() { : >"$tmp/driver.log"; OUT="$(cd "$PM" && "$ch" merge "$PR" --method merge --message "$REFS" --record "$PF/playtest.md" 2>&1)"; RC=$?; }
write_proof "1 | late | release | the release tester"
record_merge
check "After, --record from another folder: refused" "$EXIT_ACT" "$RC"
contains "After, --record from another folder: the line" "code-host: merge: the merge waits: $AFTER_LINE" "$OUT"
lacks "After, --record from another folder: never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
export SNAP_BASE=release; record_merge; check "After, --record from another folder: another base is not asked" 0 "$RC"; unset SNAP_BASE
printf 'After: %s (%s)\n' "$AFTER_ID" "$AFTER_REASON" >>"$PF/item.md"
# once the awaited item has landed both routes merge
git -C "$PM" update-ref refs/heads/main "$(git -C "$PM" commit-tree "main^{tree}" -p main -m "feat: the awaited item" -m "Refs: #$AFTER_ID")"
: >"$tmp/driver.log"
out="$(cd "$PM" && "$ch" merge "$PR" --method merge --message "$REFS" --record "$PF/playtest.md" 2>&1)"; check "After, landed, --record: merges" 0 "$?"
contains "After, landed, --record: the driver merged" "merge $PR" "$(cat "$tmp/driver.log")"
after_item "After: $AFTER_ID ($AFTER_REASON)"; after_merge
check "After, landed, outside: merges" 0 "$RC"; contains "After, landed, outside: the driver merged" "merge $PR" "$(cat "$tmp/driver.log")"
write_proof "1 | late | release | the release tester"
record_merge
check "After, landed, --record from another folder: merges" 0 "$RC"
contains "After, landed, --record from another folder: the driver merged" "merge $PR" "$(cat "$tmp/driver.log")"

# --- shared feature docs: a published item with no verified publication here merges by neither route -------------------------
git init -q --bare -b main "$tmp/shared-origin.git"; git -C "$PM" remote add origin "$tmp/shared-origin.git"
published="docs/features/$AFTER_OWN-x/spec.md"
blob="$(git -C "$PM" hash-object -w --stdin <<<"Spec")"
tree="$(GIT_INDEX_FILE="$tmp/shared-index" bash -c 'git -C "$1" read-tree main && git -C "$1" update-index --add --cacheinfo "$4,$2,$3" && git -C "$1" write-tree' _ "$PM" "$blob" "$published" "$FILE_MODE")"
git -C "$PM" push -q origin "$(git -C "$PM" commit-tree "$tree" -p main -m "docs: publish"):refs/heads/main" 2>/dev/null
shared='{"code_host": {"driver": "sh scripts/drv.sh"}, "feature_docs": "shared"}'
plain="$(cat "$PM/agent-kit.json")"
printf '%s\n' "$shared" >"$tmp/shared.json"
export AGENT_KIT_PROJECT="$tmp/shared.json"
for route in after_merge record_merge; do
  "$route"
  check "shared docs, $route: refused" "$EXIT_ACT" "$RC"
  contains "shared docs, $route: the reason" "no verified publication of $AFTER_OWN" "$OUT"
  lacks "shared docs, $route: never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
done
export SNAP_BRANCH="feat/$AFTER_OWN.1-x"; after_merge
check "shared docs, a local child into the development branch: refused" "$EXIT_ACT" "$RC"; contains "shared docs, a local child: the reason" "local child" "$OUT"
# A slice of an item goes into the item's integration branch, where /playtest looks at it.
export SNAP_BASE="feat/$AFTER_OWN-x"; after_merge; unset SNAP_BASE SNAP_BRANCH
check "shared docs, a local child into the integration branch: merges" 0 "$RC"
contains "shared docs, a local child into the integration branch: the driver merged" "merge $PR" "$(cat "$tmp/driver.log")"
export SNAP_BRANCH=fix/typo; after_merge
check "shared docs, no item: an ordinary change merges" 0 "$RC"; contains "shared docs, no item: the driver merged" "merge $PR" "$(cat "$tmp/driver.log")"
before_shared="$(git -C "$PM" rev-parse HEAD)"
mkdir -p "$PM/${published%/*}"; echo changed >"$PM/$published"
git -C "$PM" add "$published"; git -C "$PM" commit -q -m "docs: change a shared file"
after_merge
check "shared docs, no item: a shared file is refused" "$EXIT_ACT" "$RC"; contains "shared docs, no item: names the file" "$published" "$OUT"
lacks "shared docs, no item: never reaches the driver's merge" "merge $PR" "$(cat "$tmp/driver.log")"
git -C "$PM" reset -q --hard "$before_shared"
unset SNAP_BRANCH
# The check is given the message this merge commits.
cp -R "$src/kit/bin" "$tmp/recording-kit"
printf '#!/usr/bin/env bash\ncat >"%s"\n' "$tmp/asked.json" >"$tmp/recording-kit/stages/feature-docs"
ch="$tmp/recording-kit/host/code-host"; after_merge; ch="$src/kit/bin/host/code-host"
check "shared docs, the message: merges" 0 "$RC"
check "shared docs, the message goes to the check" "$REFS" "$(jq -r .message "$tmp/asked.json")"
printf '%s\n' "$plain" >"$tmp/shared.json"
after_merge; check "shared docs off: merges" 0 "$RC"
unset AGENT_KIT_PROJECT

# --- every gh call above, against the real gh: a fake takes any argument, so an unknown --json field would pass here --------
rm "$bindir/gh"; hash -r
real_gh_check "$FAKE_GH_ALL"

exit "$((fails > 0))"
