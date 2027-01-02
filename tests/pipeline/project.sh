# shellcheck shell=bash
# shellcheck disable=SC2034,SC2154  # its variables are read by the suites that source it; src and tmp are theirs
# A throwaway project whose pipeline is its check, with a bare origin and a fake GitLab and GitHub. Source it after lib.sh, with
# tmp set. Every command that is a full check appends a line to $RAN, so "nothing ran" is a fact the suite reads.
export FAKE="$tmp/fake" RAN="$tmp/ran"; mkdir -p "$FAKE" "$tmp/fakebin"; : >"$RAN"
readonly PROJECT_ID=1 FORK_ID=2 REQUEST=7 REQUEST_PIPELINE=70 BRANCH_PIPELINE=71 WORKFLOW=5
readonly PIPELINE_URL=https://gitlab.example.com/g/p/-/pipelines
readonly RUN_URL=https://github.com/g/p/actions/runs
readonly BEGAN=2027-01-02T10:00:00Z BEFORE=2027-01-02T09:00:00Z AFTER=2027-01-02T11:00:00Z
cat >"$tmp/fakebin/glab" <<'GLAB'
#!/usr/bin/env bash
# answers each API path from a file of $FAKE; no file is a 404
[ ! -e "$FAKE/down" ] || { echo "glab: connection refused" >&2; exit 1; }
path="${*: -1}"; path="${path%%\?*}"
for a in "$@"; do case "$a" in projects/*) path="${a%%\?*}"; query="$a" ;; esac; done
name="$(printf '%s' "${path#projects/g%2Fp/}" | tr '/' '_')"
case "$name" in pipelines) [[ "$query" == *source=push* ]] || { echo "404" >&2; exit 1; } ;; esac
[ -e "$FAKE/gl_$name" ] && exec cat "$FAKE/gl_$name"
echo "glab: 404 Not Found" >&2; exit 1
GLAB
cat >"$tmp/fakebin/gh" <<'GH'
#!/usr/bin/env bash
[ ! -e "$FAKE/down" ] || { echo "gh: connection refused" >&2; exit 1; }
path="${*: -1}"; path="${path%%\?*}"
name="$(printf '%s' "${path#repos/g/p/}" | tr '/' '_')"
[ -e "$FAKE/gh_$name" ] && exec cat "$FAKE/gh_$name"
echo "gh: 404 Not Found" >&2; exit 1
GH
# origin is a bare folder; only the address that the drivers ask for is a code host's
REAL_GIT="$(command -v git)"; export REAL_GIT ORIGIN=https://gitlab.example.com/g/p.git
cat >"$tmp/fakebin/git" <<'GIT'
#!/usr/bin/env bash
[ "$*" != "remote get-url origin" ] || { echo "$ORIGIN"; exit 0; }
exec "$REAL_GIT" "$@"
GIT
chmod +x "$tmp/fakebin/git" "$tmp/fakebin/glab" "$tmp/fakebin/gh"
export PATH="$tmp/fakebin:$PATH"
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL="$tmp/gitconfig"
git config --global user.email t@example.com; git config --global user.name t; git config --global commit.gpgsign false
git config --global init.defaultBranch main
# adapter [JQ-FILTER]: the project's agent-kit.json
adapter() {
  jq -n --arg ran "$RAN" '{
    check: "sh scripts/check.sh", test_paths: ["web/**/*.test.sh"],
    parts: {web: {path: "web", check: "sh scripts/part.sh"}},
    environments: {dev: {branch: "develop"}, prod: {branch: "main"}},
    check_pipeline: {
      jobs: ["check-code", {name: "check-web", when: ["web/**"]}],
      definition: ["scripts/ci/**"], local: ["make all"],
      focused: [{paths: ["web/**/*.test.sh"], dir: "web", run: "sh ../scripts/some.sh {files}"}]}
  }' | jq "${1:-.}"
}
put() { mkdir -p "$(dirname "$P/$1")"; printf '%s\n' "$2" >"$P/$1"; }
save() { git -C "$P" add -A; git -C "$P" commit -q --allow-empty -m "$1"; }
# project [JQ-FILTER]: $P, a clone with develop on origin; the filter changes the adapter there
project() {
  rm -rf "${tmp:?}/project" "${tmp:?}/origin.git"; : >"$RAN"
  P="$tmp/project"; git init -q --bare "$tmp/origin.git"; git init -q -b develop "$P"
  put scripts/check.sh "echo full >>'$RAN'"; put web/scripts/part.sh "echo part >>'$RAN'"
  put scripts/some.sh 'echo "some $*" >>"$SOME"; for f in "$@"; do sh "$f" || exit 1; done'
  put docs/a.md a; put web/a.test.sh true; put .gitlab-ci.yml "jobs: real"
  adapter "${1:-.}" >"$P/agent-kit.json"; save "chore: base"
  git -C "$P" remote add origin "$tmp/origin.git"
  git -C "$P" push -q origin develop develop:main 2>/dev/null; git -C "$P" fetch -q origin
  git -C "$P" checkout -q -b fix/1-x
}
export SOME="$tmp/some"; : >"$SOME"
full_runs() { wc -l <"$RAN" | tr -d ' '; }
none_ran() { [ "$(full_runs)" = 0 ] || { echo "  $1: a full check started here: $(tr '\n' ' ' <"$RAN")"; fails=$((fails+1)); : >"$RAN"; }; }
head_of() { git -C "$P" rev-parse HEAD; }

jobs_json() {   # jobs_json NAME=STATUS...
  local pair; for pair in "$@"; do jq -nc --arg n "${pair%%=*}" --arg s "${pair#*=}" '{name: $n, status: $s, allow_failure: false}'; done | jq -cs .
}
# gitlab SHA STATUS JOB=STATUS...: GitLab has one request into develop with that commit, and a pipeline of it
gitlab() {
  local sha="$1" status="$2"; shift; shift
  rm -f "$FAKE"/gl_*
  jq -n --arg s "$sha" --argjson i "$REQUEST" --argjson p "$PROJECT_ID" '[{iid: $i, sha: $s, source_project_id: $p, target_project_id: $p, target_branch: "develop"}]' >"$FAKE/gl_repository_commits_${sha}_merge_requests"
  jq -n --arg s "$sha" --arg st "$status" --arg at "$BEGAN" --arg u "$PIPELINE_URL" --argjson id "$REQUEST_PIPELINE" \
    '[{id: $id, sha: $s, ref: "refs/merge-requests/7/head", status: $st, source: "merge_request_event", created_at: $at, web_url: "\($u)/\($id)"}]' >"$FAKE/gl_merge_requests_${REQUEST}_pipelines"
  jobs_json "$@" >"$FAKE/gl_pipelines_${REQUEST_PIPELINE}_jobs"
  echo '[]' >"$FAKE/gl_merge_requests_${REQUEST}_notes"; echo '[]' >"$FAKE/gl_pipelines"
}
change() { local f="$FAKE/$1"; shift; jq "$@" "$f" >"$f.new" && mv "$f.new" "$f"; }   # change FILE JQ-ARGS...
