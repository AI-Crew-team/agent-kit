#!/usr/bin/env bash
# check_pipeline (kit/docs/check-pipeline.md): what counts as a pass when the pipeline is the project's check. Green for exactly the
# head commit passes; red, running, cancelled, skipped, missing, another commit's, a fork's, one without the needed jobs,
# one of a request that got another target, and a host that does not answer do not. A branch cannot weaken its own gate.
# The host is a fake `glab` and a fake `gh` (tests/pipeline/project.sh).
source "$(dirname "$0")/../lib/lib.sh"
tmp="$(mktemp -d)"; tmp="$(cd "$tmp" && pwd -P)"; trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"; mkdir -p "$HOME"; unset AGENT_KIT_PROJECT
export AGENT_KIT_CHECK_LOG="$tmp/checks.jsonl" AGENT_KIT_CHECK_LOCK_DIR="$tmp/lock"
source "$(dirname "$0")/project.sh"
readonly RED=1 NOT_YET=3 GREEN=0
readonly OTHER_SHA=abcdef1234567890abcdef1234567890abcdef12
cp_tool="$src/kit/bin/checks/check-pipeline"
# gate LABEL EXIT [TEXT]: `check-pipeline passed HEAD`, and check_pass_valid, which every gate asks
gate() {
  local out rc=0 lib=0
  out="$(cd "$P" && "$cp_tool" passed "$(head_of)" 2>&1)" || rc=$?
  check "$1" "$2" "$rc"; [ -z "${3:-}" ] || contains "$1" "$3" "$out"
  [ "$(wc -l <<<"$out")" -eq 1 ] || { echo "  $1: not one line: $out"; fails=$((fails+1)); }
  (cd "$P" && source "$src/kit/bin/lib.sh" && check_pass_valid "$(git rev-parse HEAD)") || lib=1
  check "$1 (check_pass_valid)" "$([ "$2" = 0 ] && echo 0 || echo 1)" "$lib"
}

