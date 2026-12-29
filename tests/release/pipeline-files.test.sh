#!/usr/bin/env bash
# The two pipeline templates, kit/templates/project/pipelines/gitlab-ci.yml and github-actions.yml. Each holds four parts, each
# job calling `bash scripts/pipeline.sh <step>`:
#   (a) check            on develop and on change requests
#   (b) deploy-dev, then smoke-dev   on develop
#   (c) main-checks      on main
#   (d) deploy-prod, then smoke-prod  on a tag matching v<digits>.<digits>.<digits>
# GitLab: the tag rule is the regex /^v\d+\.\d+\.\d+$/. GitHub: `tags: ['v[0-9]+.[0-9]+.[0-9]+']`. Self-hosted runner (GitLab: a
# `tags:` entry on the job or in `default:`; GitHub: `runs-on: self-hosted`). No secret value inline.
# The YAML is parsed with python3 and its yaml module when importable, else ruby (yaml and json libraries), else the structural
# checks below run as text greps only; the suite prints "yaml reader: ..." with the one it used when a check fails.
source "$(dirname "$0")/../lib/lib.sh"
tpl="$src/kit/templates/project/pipelines"
gl="$tpl/gitlab-ci.yml"; gh="$tpl/github-actions.yml"
readonly GITLAB_TAG_RE='/^v\d+\.\d+\.\d+$/'
readonly GITHUB_TAG_GLOB="'v[0-9]+.[0-9]+.[0-9]+'"
readonly ERR_PREVIEW_BYTES=200
readonly SECRET_MIN_LEN=8
readonly STEPS="check deploy-dev smoke-dev main-checks deploy-prod smoke-prod"
for f in "$gl" "$gh"; do [ -f "$f" ] || { echo "  $f does not exist"; fails=$((fails+1)); }; done
[ "$fails" -eq 0 ] || exit 1
tmp="$(mktemp -d)"; trap 'rm -rf "$tmp"' EXIT

is() { [ "$2" = "$3" ] || { echo "  $1: expected '$2', got '$3'"; fails=$((fails+1)); }; }
# to_json FILE: the YAML as JSON on stdout (the reader is named in $READER); empty output and exit 1 without a reader
READER=""
if python3 -I -c 'import yaml' 2>/dev/null; then READER="python3 yaml"
elif command -v ruby >/dev/null 2>&1 && ruby -ryaml -rjson -e '1' 2>/dev/null; then READER="ruby yaml"; fi
to_json() {
  case "$READER" in
    "python3 yaml") python3 -I -c 'import sys, json, yaml
d = yaml.safe_load(open(sys.argv[1]))
if isinstance(d, dict) and True in d: d["on"] = d.pop(True)
print(json.dumps(d))' "$1" ;;
    "ruby yaml") ruby -ryaml -rjson -e 'd = YAML.safe_load(File.read(ARGV[0]), aliases: true); d["on"] = d.delete(true) if d.key?(true); puts JSON.generate(d)' "$1" ;;
    *) return 1 ;;
  esac
}
have() { grep -Fq -- "$2" "$1" || { echo "  $(basename "$1"): no text '$2'"; fails=$((fails+1)); }; }   # have FILE TEXT

