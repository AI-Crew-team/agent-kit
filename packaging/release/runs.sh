# shellcheck shell=bash
# shellcheck disable=SC2034  # the other parts read the names
# The workflow runs of GitHub for bin/release: look for one, start one, wait for it.
readonly BRANCH_MAIN=main
readonly EVENT_PUSH=push EVENT_DISPATCH=workflow_dispatch
readonly LINUX_WORKFLOW=linux.yml MACOS_WORKFLOW=macos.yml WINDOWS_WORKFLOW=windows.yml PUBLISHED_WORKFLOW=published.yml
readonly FROM_REPOSITORY=repository FROM_RELEASE=release
readonly RUN_LIMIT=100
# list_runs and ensure_run each name three arguments before the ones they pass on.
readonly NAMED_ARGS=3
# Looks for a run that must show up: a few minutes at the usual poll.
readonly APPEAR_POLLS=10
readonly STATUS_COMPLETED=completed STATUS_WAITING=waiting
readonly CONCLUSION_SUCCESS=success CONCLUSION_SKIPPED=skipped
readonly RUN_FIELDS=databaseId,headSha,status,conclusion,displayTitle
readonly RUN_LINE='"\(.databaseId)|\(.headSha)|\(.status)|\(.conclusion)|\(.displayTitle)"'

RUN_ID="" RUNS="" RUN_STATUS="" RUN_CONCLUSION="" RUN_SHA="" RUN_URL="" RUN_JOBS=""

# list_runs WORKFLOW EVENT BRANCH [OPTIONS...]: RUNS gets "id|sha|status|conclusion|title" lines, newest first.
list_runs() {
  local workflow="$1" event="$2" branch="$3"
  shift "$NAMED_ARGS"
  gh_read run list -R "$REPOSITORY" --workflow "$workflow" --event "$event" --branch "$branch" --limit "$RUN_LIMIT" \
    --json "$RUN_FIELDS" --jq "\"$ANSWER_MARK\", (.[] | $RUN_LINE)" "$@"
  marked
  RUNS="$GH_OUT"
}

published_title() { echo "published $1 $2"; }

# ensure_run WORKFLOW TITLE SHA [FIELD=VALUE...]: RUN_ID gets a run of WORKFLOW on main that succeeded or still runs,
# else one that is started here. An empty TITLE or SHA matches any.
ensure_run() {
  local workflow="$1" title="$2" sha="$3" id found_sha status conclusion found_title
  local good="" running="" known="|" other="" poll
  shift "$NAMED_ARGS"
  list_runs "$workflow" "$EVENT_DISPATCH" "$BRANCH_MAIN"
  while IFS='|' read -r id found_sha status conclusion found_title; do
    [ -n "$id" ] || continue
    known="$known$id|"
    [ -z "$title" ] || [ "$found_title" = "$title" ] || continue
    [ -z "$sha" ] || [ "$found_sha" = "$sha" ] || continue
    if [ "$status" != "$STATUS_COMPLETED" ]; then [ -n "$running" ] || running="$id"
    elif [ "$conclusion" = "$CONCLUSION_SUCCESS" ]; then [ -n "$good" ] || good="$id"
    fi
  done <<<"$RUNS"
  RUN_ID="${good:-$running}"
  if [ -n "$RUN_ID" ]; then say "  $workflow: run $RUN_ID is used"; return 0; fi

  local fields=() field
  for field in "$@"; do fields[${#fields[@]}]=-f; fields[${#fields[@]}]="$field"; done
  gh_write workflow run "$workflow" -R "$REPOSITORY" --ref "$BRANCH_MAIN" ${fields[@]+"${fields[@]}"}
  say "  $workflow: started"
  for ((poll = 0; poll < APPEAR_POLLS; poll++)); do
    list_runs "$workflow" "$EVENT_DISPATCH" "$BRANCH_MAIN"
    while IFS='|' read -r id found_sha status conclusion found_title; do
      [ -n "$id" ] || continue
      case "$known" in *"|$id|"*) continue ;; esac
      [ -z "$title" ] || [ "$found_title" = "$title" ] || continue
      if [ -z "$sha" ] || [ "$found_sha" = "$sha" ]; then RUN_ID="$id"; return 0; fi
      other="$found_sha"
    done <<<"$RUNS"
    [ -z "$other" ] || main_still_at "$sha"
    poll_wait
  done
  fail "the new run of $workflow did not show up; look at $WEB/actions/workflows/$workflow"
}

# main_still_at SHA: stops when main of origin moved on.
main_still_at() {
  local tip
  tip="$(git ls-remote origin "refs/heads/$BRANCH_MAIN")" || fail "could not read main of origin"
  tip="${tip%%[[:space:]]*}"
  [ "$tip" = "$1" ] || fail "main moved on to $tip while $1 was checked; start again on the new tip of main"
}

# read_run ID
read_run() {
  local first
  gh_read run view "$1" -R "$REPOSITORY" --json status,conclusion,headSha,url,jobs \
    --jq "\"$ANSWER_MARK\", \"\(.status)|\(.conclusion)|\(.headSha)|\(.url)\", (.jobs[] | \"\(.conclusion)|\(.name)\")"
  marked
  first="${GH_OUT%%$'\n'*}"
  IFS='|' read -r RUN_STATUS RUN_CONCLUSION RUN_SHA RUN_URL <<<"$first"
  [ -n "$RUN_STATUS" ] && [ -n "$RUN_URL" ] || fail "gh gave a run that cannot be read: $GH_OUT"
  RUN_JOBS=""
  case "$GH_OUT" in *$'\n'*) RUN_JOBS="${GH_OUT#*$'\n'}" ;; esac
}

# wait_run ID: polls until the run is completed.
wait_run() {
  while :; do
    read_run "$1"
    [ "$RUN_STATUS" != "$STATUS_COMPLETED" ] || return 0
    poll_wait
  done
}

failed_jobs() {
  local conclusion name list=""
  while IFS='|' read -r conclusion name; do
    case "$conclusion" in "$CONCLUSION_SUCCESS"|"$CONCLUSION_SKIPPED"|"") continue ;; esac
    list="$list${list:+, }$name"
  done <<<"$RUN_JOBS"
  echo "${list:-no job says why}"
}

# job_conclusion NAME
job_conclusion() {
  local conclusion name
  while IFS='|' read -r conclusion name; do
    if [ "$name" = "$1" ]; then echo "$conclusion"; return 0; fi
  done <<<"$RUN_JOBS"
}

# run_succeeded: stops unless the run that read_run read succeeded.
run_succeeded() {
  [ "$RUN_CONCLUSION" = "$CONCLUSION_SUCCESS" ] || fail "the run ended with $RUN_CONCLUSION. Failed jobs: $(failed_jobs). $RUN_URL"
}

# published_test VERSION FROM: the published.yml run for them, waited for and green.
published_test() {
  ensure_run "$PUBLISHED_WORKFLOW" "$(published_title "$1" "$2")" "" "version=$1" "from=$2"
  wait_run "$RUN_ID"
  run_succeeded
}
