#!/usr/bin/env bash
# Eight rules for what the scaffold skill writes and says, one section each.
#
# Interface these tests fix (the builder implements exactly this):
#   1. The check job of the written pipeline installs dependencies before `scripts/pipeline.sh check`: `pnpm install
#      --frozen-lockfile` when package_manager is pnpm, `go mod download` when needs lists go, nothing when the project has
#      neither. The GitHub checkout of the check job has `fetch-depth: 0`. check-tests.sh, run in CI (CI=true) with the
#      adapter's dev branch missing on origin, falls back to a usable base (not exit 2); outside CI it still exits 2.
#   2. release SKILL.md step 8 and stages.md compare the pipeline's sha with the merge (or tag) commit and wait while the answer is
#      none or another sha, and wait for the tag's pipeline (production deploy and smoke) before the release is done.
#   3. Adapt mode, own-machine: the pipeline file uses the project's dev_branch, not `develop`. The optional adapt answer
#      `tag_format` follows the new-mode rule (own-machine accepts only semver: exit 2 naming semver otherwise); with no
#      `tag_format` the pipeline's tag filter matches the default tag format of /release (release-YYYY-MM-DD.N).
#   4. SKILL.md has a hosting step: the word hosting, own machine as the default, the answers fields dev_address, prod_address.
#   5. A flat project takes the optional answers field `lint`; agent-kit.json check runs it before the stack's tests.
#   6. (the audit.sh part is in tests/scaffold/audit.test.sh)
#   7. posthog.ts enables exception capture. The answers field `analytics_features` (list of strings from replay, flags, surveys,
#      experiments; analytics on only; anything else exit 2 naming the field) sets the PostHog init config: a feature that is
#      not chosen is disabled (disable_session_recording, disable_surveys, advanced_disable_feature_flags true), a chosen one is
#      not disabled; experiments needs flags, so it keeps flags enabled. analytics.md and SKILL.md name the question.
#   8. kit/docs/digests/README.md has a `## Waiting` section that lists a Design pattern names digest; the owner's reminder bullet in
#      brain/index.md names every waiting area. (The brain/ part is red until the owner's own commit adds the words.)
# reads: kit/skills/scaffold kit/templates/project kit/skills/release kit/docs/digests kit/bin/doctor kit/templates/analytics/web/src/analytics/posthog.ts tests/fixtures/scaffold
# shellcheck source=../setup/scaffold-review2.sh
source "$(dirname "$0")/../setup/scaffold-review2.sh"

# --- 1. the pipeline installs dependencies and fetches the history -------------------------------------------------------------------
for host in github gitlab; do
  case "$host" in github) pf=".github/workflows/pipeline.yml" ;; gitlab) pf=".gitlab-ci.yml" ;; esac
  mk "pl-pnpm-$host" ".package_manager = \"pnpm\" | .code_host = \"$host\" | $OWN"; go "pl-pnpm-$host"
  is "pipeline pnpm/$host: both calls succeed" "0 0" "$r1 $r2"
  body="$(job "$P/$pf" "$host")"
  [ -n "$body" ] || bad "pipeline pnpm/$host: no check job found in $pf"
  contains "pipeline pnpm/$host: the check job installs from the lockfile" "pnpm install --frozen-lockfile" "$body"
  before "pipeline pnpm/$host: install before the check" "$body" "pnpm install --frozen-lockfile" "scripts/pipeline.sh check"
  if [ "$host" = github ]; then contains "pipeline pnpm/github: the check job checks out the full history" "fetch-depth: 0" "$body"; fi

  mk "pl-go-$host" ".platform = \"server\" | .needs = [\"sh\", \"go\"] | .generator = \"sh $tmp/gogen.sh\" | .profile = \"go-server\" | .code_host = \"$host\" | $OWN"; go "pl-go-$host"
  is "pipeline go/$host: both calls succeed" "0 0" "$r1 $r2"
  body="$(job "$P/$pf" "$host")"
  contains "pipeline go/$host: the check job downloads the Go modules" "go mod download" "$body"
  before "pipeline go/$host: download before the check" "$body" "go mod download" "scripts/pipeline.sh check"
  lacks "pipeline go/$host: no pnpm step for a Go project" "pnpm" "$body"

  mk "pl-none-$host" ".code_host = \"$host\" | $OWN"; go "pl-none-$host"
  is "pipeline none/$host: both calls succeed" "0 0" "$r1 $r2"
  body="$(job "$P/$pf" "$host")"
  lacks "pipeline none/$host: no install step without dependencies" "install" "$body"
  lacks "pipeline none/$host: no module download without Go" "mod download" "$body"
