#!/usr/bin/env bash
# bin/github-passes: which suites count as passed on GitHub's computers for one commit. A suite counts only from one finished
# run of this repository's linux.yml (or macos.yml) on exactly that commit, when its pass line is in the log of a successful
# job: of every image for linux, of one part for macos. Anything else (failed, skipped, cancelled, missing, unreadable, another commit, repository, workflow or event) is
# no pass. Stand-in gh: it answers from the files a case writes, and logs its calls.
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(cd "$(mktemp -d)" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null FAKE="$tmp/fake" LC_ALL=C
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
readonly REPO_NAME=AI-Crew-team/agent-kit WORKFLOW=.github/workflows/linux.yml
readonly A=tests/a.test.sh B=tests/b.test.sh C=tests/area/c.test.sh
readonly OLD_RUN=10 NEW_RUN=20 JOBS_OF_A_RUN=4 RC_USAGE=2 LINK_FIELD=2
readonly SYSTEM_A=debian:12 SYSTEM_B=alpine:3.25 PARTS=2
# the jobs of a run: SYSTEM_A part 1 and 2, SYSTEM_B part 1 and 2; a job's id is the run's with this digit behind it
readonly A1=1 A2=2 B1=3 B2=4
readonly LAST_JOB="suites $SYSTEM_B $PARTS" LOG_TIME=2027-01-02T06:22:39.6400147Z
repo="$tmp/repo"; git init -q -b main "$repo"; mkdir -p "$repo/bin" "$repo/tests/linux" "$repo/tests/macos"
cp "$src/bin/github-passes" "$repo/bin/"
printf '# shellcheck shell=bash\nreadonly SUITE_IMAGES="%s %s"\nreadonly OTHER=1 SUITE_PARTS=%s\n' "$SYSTEM_A" "$SYSTEM_B" "$PARTS" >"$repo/tests/linux/common.sh"
printf 'readonly PARTS=%s NEW_SECONDS=1\n' "$PARTS" >"$repo/tests/macos/suites.sh"
git -C "$repo" add -A; git -C "$repo" commit -qm base
commit="$(git -C "$repo" rev-parse HEAD)"; other="${commit//[0-9]/a}"
mkdir "$tmp/bin"
cat >"$tmp/bin/gh" <<'STUB'
#!/usr/bin/env bash
echo "$*" >>"$FAKE/calls"
job=""; path=""
while [ $# -gt 0 ]; do case "$1" in --job) job="$2"; shift ;; repos/*) path="$1" ;; esac; shift; done
if [ -n "$job" ]; then
  [ -f "$FAKE/log-$job" ] || { head -n 1 "$FAKE/cut-$job" 2>/dev/null; echo "log not found" >&2; exit 1; }
  cat "$FAKE/log-$job"; exit 0
fi
case "$path" in
  */workflows/linux.yml/runs\?*|*/workflows/macos.yml/runs\?*)
    # a run that goes on is finished after the first look, when the case says so
    if [ -f "$FAKE/runs-later" ] && [ -f "$FAKE/looked" ]; then cat "$FAKE/runs-later"; else cat "$FAKE/runs" || exit 1; fi
    touch "$FAKE/looked" ;;
  */jobs\?*) id="${path#*/runs/}"; cat "$FAKE/jobs-${id%%/*}" ;;
  *) echo "unknown call" >&2; exit 1 ;;