project; put web/b.txt b; save "feat: web"; sha="$(head_of)"
green() { gitlab "$sha" success check-code=success check-web=success; }
green; gate "green for the head" "$GREEN" "$PIPELINE_URL/$REQUEST_PIPELINE"
for s in failed canceled canceling; do gitlab "$sha" "$s" check-code=success check-web=success; gate "$s" "$RED" "failed or was cancelled"; done
for s in created pending running; do gitlab "$sha" "$s" check-code=success check-web=running; gate "$s" "$NOT_YET" "not finished"; done
for s in skipped manual; do gitlab "$sha" "$s" check-code=success check-web=success; gate "$s" "$NOT_YET" "ended as $s"; done
gitlab "$sha" success check-code=success; gate "a needed job is missing" "$NOT_YET" "check-web is needed for these changes and is missing"
gitlab "$sha" success check-web=success; gate "a job with no rule is missing" "$NOT_YET" "check-code"
gitlab "$sha" success check-code=success check-web=skipped; gate "a needed job was skipped" "$NOT_YET" "check-web"
gitlab "$sha" success check-code=success check-web=manual; gate "a needed job waits for a hand" "$NOT_YET" "check-web"
gitlab "$sha" success check-code=success check-web=failed; gate "a needed job may fail on the host, not here" "$RED" "check-web"
gitlab "$sha" success check-code=success check-web=success check-web=failed; gate "two jobs of one name, one red" "$RED" "check-web"
green; echo '[]' >"$FAKE/gl_merge_requests_${REQUEST}_pipelines"; gate "no pipeline" "$NOT_YET" "no pipeline yet"
green; change "gl_merge_requests_${REQUEST}_pipelines" --arg o "$OTHER_SHA" '.[0].sha = $o'
echo '{"parent_ids": []}' >"$FAKE/gl_repository_commits_$OTHER_SHA"; gate "the pipeline of another commit" "$NOT_YET"
echo "{\"parent_ids\": [\"$sha\"]}" >"$FAKE/gl_repository_commits_$OTHER_SHA"; gate "a merged-results pipeline of the head" "$GREEN"
change "gl_merge_requests_${REQUEST}_pipelines" '.[0].status = "failed"'; rm "$FAKE/gl_repository_commits_$OTHER_SHA"
jq -n --arg s "$sha" --argjson id "$BRANCH_PIPELINE" --arg at "$BEGAN" '[{id: $id, sha: $s, ref: "fix/1-x", status: "success", source: "push", created_at: $at, web_url: "u"}]' >"$FAKE/gl_pipelines"
jobs_json check-code=success check-web=success >"$FAKE/gl_pipelines_${BRANCH_PIPELINE}_jobs"; gate "a red merged-results pipeline whose commit cannot be read" "$NOT_YET" "does not answer"
green; change "gl_repository_commits_${sha}_merge_requests" --arg o "$OTHER_SHA" '.[0].sha = $o'; gate "a request that has moved on" "$NOT_YET"
green; change "gl_repository_commits_${sha}_merge_requests" --argjson f "$FORK_ID" '.[0].source_project_id = $f'; gate "a fork's" "$NOT_YET" "only a fork"
green; change "gl_repository_commits_${sha}_merge_requests" '.[0].target_branch = "feat/side"'; gate "a request into another branch" "$NOT_YET" "does not go into"
green; change "gl_merge_requests_${REQUEST}_notes" --arg at "$AFTER" '[{system: true, body: "changed target branch from `a` to `develop`", created_at: $at}]'
gate "the target changed after the pipeline" "$NOT_YET" "another target"
green; change "gl_merge_requests_${REQUEST}_notes" --arg at "$AFTER" '[{system: true, body: "deleted the `a` branch. This merge request now targets the `develop` branch", created_at: $at}]'
gate "GitLab itself changed the target after the pipeline" "$NOT_YET" "another target"
change "gl_merge_requests_${REQUEST}_notes" --arg at "$BEFORE" '.[0].created_at = $at'; gate "the target changed before the pipeline" "$GREEN"
green; change "gl_merge_requests_${REQUEST}_pipelines" --argjson id "$BRANCH_PIPELINE" '. + [.[0] | .id = $id | .status = "running"]'
echo '[]' >"$FAKE/gl_pipelines_${BRANCH_PIPELINE}_jobs"; gate "a newer pipeline of the same commit runs" "$NOT_YET" "not finished"
green; change "gl_merge_requests_${REQUEST}_pipelines" '.[0].source = "api"'; gate "a pipeline somebody started by hand" "$NOT_YET"
# a branch pipeline of the project itself
gitlab "$sha" success; echo '[]' >"$FAKE/gl_repository_commits_${sha}_merge_requests"
jq -n --arg s "$sha" --argjson id "$BRANCH_PIPELINE" --arg at "$BEGAN" '[{id: $id, sha: $s, ref: "fix/1-x", status: "success", source: "push", created_at: $at, web_url: "u"}]' >"$FAKE/gl_pipelines"
jobs_json check-code=success check-web=success >"$FAKE/gl_pipelines_${BRANCH_PIPELINE}_jobs"; gate "the pipeline of the branch" "$GREEN"
green; jobs_json x=failed >"$FAKE/gl_pipelines_${BRANCH_PIPELINE}_jobs"
jq -n --arg s "$sha" --argjson id "$BRANCH_PIPELINE" --arg at "$BEGAN" '[{id: $id, sha: $s, ref: "fix/1-x", status: "failed", source: "push", created_at: $at, web_url: "u"}]' >"$FAKE/gl_pipelines"
gate "green request, red branch" "$RED"
green; : >"$FAKE/down"; gate "the host does not answer" "$NOT_YET" "does not answer"; rm "$FAKE/down"
green; echo 'not json' >"$FAKE/gl_pipelines_${REQUEST_PIPELINE}_jobs"; gate "an answer that cannot be read" "$NOT_YET"
green; mv "$tmp/origin.git" "$tmp/away.git"; gate "origin does not answer" "$NOT_YET" "origin does not answer"; mv "$tmp/away.git" "$tmp/origin.git"

# a job with a rule is needed only for the paths its rule names
project; put docs/b.md b; save "docs: b"; sha="$(head_of)"
gitlab "$sha" success check-code=success; gate "a job its rule does not ask for may be missing" "$GREEN"
gitlab "$sha" success other=success; gate "a green pipeline with none of the jobs" "$NOT_YET" "check-code"
git -C "$P" mv web/a.test.sh docs/a.test.sh; save "refactor: move out of web"; sha="$(head_of)"
gitlab "$sha" success check-code=success; gate "a file moved out of the rule's paths still counts" "$NOT_YET" "check-web"