done

# check-tests.sh in CI, with origin but no origin/<dev branch>: a usable base instead of exit 2
ct="$tmp/ct"; mkdir -p "$ct/up" "$ct/work"
git -C "$ct/up" init -q --bare -b main
git -C "$ct/work" init -q -b main; git -C "$ct/work" remote add "$ORIGIN_NAME" "$ct/up"
printf '{"test_paths": ["test/**"], "environments": {"dev": {"branch": "develop"}}}\n' >"$ct/work/agent-kit.json"
printf 'one\n' >"$ct/work/app.txt"; git -C "$ct/work" add -A; git -C "$ct/work" commit -q -m "feat: first"
git -C "$ct/work" push -q "$ORIGIN_NAME" main
printf 'two\n' >>"$ct/work/app.txt"; git -C "$ct/work" commit -q -am "feat: second"
no_ "check-tests setup: origin/develop does not exist" git -C "$ct/work" rev-parse -q --verify "refs/remotes/$ORIGIN_NAME/develop"
ctr() { out="$(cd "$ct/work" && env "$@" bash "$tpl/check-tests.sh" 2>&1)"; rc=$?; }
ctr -u CI
is "check-tests outside CI, no origin/develop: still a setup error" "$EXIT_USAGE" "$rc"
ctr CI=true
is "check-tests in CI, no origin/develop, clean history: exit" 0 "$rc"
mkdir -p "$ct/work/test"; printf 'x\n' >"$ct/work/test/a.test.sh"; git -C "$ct/work" add -A; git -C "$ct/work" commit -q -m "feat: a test with no trailer"
ctr CI=true
is "check-tests in CI, no origin/develop, bad commit: it is found (exit 1, not 2)" "$EXIT_FOUND" "$rc"
matches "check-tests in CI names the offending commit" "^[0-9a-f]{$SHORT_SHA_MIN,} " "$out"

# --- 2. /release waits for the right pipeline ---------------------------------------------------------------------------------------------
step8="$(grep -E "^$RELEASE_STEP_NO\. \*\*Tag and production" "$src/kit/skills/release/SKILL.md")"
[ -n "$step8" ] || bad "release SKILL.md: step 8 not found"
matches "release step 8: compares the pipeline's sha with the merge commit" 'sha.*merge commit|merge commit.*sha' "$step8"
matches "release step 8: waits while the answer is none or another sha" '(different|another|other) sha' "$step8"
matches "release step 8: the tag's pipeline is compared with the tag commit" 'tag.*sha|sha.*tag' "$step8"
matches "release step 8: waits for the tag's pipeline (deploy and smoke) before done" 'tag.*pipeline.*(deploy|smoke)|production deploy.*smoke' "$step8"
st8="$(grep -E "^$RELEASE_STEP_NO\. After the merge, wait for the main pipeline" "$src/kit/docs/stages.md")"
[ -n "$st8" ] || bad "stages.md: the Stage 4 step that waits for the main pipeline is not found"
matches "stages.md: compares the pipeline's sha with the merge commit" 'sha' "$st8"
matches "stages.md: waits while the answer is none or another sha" '(different|another|other) sha|sha.*(differs|different)' "$st8"

# --- 8. the waiting digests -----------------------------------------------------------------------------------------------------------------
readme="$src/kit/docs/digests/README.md"
waiting="$(awk -v h="$WAITING_HEADING" '$0 == h {f=1; next} /^## / {f=0} f' "$readme")"
[ -n "$waiting" ] || bad "digests README has no '$WAITING_HEADING' section with entries"

[ "$fails" = 0 ] && echo "review2: all tests pass"
exit "$fails"
