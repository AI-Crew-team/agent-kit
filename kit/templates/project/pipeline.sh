#!/usr/bin/env bash
# pipeline.sh STEP: run one step of the project's pipeline. The pipeline file of the host
# calls this script and nothing else, so the commands live in agent-kit.json, in one place.
# Production jobs in CI verify AGENT_KIT_RELEASE_SHA against HEAD and the fetched AGENT_KIT_RELEASE_BASE.
# Copy it into your project as scripts/pipeline.sh.
#
# STEP and the agent-kit.json key whose command it runs, with `sh -c`, from the project's root:
#   check         check
#   deploy-dev    environments.dev.deploy
#   smoke-dev     smoke
#   main-checks   each command of the list main_checks, in order; the first failure stops the list. No list: check
#   deploy-prod   environments.prod.deploy
#   smoke-prod    smoke_prod
# A command that runs check-parts.sh gets --all, so the pipeline checks every part. The command's exit code is the step's. An unknown or missing STEP exits 2. A key that still holds the kit's placeholder (its
# text ends in `exit 2`) is not run: the step exits 2 and names the key. Needs jq. The adapter is $AGENT_KIT_PROJECT when it
# names a file, else agent-kit.json at the git toplevel.
set -uo pipefail

readonly FULL_COMMIT_SHA='^([0-9a-f]{40}|[0-9a-f]{64})$'
readonly EXIT_USAGE=2
readonly ADAPTER=agent-kit.json
readonly PLACEHOLDER_RE='exit 2[[:space:]]*$'
readonly PARTS_SCRIPT='check-parts.sh'
readonly ALL_FLAG='--all'

die() { echo "pipeline.sh: $1" >&2; exit "${2:-$EXIT_USAGE}"; }
command -v jq >/dev/null 2>&1 || die "jq is not on PATH"
top="$(git rev-parse --show-toplevel 2>/dev/null)" || die "not inside a git repository"
cfg="${AGENT_KIT_PROJECT:-}"
[ -n "$cfg" ] && [ -f "$cfg" ] || cfg="$top/$ADAPTER"
[ -f "$cfg" ] || die "no $ADAPTER in $top"
cd "$top" || exit "$EXIT_USAGE"

# run_key NAME JQ_PATH: run the command at JQ_PATH; returns the command's code
run_key() {
  local name="$1" path="$2" cmd
  cmd="$(jq -r "$path // empty" "$cfg")"
  [ -n "$cmd" ] || die "$name is not set in $ADAPTER"
  if [[ "$cmd" =~ $PLACEHOLDER_RE ]]; then die "$name still holds the kit's placeholder: set it in $ADAPTER"; fi
  # the pipeline checks every part, not only the parts of the last commit
  # no outer quotes on the assignment: bash 3.2 would write the inner quotes into the command
  if [[ "$cmd" == *"$PARTS_SCRIPT"* && "$cmd" != *"$ALL_FLAG"* ]]; then cmd=${cmd//"$PARTS_SCRIPT"/"$PARTS_SCRIPT $ALL_FLAG"}; fi
  sh -c "$cmd"
}

verify_release() {
  local sha="${AGENT_KIT_RELEASE_SHA:-}" base="${AGENT_KIT_RELEASE_BASE:-}" branch
  if [ -z "${CI:-}$sha$base" ]; then return 0; fi
  [[ "$sha" =~ $FULL_COMMIT_SHA ]] && [ "$(git rev-parse HEAD)" = "$sha" ] ||
    die "production requires AGENT_KIT_RELEASE_SHA to match the checked-out commit"
  [[ "$base" == origin/* ]] && git check-ref-format "refs/remotes/$base" ||
    die "production requires AGENT_KIT_RELEASE_BASE to identify a branch on origin"
  if [ -n "${CI:-}" ]; then
    branch="${base#origin/}"
    git fetch --no-tags origin "+refs/heads/$branch:refs/remotes/$base" ||
      die "could not fetch the production branch $base"
  fi
  git merge-base --is-ancestor "$sha" "refs/remotes/$base" ||
    die "release commit $sha is not reachable from $base"
}

[ $# -ge 1 ] || die "usage: pipeline.sh check|deploy-dev|smoke-dev|main-checks|deploy-prod|smoke-prod"
case "$1" in
  check) run_key check .check ;;
  deploy-dev) run_key environments.dev.deploy .environments.dev.deploy ;;
  smoke-dev) run_key smoke .smoke ;;
  deploy-prod) verify_release; run_key environments.prod.deploy .environments.prod.deploy ;;
  smoke-prod) verify_release; run_key smoke_prod .smoke_prod ;;
  main-checks)
    count="$(jq -r '(.main_checks // []) | length' "$cfg")"
    if [ "$count" -eq 0 ]; then run_key check .check; exit $?; fi
    for ((i = 0; i < count; i++)); do
      run_key "main_checks[$i]" ".main_checks[$i]" || exit $?
    done ;;
  *) die "unknown step '$1'" ;;
esac