# --- a branch cannot weaken its own gate ------------------------------------------------------------------------------------------
project; adapter 'del(.check_pipeline)' >"$P/agent-kit.json"; put web/b.txt b; save "chore: drop the setting"; sha="$(head_of)"
gitlab "$sha" success check-code=success; gate "the setting dropped on the branch still counts" "$NOT_YET" "check-web"
adapter '.check_pipeline.jobs = ["check-code"]' >"$P/agent-kit.json"; save "chore: fewer jobs"; sha="$(head_of)"
gitlab "$sha" success check-code=success; gate "a job dropped on the branch is still needed" "$NOT_YET" "check-web"
adapter '.environments.dev.branch = "side" | del(.check_pipeline)' >"$P/agent-kit.json"; save "chore: another dev branch"; sha="$(head_of)"
git -C "$P" push -q origin HEAD:side; git -C "$P" fetch -q origin
gitlab "$sha" success check-code=success; gate "another development branch on the branch" "$NOT_YET" "check-web"
adapter '.code_host.driver = "echo []"' >"$P/agent-kit.json"; save "chore: a driver of its own"; sha="$(head_of)"
gitlab "$sha" success check-code=success; gate "a driver of the branch is not asked" "$NOT_YET" "check-web"
adapter 'del(.check_pipeline)' >"$tmp/other.json"
AGENT_KIT_PROJECT="$tmp/other.json" gate "another adapter in the environment" "$NOT_YET" "check-web"
# an adapter that is not in the repository: the private one counts, whatever the branch or the environment says
project; git -C "$P" checkout -q develop; git -C "$P" rm -q agent-kit.json; printf 'private/\n' >"$P/.gitignore"; save "chore: no adapter"
git -C "$P" push -q origin develop develop:main 2>/dev/null; git -C "$P" fetch -q origin
mkdir "$P/private"; adapter >"$P/private/agent-kit.json"; git -C "$P" checkout -q -B fix/1-x develop
adapter 'del(.check_pipeline)' >"$P/agent-kit.json"; put web/b.txt b; save "chore: an adapter of its own"; sha="$(head_of)"
gitlab "$sha" success check-code=success; gate "private adapter, another on the branch" "$NOT_YET" "check-web"
AGENT_KIT_PROJECT="$tmp/other.json" gate "private adapter, another in the environment" "$NOT_YET" "check-web"
adapter 'del(.check_pipeline) | .environments.dev.branch = "fix/1-x"' >"$P/agent-kit.json"; save "chore: this branch as the development branch"; sha="$(head_of)"
git -C "$P" push -q origin fix/1-x 2>/dev/null; git -C "$P" fetch -q origin
gitlab "$sha" success check-code=success; gate "private adapter, the pushed branch names itself" "$NOT_YET" "check-web"
adapter '.environments.dev.branch = "main"' >"$P/private/agent-kit.json"; adapter 'del(.check_pipeline) | .environments.dev.branch = "dev"' >"$P/agent-kit.json"; save "chore: a branch called dev"; sha="$(head_of)"
git -C "$P" push -q origin HEAD:refs/heads/dev 2>/dev/null; git -C "$P" fetch -q origin
gitlab "$sha" success check-code=success; gate "private adapter, a pushed branch called dev" "$NOT_YET" "does not go into"
# an adapter that only the development branch has so far
project; git -C "$P" push -q origin "$(git -C "$P" commit-tree "$(git -C "$P" mktree </dev/null)" -m empty):refs/heads/main" --force 2>/dev/null
adapter 'del(.check_pipeline) | .environments.dev.branch = "fix/1-x"' >"$P/agent-kit.json"; put web/b.txt b; save "chore: names itself"; sha="$(head_of)"
git -C "$P" push -q origin fix/1-x 2>/dev/null; git -C "$P" fetch -q origin
gitlab "$sha" success check-code=success; gate "no adapter on main, the pushed branch names itself" "$NOT_YET" "check-web"
# a file that only this computer has does not switch the setting off
mkdir -p "$P/private"
for own in '{}' "$(adapter 'del(.check_pipeline) | .environments.dev.branch = "main"')"; do
  printf '%s\n' "$own" >"$P/private/agent-kit.json"
  gitlab "$sha" success check-code=success; gate "a private file without the setting" "$NOT_YET" "check-web"
done
# the same with a development branch of another name
project '.environments.dev.branch = "staging"'; git -C "$P" push -q origin develop:staging 2>/dev/null
git -C "$P" push -q origin "$(git -C "$P" commit-tree "$(git -C "$P" mktree </dev/null)" -m empty):refs/heads/main" --force 2>/dev/null
adapter 'del(.check_pipeline) | .environments.dev.branch = "fix/1-x"' >"$P/agent-kit.json"; put web/b.txt b; save "chore: names itself"; sha="$(head_of)"
git -C "$P" push -q origin fix/1-x 2>/dev/null; git -C "$P" fetch -q origin
gitlab "$sha" success check-code=success; gate "staging, the pushed branch names itself" "$NOT_YET" "does not go into"
adapter '.environments.dev.branch = "fix/1-x" | .check_pipeline.jobs = ["check-code"]' >"$P/agent-kit.json"; save "chore: a weaker setting"; sha="$(head_of)"
git -C "$P" push -q origin fix/1-x 2>/dev/null; git -C "$P" fetch -q origin
gitlab "$sha" success check-code=success; gate "two branches name themselves with a setting" "$NOT_YET" "several branches"
edits() { (cd "$P" && "$cp_tool" edits HEAD); }
project; put web/b.txt b; save "feat: b"; check "no edit of the pipeline" "" "$(edits)"
for f in .gitlab-ci.yml web/.gitlab-ci.yml .github/workflows/x.yml scripts/ci/x.sh; do
  project; put "$f" new; save "ci: $f"; check "an edit of $f is named" "$f" "$(edits)"