for f in "$gl" "$gh"; do
  to_json "$f" >"$tmp/$(basename "$f").json" 2>"$tmp/err"
  if [ -n "$READER" ]; then
    jq -e 'type == "object"' "$tmp/$(basename "$f").json" >/dev/null 2>&1 || { echo "  $(basename "$f") does not parse as YAML ($READER): $(head -c "$ERR_PREVIEW_BYTES" "$tmp/err")"; fails=$((fails+1)); }
  fi
  for s in $STEPS; do have "$f" "bash scripts/pipeline.sh $s"; done
  # no secret value inline: a line that sets a password, secret, token or key to a literal (a ${{ ... }} or $VARIABLE reference is fine)
  bad="$(grep -Ein '(password|secret|token|api_?key)[a-z_]*"?[ ]*[:=][ ]*["'\'']?[A-Za-z0-9+/=_-]{'"$SECRET_MIN_LEN"',}' "$f" | grep -Ev '\$\{\{|\$[A-Z_{]' || true)"
  [ -z "$bad" ] || { echo "  $(basename "$f"): a secret looks inline: $bad"; fails=$((fails+1)); }
done

# --- GitLab -------------------------------------------------------------------------------------------------------------------------
have "$gl" "$GITLAB_TAG_RE"
grep -Eq '^[[:space:]]*tags:|^[[:space:]]+tags:' "$gl" || { echo "  gitlab-ci.yml: no tags: entry (a self-hosted runner)"; fails=$((fails+1)); }
grep -Fq 'merge_request' "$gl" || { echo "  gitlab-ci.yml: nothing runs on change requests (merge_request_event)"; fails=$((fails+1)); }
if [ -n "$READER" ]; then
  j="$tmp/gitlab-ci.yml.json"
  # job_of STEP: the name of the job whose script calls the step
  job_of() { jq -r --arg s "bash scripts/pipeline.sh $1" 'to_entries[] | select((.value | type) == "object" and (.value.script // null) != null)
    | select([.value.script] | flatten | any(. == $s)) | .key' "$j" | head -1; }
  for s in $STEPS; do
    job="$(job_of "$s")"; [ -n "$job" ] || { echo "  gitlab-ci.yml: no job runs 'bash scripts/pipeline.sh $s' as a script line"; fails=$((fails+1)); continue; }
    rules="$(jq -c --arg j "$job" '.[$j] | [(.rules // []), (.only // []), (.except // [])]' "$j")"
    runner="$(jq -c --arg j "$job" '(.[$j].tags // .default.tags // [])' "$j")"
    case "$s" in
      check|main-checks)
        is "gitlab: $s explicitly selects an isolated runner" true "$(jq --arg j "$job" '(.[$j].tags // []) | length > 0 and (index("self-hosted") == null)' "$j")"
        ;;
      deploy-*|smoke-*)
        is "gitlab: $s selects a trusted runner" true "$(jq 'index("self-hosted") != null' <<<"$runner")"
        is "gitlab: $s names its protected environment" true "$(jq --arg j "$job" '.[$j].environment != null' "$j")"
        contains "gitlab: $s only runs on protected refs" 'CI_COMMIT_REF_PROTECTED' "$rules"
        contains "gitlab: $s requires a push pipeline" 'CI_PIPELINE_SOURCE' "$rules"
        ;;
    esac
    case "$s" in
      check) for w in develop merge_request; do grep -Fq -- "$w" <<<"$rules" || { echo "  gitlab-ci.yml: $s runs on '$w'? rules: $rules"; fails=$((fails+1)); }; done ;;
      deploy-dev|smoke-dev) grep -Fq develop <<<"$rules" || { echo "  gitlab-ci.yml: $s has no rule for develop: $rules"; fails=$((fails+1)); } ;;
      main-checks) grep -Fq main <<<"$rules" || { echo "  gitlab-ci.yml: $s has no rule for main: $rules"; fails=$((fails+1)); } ;;
      deploy-prod|smoke-prod) grep -Fq -- '^v\\d+\\.\\d+\\.\\d+$' <<<"$rules" || { echo "  gitlab-ci.yml: $s has no tag rule /^v\\d+\\.\\d+\\.\\d+\$/: $rules"; fails=$((fails+1)); } ;;
    esac
  done
  # the smoke job runs after its deploy job: a later stage, or `needs` naming it
  after() {   # after LABEL DEPLOY_STEP SMOKE_STEP
    local d s ds ss di si needs
    d="$(job_of "$2")"; s="$(job_of "$3")"; [ -n "$d" ] && [ -n "$s" ] || return 0
    needs="$(jq -r --arg j "$s" --arg d "$d" '[.[$j].needs // [] | .[] | if type == "object" then .job else . end] | index($d) // empty' "$j")"
    [ -z "$needs" ] || return 0
    ds="$(jq -r --arg j "$d" '.[$j].stage // "test"' "$j")"; ss="$(jq -r --arg j "$s" '.[$j].stage // "test"' "$j")"
    di="$(jq -r --arg x "$ds" '(.stages // ["build", "test", "deploy"]) | index($x) // -1' "$j")"
    si="$(jq -r --arg x "$ss" '(.stages // ["build", "test", "deploy"]) | index($x) // -1' "$j")"
    [ "$si" -gt "$di" ] 2>/dev/null || { echo "  gitlab-ci.yml: $1: job $s is neither in a later stage than $d nor needs it"; fails=$((fails+1)); }
  }
  after "smoke-dev follows deploy-dev" deploy-dev smoke-dev
  after "smoke-prod follows deploy-prod" deploy-prod smoke-prod