esac
STUB
printf '#!/bin/sh\necho "sleep $*" >>"$FAKE/calls"\n' >"$tmp/bin/sleep"
chmod +x "$tmp/bin"/*
is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
link() { echo "https://github.com/$REPO_NAME/actions/runs/$1"; }
# run ID [FILTER]: a finished run on the commit, changed by the jq FILTER
run() {
  jq -nc --argjson id "$1" --arg sha "$commit" --arg repo "$REPO_NAME" --arg path "$WORKFLOW" --arg link "$(link "$1")" "
    {id: \$id, head_sha: \$sha, path: \$path, event: \"workflow_dispatch\", status: \"completed\", conclusion: \"success\",
     repository: {full_name: \$repo}, head_repository: {full_name: \$repo}, html_url: \$link} | ${2:-.}"
}
runs() { printf '%s\n' "$@" | jq -s '{workflow_runs: .}' >"$FAKE/runs"; }
# jobs RUN [FILTER]: its four suite jobs and a build job; FILTER changes the list
jobs() {
  jq -n --arg run "$1" --arg sha "$commit" "
    [[\"$SYSTEM_A 1\", $A1], [\"$SYSTEM_A $PARTS\", $A2], [\"$SYSTEM_B 1\", $B1], [\"$SYSTEM_B $PARTS\", $B2]]
    | map({id: (\$run + (.[1] | tostring) | tonumber), name: \"suites \(.[0])\", status: \"completed\", conclusion: \"success\", head_sha: \$sha})
    + [{id: 1, name: \"build\", status: \"completed\", conclusion: \"success\", head_sha: \$sha}] | ${2:-.} | {jobs: .}" >"$FAKE/jobs-$1"
}
# log JOB LINE...: the log of a job, as gh prints it
log() {
  local job="$1" line; shift
  for line in "$@"; do printf 'suites x\tUNKNOWN STEP\t%s %s\n' "$LOG_TIME" "$line"; done >"$FAKE/log-$job"
}
# green RUN: A in part 1, B and C in part 2, passed on both systems
green() { jobs "$1"; log "$1$A1" "pass $A 2s"; log "$1$A2" "pass $B 1s" "pass $C 12s"; log "$1$B1" "pass $A 2s"; log "$1$B2" "pass $B 1s" "pass $C 3s"; }
fresh() { rm -rf "$FAKE"; mkdir "$FAKE"; runs "$(run "$NEW_RUN")"; green "$NEW_RUN"; }
system=linux
ask() { out="$(cd "$tmp" && PATH="$tmp/bin:$PATH" "$repo/bin/github-passes" "$system" "${@:-$commit}" 2>"$tmp/err")"; rc=$?; suites="$(cut -f 1 <<<"$out" | tr '\n' ' ' | sed 's/ $//')"; }
# nothing LABEL TEXT: no suite counts, and the reason holds TEXT
nothing() { is "$1: nothing counts" "1|" "$rc|$out"; contains "$1: the reason" "$2" "$(cat "$tmp/err")"; }

fresh; ask
is "a green run: every suite counts" "$A $C $B" "$suites"
is "a green run: exit code" 0 "$rc"
is "each with the link of the run" "$(link "$NEW_RUN")" "$(cut -f "$LINK_FIELD" <<<"$out" | sort -u)"
is "one log per suite job is read" "$JOBS_OF_A_RUN" "$(grep -c -- '--log' "$FAKE/calls")"

# --- a suite that did not pass on every system
fresh; log "$NEW_RUN$B2" "pass $C 3s"; ask
is "no line on one system" "$A $C" "$suites"
for line in "FAIL $B 1s" "SKIP $B 1s" "PENDING $B 1s" "  pass $B 1s" "pass $B" "pass $B 1s extra" "a suite said pass $B 1s"; do
  fresh; log "$NEW_RUN$B2" "$line" "pass $C 3s"; ask
  is "'$line' is no pass" "$A $C" "$suites"
done
for end in failure cancelled skipped timed_out; do
  fresh; jobs "$NEW_RUN" "map(if .name == \"$LAST_JOB\" then .conclusion = \"$end\" else . end)"; ask
  is "a job that ended with $end counts for none of its suites" "$A" "$suites"
done
fresh; jobs "$NEW_RUN" "map(select(.name != \"$LAST_JOB\"))"; ask
is "a missing job" "$A" "$suites"
fresh; jobs "$NEW_RUN" '. + [last(.[] | select(.name | startswith("suites")))]'; ask
is "two jobs of one name" "$A" "$suites"
fresh; jobs "$NEW_RUN" "map(if .name == \"$LAST_JOB\" then .head_sha = \"$other\" else . end)"; ask
is "a job on another commit" "$A" "$suites"
fresh; mv "$FAKE/log-$NEW_RUN$B2" "$FAKE/cut-$NEW_RUN$B2"; ask
is "a log that came only in part" "$A" "$suites"
fresh; for part in "$A1" "$A2" "$B1" "$B2"; do : >"$FAKE/log-$NEW_RUN$part"; done; ask
nothing "empty logs" "no suite passed"

# --- a run that does not count
for change in ".head_sha = \"$other\"" '.path = ".github/workflows/other.yml"' '.event = "pull_request"' \
  '.head_repository.full_name = "someone/agent-kit"' '.repository.full_name = "someone/agent-kit"' '.head_repository = null'; do
  fresh; runs "$(run "$NEW_RUN" "$change")"; ask
  nothing "a run with $change" "no run of linux.yml"
done
fresh; runs "$(run "$NEW_RUN" '.status = "in_progress"')"; ask
nothing "a run that goes on" "not finished"
fresh; runs "$(run "$NEW_RUN" '.status = "queued"')"; jobs "$NEW_RUN" '[]'; ask
nothing "a run that has no jobs yet" "not finished"
fresh; runs; ask
nothing "no run" "no run of linux.yml"

# --- which of two runs
fresh; green "$OLD_RUN"; runs "$(run "$OLD_RUN")" "$(run "$NEW_RUN")"
jobs "$NEW_RUN" 'map(.conclusion = "failure")'; ask
nothing "a newer red run hides the older green one" "no suite passed"
fresh; green "$OLD_RUN"; runs "$(run "$NEW_RUN")" "$(run "$OLD_RUN")"
jobs "$NEW_RUN" 'map(if .name == "build" then . else .conclusion = "skipped" end)'; ask
is "a newer run that left the suites out is passed over" "$(link "$OLD_RUN")" "$(cut -f "$LINK_FIELD" <<<"$out" | sort -u)"

# --- waiting
fresh; cp "$FAKE/runs" "$FAKE/runs-later"; runs "$(run "$NEW_RUN" '.status = "in_progress"')"; ask "$commit" --wait
is "--wait: a run that ends green counts" "$A $C $B" "$suites"
is "--wait: it slept in between" 1 "$(grep -c '^sleep' "$FAKE/calls")"

# --- GitHub does not answer, or not with what is asked
fresh; rm "$FAKE/runs"; ask
nothing "no answer about the runs" "did not answer"
fresh; echo '<html>' >"$FAKE/runs"; ask
nothing "an answer that is no JSON" "cannot be read"
fresh; echo '{"message": "x"}' >"$FAKE/runs"; ask
nothing "an answer without runs" "cannot be read"
fresh; rm "$FAKE/jobs-$NEW_RUN"; ask
nothing "no answer about the jobs" "did not answer"
fresh; echo '{}' >"$FAKE/jobs-$NEW_RUN"; ask
nothing "jobs that cannot be read" "cannot be read"

# --- the call
ask nonsense; is "no commit id" "$RC_USAGE|" "$rc|$out"
ask "$commit" --other; is "an unknown option" "$RC_USAGE|" "$rc|$out"
ask "$other"; nothing "a commit that is not here" "has no tests/linux/common.sh"
# The checkout's own file says the systems today; the stand-in has the same two lines.
is "no system" "$RC_USAGE" "$("$repo/bin/github-passes" "$commit" >/dev/null 2>&1; echo $?)"
real="$("$src/bin/github-passes" nonsense 2>&1)"; contains "the real tool starts" "usage" "$real"
for name in SUITE_IMAGES SUITE_PARTS; do
  contains "the real $name can be read" "$name=" "$(grep -E "(^| )$name=(\"[^\"]+\"|[0-9]+)" "$src/tests/linux/common.sh")"
done

# --- macos: the jobs are `suites macos PART`, each suite is in one part, and hooks' tests count too
readonly MAC_WORKFLOW=.github/workflows/macos.yml HOOK=kit/hooks/guard/test.sh M1=1 M2=2 MAC_LAST="suites macos $PARTS"
system=macos
mac_run() { run "$NEW_RUN" ".path = \"$MAC_WORKFLOW\" | ${1:-.}"; }
# mac_jobs [FILTER]: the two jobs of the run
mac_jobs() {
  jq -n --arg run "$NEW_RUN" --arg sha "$commit" "[$M1, $M2]
    | map({id: (\$run + tostring | tonumber), name: \"suites macos \(.)\", status: \"completed\", conclusion: \"success\", head_sha: \$sha})
    | ${1:-.} | {jobs: .}" >"$FAKE/jobs-$NEW_RUN"
}
mac_fresh() { rm -rf "$FAKE"; mkdir "$FAKE"; runs "$(mac_run)"; mac_jobs; log "$NEW_RUN$M1" "pass $A 2s" "pass $HOOK 3s"; log "$NEW_RUN$M2" "pass $B 1s"; }
mac_fresh; ask
is "macos: the suites of both parts count, and a hook's tests" "$HOOK $A $B" "$suites"
contains "macos: its own workflow is asked" "workflows/macos.yml/runs?head_sha=$commit" "$(cat "$FAKE/calls")"
for end in failure cancelled timed_out skipped; do
  mac_fresh; mac_jobs "map(if .id == ${NEW_RUN}$M2 then .conclusion = \"$end\" else . end)"; ask
  is "macos: a part that ended with $end counts for none of its suites" "$HOOK $A" "$suites"
done
mac_fresh; mac_jobs "map(select(.id != ${NEW_RUN}$M2))"; ask
is "macos: a missing part" "$HOOK $A" "$suites"
contains "macos: a missing part is named" "\"$MAC_LAST\": not in the run" "$(cat "$tmp/err")"
# GitHub had no Mac free and gave up: the part is cancelled, with no computer and no steps.
for end in cancelled failure success; do
  mac_fresh; mac_jobs "map(if .id == ${NEW_RUN}$M2 then .conclusion = \"$end\" | .runner_id = 0 | .steps = [] else .runner_id = 7 end)"
  rm "$FAKE/log-$NEW_RUN$M2"; ask
  is "macos: a part GitHub never started ($end) passes nothing" "$HOOK $A" "$suites"
done
mac_fresh; mac_jobs "map(if .id == ${NEW_RUN}$M2 then .conclusion = \"cancelled\" | .runner_id = 0 else .runner_id = 7 end)"; ask
contains "macos: it reads as not run" "\"$MAC_LAST\": not run: GitHub never gave it a computer" "$(cat "$tmp/err")"
contains "macos: the command for only those parts" "gh run rerun $NEW_RUN --failed" "$(cat "$tmp/err")"
mac_fresh; mac_jobs "map(if .id == ${NEW_RUN}$M2 then .conclusion = \"failure\" else . end | .runner_id = 7)"; ask
contains "macos: a part that ran and failed says so" "\"$MAC_LAST\": ended with failure" "$(cat "$tmp/err")"
mac_fresh; mac_jobs "map(.runner_id = 7)"; ask
lacks "macos: nothing to start again when all passed" "rerun" "$(cat "$tmp/err")"
for line in "FAIL $B 1s" "SKIP $B 1s" "PENDING $B 1s"; do
  mac_fresh; log "$NEW_RUN$M2" "$line"; ask
  is "macos: '$line' is no pass" "$HOOK $A" "$suites"
done
for change in ".head_sha = \"$other\"" ".path = \"$WORKFLOW\"" '.path = ".github/workflows/other.yml"' '.event = "pull_request"' \
  '.head_repository.full_name = "someone/agent-kit"' '.head_repository = null'; do
  mac_fresh; runs "$(mac_run "$change")"; ask
  nothing "macos: a run with $change" "no run of macos.yml"
done
mac_fresh; runs "$(mac_run '.status = "in_progress"')"; ask
nothing "macos: a run that goes on" "not finished"
mac_fresh; ask "$other"; nothing "macos: a commit that is not here" "has no tests/macos/suites.sh"

# The real parts: the workflow starts as many jobs as the suites are split into, under the names that are read.
mac_suites="$src/tests/macos/suites.sh" mac_yml="$src/$MAC_WORKFLOW"
real_parts="$(sed -n 's/^readonly PARTS=\([0-9]*\) .*/\1/p' "$mac_suites")"
is "the real workflow runs every part" "$(seq -s ', ' 1 "$real_parts" | sed 's/, $//')" "$(sed -n 's/^ *part: \[\(.*\)\]$/\1/p' "$mac_yml")"
contains "the real jobs have the name that is read" 'name: suites macos ${{ matrix.part }}' "$(cat "$mac_yml")"
exit $((fails > 0))