done
project; adapter '.check_pipeline.jobs = ["check-code"]' >"$P/agent-kit.json"; save "chore: fewer jobs"; check "an edit of the setting is named" agent-kit.json "$(edits)"
project; adapter '.title = "x"' >"$P/agent-kit.json"; save "chore: title"; check "another key of the adapter is not" "" "$(edits)"
for bad in '.check_pipeline = true' '.check_pipeline.jobs = []' '.check_pipeline.jobs[1].when = []' '.check_pipeline.jbos = ["x"]' \
  '.check_pipeline.jobs[1].when = ["web/*.{ts,txt}"]' '.check_pipeline.jobs[1].when = ["web/[ab].txt"]' '.check_pipeline.jobs[1].when = ["web/**", "!web/b.txt"]' '.check_pipeline.definition = ["{a,b}/**"]' \
  '.check_pipeline.jobs[1].when = ["web/**/*.tsx?"]' '.check_pipeline.jobs[1].when = ["web/a+"]'; do
  project "$bad"; gitlab "$(head_of)" success check-code=success check-web=success; gate "a setting that cannot be used: $bad" "$NOT_YET" "cannot be used"
done

# --- GitHub -----------------------------------------------------------------------------------------------------------------------
export ORIGIN=https://github.com/g/p.git
project; put web/b.txt b; save "feat: web"; sha="$(head_of)"
github() {   # github STATUS CONCLUSION JOB=CONCLUSION...
  local status="$1" conclusion="$2"; shift; shift
  jq -n --arg s "$sha" --arg st "$status" --arg c "$conclusion" --arg at "$BEGAN" --arg u "$RUN_URL" --argjson id "$REQUEST_PIPELINE" --argjson w "$WORKFLOW" \
    '{workflow_runs: [{id: $id, event: "pull_request", status: $st, conclusion: $c, workflow_id: $w, head_branch: "fix/1-x", head_sha: $s, created_at: $at, html_url: "\($u)/\($id)", head_repository: {full_name: "g/p"}}]}' >"$FAKE/gh_actions_runs"
  jq -n --arg s "$sha" --argjson n "$REQUEST" '[{number: $n, head: {sha: $s, ref: "fix/1-x", repo: {full_name: "g/p"}}, base: {ref: "develop"}}]' >"$FAKE/gh_commits_${sha}_pulls"
  echo '[]' >"$FAKE/gh_issues_${REQUEST}_events"
  jobs_json "$@" | jq '{jobs: map({name, status: "completed", conclusion: .status})}' >"$FAKE/gh_actions_runs_${REQUEST_PIPELINE}_jobs"
}
ok_github() { github completed success check-code=success check-web=success; }
ok_github; gate "github: green" "$GREEN" "$RUN_URL/$REQUEST_PIPELINE"
github completed failure check-code=success check-web=success; gate "github: red" "$RED"
github completed cancelled check-code=success check-web=success; gate "github: cancelled" "$RED"
github in_progress "" check-code=success; gate "github: running" "$NOT_YET"
github completed success check-code=success check-web=skipped; gate "github: a needed job was skipped" "$NOT_YET" "check-web"
github completed success check-code=success; gate "github: a needed job is missing" "$NOT_YET" "check-web"
ok_github; change gh_actions_runs '.workflow_runs[0].head_repository.full_name = "x/p"'; gate "github: a fork's" "$NOT_YET" "only a fork"
ok_github; change gh_actions_runs --arg o "$OTHER_SHA" '.workflow_runs[0].head_sha = $o'; gate "github: another commit's" "$NOT_YET"
ok_github; change gh_actions_runs '.workflow_runs[0].event = "workflow_dispatch"'; gate "github: started by hand" "$NOT_YET"
ok_github; change "gh_commits_${sha}_pulls" '.[0].base.ref = "side"'; gate "github: into another branch" "$NOT_YET"
ok_github; change "gh_issues_${REQUEST}_events" --arg at "$AFTER" '[{event: "base_ref_changed", created_at: $at}]'; gate "github: retargeted" "$NOT_YET" "another target"
ok_github; change "gh_issues_${REQUEST}_events" --arg at "$AFTER" '[{event: "automatic_base_change_succeeded", created_at: $at}]'; gate "github: retargeted by GitHub" "$NOT_YET" "another target"
ok_github; : >"$FAKE/down"; gate "github: no answer" "$NOT_YET"; rm "$FAKE/down"
[ "$fails" -eq 0 ] && echo "gate: all tests pass"
exit "$fails"