fi

# --- GitHub -------------------------------------------------------------------------------------------------------------------------
have "$gh" "runs-on: self-hosted"
have "$gh" "tags: [$GITHUB_TAG_GLOB]"
if [ -n "$READER" ]; then
  j="$tmp/github-actions.yml.json"
  is "github: push triggers on develop" true "$(jq '(.on.push.branches // []) | index("develop") != null' "$j")"
  is "github: push triggers on main" true "$(jq '(.on.push.branches // []) | index("main") != null' "$j")"
  is "github: the tag trigger" "v[0-9]+.[0-9]+.[0-9]+" "$(jq -r '(.on.push.tags // [])[0] // ""' "$j")"
  is "github: change requests trigger it" true "$(jq '.on | has("pull_request")' "$j")"
  is "github: no privileged pull_request_target trigger" false "$(jq '.on | has("pull_request_target")' "$j")"
  job_of() { jq -r --arg s "bash scripts/pipeline.sh $1" '.jobs | to_entries[] | select([.value.steps[]? | .run // ""] | any(. == $s)) | .key' "$j" | head -1; }
  for s in $STEPS; do
    job="$(job_of "$s")"; [ -n "$job" ] || { echo "  github-actions.yml: no job runs 'bash scripts/pipeline.sh $s' as a step"; fails=$((fails+1)); continue; }
    runner="$(jq -r --arg j "$job" '.jobs[$j]["runs-on"]' "$j")"
    cond="$(jq -r --arg j "$job" '.jobs[$j].if // ""' "$j")"
    case "$s" in
      check|main-checks)
        [[ "$runner" == ubuntu-* ]] || { echo "  github: $s must use a GitHub-hosted runner"; fails=$((fails+1)); }
        is "github: $s has read-only contents access" read "$(jq -r --arg j "$job" '(.jobs[$j].permissions // .permissions // {}).contents' "$j")"
        is "github: $s receives no explicit secrets" false "$(jq --arg j "$job" '.jobs[$j] | tostring | contains("secrets.")' "$j")"
        ;;
      deploy-*|smoke-*)
        contains "github: $s selects a trusted runner" "self-hosted" "$runner"
        contains "github: $s requires a protected ref" github.ref_protected "$cond"
        contains "github: $s requires a push event" "'push'" "$cond"
        is "github: $s names its protected environment" true "$(jq --arg j "$job" '.jobs[$j].environment != null' "$j")"
        ;;
    esac
    case "$s" in
      deploy-dev|smoke-dev) grep -Fq refs/heads/develop <<<"$cond" || { echo "  github-actions.yml: $s is not limited to develop (if: '$cond')"; fails=$((fails+1)); } ;;
      main-checks) grep -Fq refs/heads/main <<<"$cond" || { echo "  github-actions.yml: $s is not limited to main (if: '$cond')"; fails=$((fails+1)); } ;;
      deploy-prod|smoke-prod) grep -Fq refs/tags/ <<<"$cond" || { echo "  github-actions.yml: $s is not limited to tags (if: '$cond')"; fails=$((fails+1)); } ;;
    esac
  done
  after() {   # after LABEL DEPLOY_STEP SMOKE_STEP: the smoke job needs the deploy job
    local d s
    d="$(job_of "$2")"; s="$(job_of "$3")"; [ -n "$d" ] && [ -n "$s" ] || return 0
    is "github: $1" true "$(jq --arg s "$s" --arg d "$d" '[.jobs[$s].needs // [] | (if type == "array" then . else [.] end)[]] | index($d) != null' "$j")"
  }
  after "smoke-dev needs deploy-dev" deploy-dev smoke-dev
  after "smoke-prod needs deploy-prod" deploy-prod smoke-prod
fi
[ "$fails" -eq 0 ] || echo "  yaml reader: ${READER:-none (text checks only)}"
exit "$fails"
